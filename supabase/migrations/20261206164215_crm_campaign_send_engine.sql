alter table "crm"."campaigns" drop constraint "campaigns_status_check";


  create table "crm"."campaign_recipients" (
    "id" uuid not null default gen_random_uuid(),
    "campaign_id" uuid not null,
    "organization_id" uuid not null,
    "contact_id" uuid not null,
    "status" text not null default 'queued'::text,
    "message_id" uuid,
    "skip_reason" text,
    "created_at" timestamp with time zone not null default now(),
    "updated_at" timestamp with time zone not null default now()
      );


alter table "crm"."campaign_recipients" enable row level security;

CREATE UNIQUE INDEX campaign_recipients_campaign_id_contact_id_key ON crm.campaign_recipients USING btree (campaign_id, contact_id);

CREATE INDEX campaign_recipients_message_id_idx ON crm.campaign_recipients USING btree (message_id) WHERE (message_id IS NOT NULL);

CREATE UNIQUE INDEX campaign_recipients_pkey ON crm.campaign_recipients USING btree (id);

CREATE INDEX campaign_recipients_queued_idx ON crm.campaign_recipients USING btree (campaign_id, created_at) WHERE (status = 'queued'::text);

alter table "crm"."campaign_recipients" add constraint "campaign_recipients_pkey" PRIMARY KEY using index "campaign_recipients_pkey";

alter table "crm"."campaign_recipients" add constraint "campaign_recipients_campaign_id_contact_id_key" UNIQUE using index "campaign_recipients_campaign_id_contact_id_key";

alter table "crm"."campaign_recipients" add constraint "campaign_recipients_campaign_id_fkey" FOREIGN KEY (campaign_id) REFERENCES crm.campaigns(id) ON DELETE CASCADE not valid;

alter table "crm"."campaign_recipients" validate constraint "campaign_recipients_campaign_id_fkey";

alter table "crm"."campaign_recipients" add constraint "campaign_recipients_contact_id_fkey" FOREIGN KEY (organization_id, contact_id) REFERENCES crm.contacts(organization_id, id) ON DELETE CASCADE not valid;

alter table "crm"."campaign_recipients" validate constraint "campaign_recipients_contact_id_fkey";

alter table "crm"."campaign_recipients" add constraint "campaign_recipients_message_id_attempted_check" CHECK ((((status = 'attempted'::text) AND (message_id IS NOT NULL)) OR ((status <> 'attempted'::text) AND (message_id IS NULL)))) not valid;

alter table "crm"."campaign_recipients" validate constraint "campaign_recipients_message_id_attempted_check";

alter table "crm"."campaign_recipients" add constraint "campaign_recipients_organization_id_fkey" FOREIGN KEY (organization_id) REFERENCES public.organizations(id) ON DELETE CASCADE not valid;

alter table "crm"."campaign_recipients" validate constraint "campaign_recipients_organization_id_fkey";

alter table "crm"."campaign_recipients" add constraint "campaign_recipients_skip_reason_check" CHECK ((((status = 'skipped'::text) AND (skip_reason IS NOT NULL)) OR ((status <> 'skipped'::text) AND (skip_reason IS NULL)))) not valid;

alter table "crm"."campaign_recipients" validate constraint "campaign_recipients_skip_reason_check";

alter table "crm"."campaign_recipients" add constraint "campaign_recipients_status_check" CHECK ((status = ANY (ARRAY['queued'::text, 'attempted'::text, 'skipped'::text]))) not valid;

alter table "crm"."campaign_recipients" validate constraint "campaign_recipients_status_check";

alter table "crm"."campaigns" add constraint "campaigns_status_check" CHECK ((status = ANY (ARRAY['draft'::text, 'scheduled'::text, 'sending'::text, 'paused'::text, 'completed'::text, 'canceled'::text]))) not valid;

alter table "crm"."campaigns" validate constraint "campaigns_status_check";

set check_function_bodies = off;

CREATE OR REPLACE FUNCTION crm._attempt_campaign_recipient(p_campaign crm.campaigns, p_contact crm.contacts, p_header_n integer, p_body_n integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_address text;
  v_conversation_id uuid;
  v_message_components jsonb := '[]'::jsonb;
  v_message_id uuid;
begin
  v_address := crm._resolve_contact_whatsapp_address(p_campaign.organization_id, p_contact.id);

  if v_address is null then
    update crm.campaign_recipients
    set status = 'skipped', skip_reason = 'no_whatsapp_address', updated_at = now()
    where campaign_id = p_campaign.id and contact_id = p_contact.id;
    return;
  end if;

  if p_header_n > 0 then
    v_message_components := v_message_components || jsonb_build_array(
      jsonb_build_object(
        'type', 'header',
        'parameters', crm._render_campaign_recipient_params(
          p_campaign.variable_mapping, 'header', p_header_n, p_contact
        )
      )
    );
  end if;

  if p_body_n > 0 then
    v_message_components := v_message_components || jsonb_build_array(
      jsonb_build_object(
        'type', 'body',
        'parameters', crm._render_campaign_recipient_params(
          p_campaign.variable_mapping, 'body', p_body_n, p_contact
        )
      )
    );
  end if;

  insert into public.conversations (organization_id, service, organization_address, address)
  values (p_campaign.organization_id, 'whatsapp', p_campaign.organization_address, v_address)
  on conflict (organization_id, organization_address, service, address) do nothing;

  select c.id into v_conversation_id from public.conversations c
  where c.organization_id = p_campaign.organization_id
    and c.organization_address = p_campaign.organization_address
    and c.service = 'whatsapp' and c.address = v_address;

  insert into public.messages (
    organization_id, conversation_id, service, organization_address, conversation_address, content
  )
  values (
    p_campaign.organization_id, v_conversation_id, 'whatsapp', p_campaign.organization_address, v_address,
    jsonb_build_object(
      'version', '1', 'type', 'data', 'kind', 'template',
      'data', jsonb_build_object(
        'name', p_campaign.template_name,
        'language', jsonb_build_object('code', p_campaign.template_language, 'policy', 'deterministic'),
        'components', v_message_components
      )
    )
  )
  returning id into v_message_id;

  update crm.campaign_recipients
  set status = 'attempted', message_id = v_message_id, updated_at = now()
  where campaign_id = p_campaign.id and contact_id = p_contact.id;
end;
$function$
;

CREATE OR REPLACE FUNCTION crm._campaign_hitting_marketing_limit(p_campaign_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select count(*) >= 5
  from (
    select m.status
    from crm.campaign_recipients cr
    join public.messages m on m.id = cr.message_id
    where cr.campaign_id = p_campaign_id
      and cr.status = 'attempted'
    order by cr.updated_at desc
    limit 5
  ) recent
  where (recent.status ->> 'failed') is not null
    and exists (
      select 1 from jsonb_array_elements(coalesce(recent.status -> 'errors', '[]'::jsonb)) e
      where e ->> 'category' = 'marketing-limit'
    );
$function$
;

CREATE OR REPLACE FUNCTION crm._fan_out_campaign_batch(p_campaign crm.campaigns)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_batch_size constant int := 50;
  v_segment crm.segments;
  v_components jsonb;
  v_header_text text;
  v_body_text text;
  v_header_n int;
  v_body_n int;
  v_contact crm.contacts;
  v_remaining int;
begin
  if p_campaign.status = 'scheduled' and p_campaign.scheduled_at <= now() then
    -- Inlined, not crm.get_segment_contacts -- that wrapper gates on
    -- crm.require_permission, which needs a real auth.uid() session this
    -- cron-driven caller never has. Same "gated public wrapper vs. plain
    -- internal query" split crm._filter_contact_rows/preview_segment_count
    -- already establish for exactly this reason.
    select * into v_segment from crm.segments where id = p_campaign.segment_id;

    if v_segment.type = 'dynamic' then
      insert into crm.campaign_recipients (campaign_id, organization_id, contact_id)
      select p_campaign.id, p_campaign.organization_id, c.id
      from crm._filter_contact_rows(p_campaign.organization_id, v_segment.criteria) c
      on conflict (campaign_id, contact_id) do nothing;
    else
      insert into crm.campaign_recipients (campaign_id, organization_id, contact_id)
      select p_campaign.id, p_campaign.organization_id, sm.contact_id
      from crm.segment_members sm
      where sm.segment_id = v_segment.id
      on conflict (campaign_id, contact_id) do nothing;
    end if;

    update crm.campaigns set status = 'sending', updated_at = now() where id = p_campaign.id;
    perform crm.write_audit(
      p_campaign.organization_id, 'campaign.launched', 'campaign', p_campaign.id::text, '{}'::jsonb
    );
    p_campaign.status := 'sending';
  end if;

  if p_campaign.status <> 'sending' then
    return;
  end if;

  if crm._campaign_hitting_marketing_limit(p_campaign.id) then
    update crm.campaigns set status = 'paused', updated_at = now() where id = p_campaign.id;
    perform crm.write_audit(
      p_campaign.organization_id, 'campaign.auto_paused', 'campaign', p_campaign.id::text,
      jsonb_build_object('reason', 'marketing_limit')
    );
    return;
  end if;

  select components into v_components
  from crm.templates
  where organization_id = p_campaign.organization_id
    and organization_address = p_campaign.organization_address
    and name = p_campaign.template_name
    and language = p_campaign.template_language;

  -- A template can be deleted/un-synced after a campaign was already
  -- approved and scheduled against it (unlike a task/lead row, which
  -- cannot disappear out from under its own sweep the same way) -- paused
  -- with an audit trail rather than crashing this campaign's batch, which
  -- would otherwise abort crm.sweep_campaign_fan_out's whole loop and
  -- block every other organization's campaign in the same tick too.
  if v_components is null then
    update crm.campaigns set status = 'paused', updated_at = now() where id = p_campaign.id;
    perform crm.write_audit(
      p_campaign.organization_id, 'campaign.auto_paused', 'campaign', p_campaign.id::text,
      jsonb_build_object('reason', 'template_not_found')
    );
    return;
  end if;

  select c->>'text' into v_header_text from jsonb_array_elements(v_components) c where c->>'type' = 'HEADER';
  select c->>'text' into v_body_text from jsonb_array_elements(v_components) c where c->>'type' = 'BODY';
  v_header_n := crm._template_placeholder_count(v_header_text);
  v_body_n := crm._template_placeholder_count(v_body_text);

  for v_contact in
    select c.* from crm.campaign_recipients cr
    join crm.contacts c on c.id = cr.contact_id
    where cr.campaign_id = p_campaign.id and cr.status = 'queued'
    order by cr.created_at
    limit v_batch_size
  loop
    perform crm._attempt_campaign_recipient(p_campaign, v_contact, v_header_n, v_body_n);
  end loop;

  select count(*) into v_remaining
  from crm.campaign_recipients
  where campaign_id = p_campaign.id and status = 'queued';

  if v_remaining = 0 then
    update crm.campaigns set status = 'completed', updated_at = now() where id = p_campaign.id;
    perform crm.write_audit(
      p_campaign.organization_id, 'campaign.completed', 'campaign', p_campaign.id::text, '{}'::jsonb
    );
  end if;
end;
$function$
;

CREATE OR REPLACE FUNCTION crm._render_campaign_recipient_params(p_variable_mapping jsonb, p_component text, p_count integer, p_contact crm.contacts)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  v_params jsonb := '[]'::jsonb;
  v_i int;
  v_entry jsonb;
  v_field text;
  v_value text;
begin
  for v_i in 1..p_count loop
    select e into v_entry from jsonb_array_elements(p_variable_mapping) e
    where e->>'component' = p_component and (e->>'index')::int = v_i;

    if v_entry is null then
      v_value := '';
    elsif v_entry->>'type' = 'fixed' then
      v_value := v_entry->>'value';
    else
      v_field := v_entry->>'value';
      if v_field = 'display_name' then
        v_value := coalesce(p_contact.display_name, '');
      else
        v_value := coalesce(p_contact.custom_fields->>v_field, '');
      end if;
    end if;

    v_params := v_params || jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_value));
  end loop;

  return v_params;
end;
$function$
;

CREATE OR REPLACE FUNCTION crm._resolve_contact_whatsapp_address(p_organization_id uuid, p_contact_id uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select ca.address
  from crm.contact_addresses ca
  where ca.organization_id = p_organization_id
    and ca.contact_id = p_contact_id
    and ca.service = 'whatsapp'::public.service
  order by ca.created_at desc
  limit 1;
$function$
;

CREATE OR REPLACE FUNCTION crm.cancel_campaign(p_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign crm.campaigns;
  v_withdrawn int;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_campaign.organization_id, 'broadcasts.create');

  if v_campaign.status not in ('sending', 'paused') then
    raise exception 'only a sending or paused campaign can be canceled' using errcode = '22023';
  end if;

  with pending as (
    select m.id
    from crm.campaign_recipients cr
    join public.messages m on m.id = cr.message_id
    where cr.campaign_id = p_campaign_id
      and cr.status = 'attempted'
      and (m.status ->> 'pending') is not null
      and (m.status ->> 'failed') is null
      and (m.status ->> 'sent') is null
      and (m.status ->> 'delivered') is null
      and (m.status ->> 'read') is null
  )
  update public.messages
  set status = jsonb_build_object(
    'pending', null,
    'failed', now(),
    'errors', jsonb_build_array(jsonb_build_object('category', 'campaign_canceled'))
  )
  where id in (select id from pending);

  get diagnostics v_withdrawn = row_count;

  update crm.campaigns set status = 'canceled', updated_at = now() where id = p_campaign_id;

  perform crm.write_audit(
    v_campaign.organization_id, 'campaign.canceled', 'campaign', p_campaign_id::text,
    jsonb_build_object('messages_withdrawn', v_withdrawn)
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.estimate_campaign_tier_headroom(p_campaign_id uuid)
 RETURNS TABLE(audience_count bigint, messaging_limit_tier text, tier_cap integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign crm.campaigns;
  v_tier text;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_campaign.organization_id, 'broadcasts.create');

  select a.extra->>'messaging_limit_tier' into v_tier
  from public.organizations_addresses a
  where a.organization_id = v_campaign.organization_id
    and a.service = 'whatsapp' and a.address = v_campaign.organization_address;

  return query
  select
    (select p.total_count from crm.preview_segment_count(v_campaign.organization_id, s.criteria) p),
    v_tier,
    case v_tier
      when 'TIER_50' then 50
      when 'TIER_250' then 250
      when 'TIER_2K' then 2000
      when 'TIER_10K' then 10000
      when 'TIER_100K' then 100000
      else null -- TIER_UNLIMITED/TIER_NOT_SET/unknown: no numeric cap to warn against
    end
  from crm.segments s where s.id = v_campaign.segment_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.get_campaign_progress(p_campaign_id uuid)
 RETURNS TABLE(total bigint, queued bigint, skipped bigint, sent bigint, delivered bigint, read bigint, failed bigint, pending bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_organization_id uuid;
begin
  select organization_id into v_organization_id from crm.campaigns where id = p_campaign_id;
  if v_organization_id is null then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_organization_id, 'broadcasts.create');

  return query
  select
    count(*),
    count(*) filter (where cr.status = 'queued'),
    count(*) filter (where cr.status = 'skipped'),
    count(*) filter (where cr.status = 'attempted' and (m.status ->> 'read') is not null),
    count(*) filter (
      where cr.status = 'attempted' and (m.status ->> 'delivered') is not null and (m.status ->> 'read') is null
    ),
    count(*) filter (
      where cr.status = 'attempted' and (m.status ->> 'sent') is not null
        and (m.status ->> 'delivered') is null and (m.status ->> 'read') is null
    ),
    count(*) filter (where cr.status = 'attempted' and (m.status ->> 'failed') is not null),
    count(*) filter (
      where cr.status = 'attempted' and (m.status ->> 'failed') is null and (m.status ->> 'sent') is null
        and (m.status ->> 'delivered') is null and (m.status ->> 'read') is null
    )
  from crm.campaign_recipients cr
  left join public.messages m on m.id = cr.message_id
  where cr.campaign_id = p_campaign_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.pause_campaign(p_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign crm.campaigns;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_campaign.organization_id, 'broadcasts.create');

  if v_campaign.status <> 'sending' then
    raise exception 'only a sending campaign can be paused' using errcode = '22023';
  end if;

  update crm.campaigns set status = 'paused', updated_at = now() where id = p_campaign_id;

  perform crm.write_audit(
    v_campaign.organization_id, 'campaign.paused', 'campaign', p_campaign_id::text, '{}'::jsonb
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.resume_campaign(p_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign crm.campaigns;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_campaign.organization_id, 'broadcasts.create');

  if v_campaign.status <> 'paused' then
    raise exception 'only a paused campaign can be resumed' using errcode = '22023';
  end if;

  update crm.campaigns set status = 'sending', updated_at = now() where id = p_campaign_id;

  perform crm.write_audit(
    v_campaign.organization_id, 'campaign.resumed', 'campaign', p_campaign_id::text, '{}'::jsonb
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.sweep_campaign_fan_out()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign crm.campaigns;
begin
  for v_campaign in
    select * from crm.campaigns
    where status = 'sending'
       or (status = 'scheduled' and scheduled_at <= now())
  loop
    perform crm._fan_out_campaign_batch(v_campaign);
  end loop;
end;
$function$
;

grant select on table "crm"."campaign_recipients" to "anon";

grant select on table "crm"."campaign_recipients" to "authenticated";

grant delete on table "crm"."campaign_recipients" to "service_role";

grant insert on table "crm"."campaign_recipients" to "service_role";

grant references on table "crm"."campaign_recipients" to "service_role";

grant select on table "crm"."campaign_recipients" to "service_role";

grant trigger on table "crm"."campaign_recipients" to "service_role";

grant truncate on table "crm"."campaign_recipients" to "service_role";

grant update on table "crm"."campaign_recipients" to "service_role";


  create policy "members can read their orgs campaign recipients"
  on "crm"."campaign_recipients"
  as permissive
  for select
  to authenticated, anon
using ((organization_id IN ( SELECT public.get_authorized_orgs('member'::public.role) AS get_authorized_orgs)));

-- db diff doesn't derive privilege changes for a brand-new function --
-- same known gap as every prior migration this project has added one in
-- (most recently crm.campaigns' own approval-workflow migration, P4-05).
-- The six internal/sweep functions below are never called directly over
-- RPC (only from crm.sweep_campaign_fan_out, itself cron-only), same
-- precedent as crm._send_internal_whatsapp_alert/_filter_contact_rows.
revoke execute on function crm._attempt_campaign_recipient(crm.campaigns, crm.contacts, int, int) from public;
grant execute on function crm._attempt_campaign_recipient(crm.campaigns, crm.contacts, int, int) to service_role;

revoke execute on function crm._campaign_hitting_marketing_limit(uuid) from public;
grant execute on function crm._campaign_hitting_marketing_limit(uuid) to service_role;

revoke execute on function crm._fan_out_campaign_batch(crm.campaigns) from public;
grant execute on function crm._fan_out_campaign_batch(crm.campaigns) to service_role;

revoke execute on function crm._render_campaign_recipient_params(jsonb, text, int, crm.contacts) from public;
grant execute on function crm._render_campaign_recipient_params(jsonb, text, int, crm.contacts) to service_role;

revoke execute on function crm._resolve_contact_whatsapp_address(uuid, uuid) from public;
grant execute on function crm._resolve_contact_whatsapp_address(uuid, uuid) to service_role;

revoke execute on function crm.sweep_campaign_fan_out() from public;
grant execute on function crm.sweep_campaign_fan_out() to service_role;

revoke execute on function crm.pause_campaign(uuid) from public;
grant execute on function crm.pause_campaign(uuid) to authenticated;

revoke execute on function crm.resume_campaign(uuid) from public;
grant execute on function crm.resume_campaign(uuid) to authenticated;

revoke execute on function crm.cancel_campaign(uuid) from public;
grant execute on function crm.cancel_campaign(uuid) to authenticated;

revoke execute on function crm.get_campaign_progress(uuid) from public;
grant execute on function crm.get_campaign_progress(uuid) to authenticated;

revoke execute on function crm.estimate_campaign_tier_headroom(uuid) from public;
grant execute on function crm.estimate_campaign_tier_headroom(uuid) to authenticated;

