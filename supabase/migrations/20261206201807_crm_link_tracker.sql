drop function if exists "crm"."_render_campaign_component_params"(p_variable_mapping jsonb, p_component text, p_count integer, p_example_values text[]);

drop function if exists "crm"."_render_campaign_recipient_params"(p_variable_mapping jsonb, p_component text, p_count integer, p_contact crm.contacts);


  create table "crm"."link_clicks" (
    "id" uuid not null default gen_random_uuid(),
    "organization_id" uuid not null,
    "tracked_link_id" uuid not null,
    "user_agent" text,
    "ip_hash" text,
    "is_bot" boolean not null default false,
    "created_at" timestamp with time zone not null default now()
      );


alter table "crm"."link_clicks" enable row level security;


  create table "crm"."link_tracker_config" (
    "id" boolean not null default true,
    "base_url" text not null
      );


alter table "crm"."link_tracker_config" enable row level security;


  create table "crm"."tracked_links" (
    "id" uuid not null default gen_random_uuid(),
    "organization_id" uuid not null,
    "campaign_id" uuid,
    "campaign_recipient_id" uuid,
    "token" text not null,
    "destination_url" text not null,
    "created_at" timestamp with time zone not null default now()
      );


alter table "crm"."tracked_links" enable row level security;

CREATE UNIQUE INDEX link_clicks_pkey ON crm.link_clicks USING btree (id);

CREATE INDEX link_clicks_tracked_link_id_idx ON crm.link_clicks USING btree (tracked_link_id);

CREATE UNIQUE INDEX link_tracker_config_pkey ON crm.link_tracker_config USING btree (id);

CREATE INDEX tracked_links_campaign_id_idx ON crm.tracked_links USING btree (campaign_id) WHERE (campaign_id IS NOT NULL);

CREATE INDEX tracked_links_campaign_recipient_id_idx ON crm.tracked_links USING btree (campaign_recipient_id) WHERE (campaign_recipient_id IS NOT NULL);

CREATE UNIQUE INDEX tracked_links_pkey ON crm.tracked_links USING btree (id);

CREATE UNIQUE INDEX tracked_links_token_key ON crm.tracked_links USING btree (token);

alter table "crm"."link_clicks" add constraint "link_clicks_pkey" PRIMARY KEY using index "link_clicks_pkey";

alter table "crm"."link_tracker_config" add constraint "link_tracker_config_pkey" PRIMARY KEY using index "link_tracker_config_pkey";

alter table "crm"."tracked_links" add constraint "tracked_links_pkey" PRIMARY KEY using index "tracked_links_pkey";

alter table "crm"."link_clicks" add constraint "link_clicks_organization_id_fkey" FOREIGN KEY (organization_id) REFERENCES public.organizations(id) ON DELETE CASCADE not valid;

alter table "crm"."link_clicks" validate constraint "link_clicks_organization_id_fkey";

alter table "crm"."link_clicks" add constraint "link_clicks_tracked_link_id_fkey" FOREIGN KEY (tracked_link_id) REFERENCES crm.tracked_links(id) ON DELETE CASCADE not valid;

alter table "crm"."link_clicks" validate constraint "link_clicks_tracked_link_id_fkey";

alter table "crm"."link_tracker_config" add constraint "link_tracker_config_singleton_check" CHECK ((id = true)) not valid;

alter table "crm"."link_tracker_config" validate constraint "link_tracker_config_singleton_check";

-- Hand-written DML: db diff emits schema DDL only, never a schema file's
-- own INSERT -- same reasoning as billing.costs' own India-rates seed.
-- Local default; update with `update crm.link_tracker_config set base_url
-- = ...` once a real branded short-link domain exists for staging/prod.
insert into crm.link_tracker_config (base_url)
values ('http://127.0.0.1:54321/functions/v1/crm-link-redirect');

alter table "crm"."tracked_links" add constraint "tracked_links_campaign_id_fkey" FOREIGN KEY (campaign_id) REFERENCES crm.campaigns(id) ON DELETE CASCADE not valid;

alter table "crm"."tracked_links" validate constraint "tracked_links_campaign_id_fkey";

alter table "crm"."tracked_links" add constraint "tracked_links_campaign_recipient_id_fkey" FOREIGN KEY (campaign_recipient_id) REFERENCES crm.campaign_recipients(id) ON DELETE CASCADE not valid;

alter table "crm"."tracked_links" validate constraint "tracked_links_campaign_recipient_id_fkey";

alter table "crm"."tracked_links" add constraint "tracked_links_destination_url_scheme_check" CHECK ((destination_url ~* '^https?://'::text)) not valid;

alter table "crm"."tracked_links" validate constraint "tracked_links_destination_url_scheme_check";

alter table "crm"."tracked_links" add constraint "tracked_links_organization_id_fkey" FOREIGN KEY (organization_id) REFERENCES public.organizations(id) ON DELETE CASCADE not valid;

alter table "crm"."tracked_links" validate constraint "tracked_links_organization_id_fkey";

alter table "crm"."tracked_links" add constraint "tracked_links_token_key" UNIQUE using index "tracked_links_token_key";

set check_function_bodies = off;

CREATE OR REPLACE FUNCTION crm._create_tracked_link(p_organization_id uuid, p_destination_url text, p_campaign_id uuid DEFAULT NULL::uuid, p_campaign_recipient_id uuid DEFAULT NULL::uuid)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_token text;
  v_attempt int := 0;
begin
  loop
    v_token := crm._generate_short_token();
    begin
      insert into crm.tracked_links (
        organization_id, campaign_id, campaign_recipient_id, token, destination_url
      )
      values (p_organization_id, p_campaign_id, p_campaign_recipient_id, v_token, p_destination_url);
      return v_token;
    exception when unique_violation then
      v_attempt := v_attempt + 1;
      if v_attempt >= 5 then
        raise exception 'could not generate a unique link token after % attempts', v_attempt;
      end if;
    end;
  end loop;
end;
$function$
;

CREATE OR REPLACE FUNCTION crm._generate_short_token(p_length integer DEFAULT 9)
 RETURNS text
 LANGUAGE sql
 SET search_path TO ''
AS $function$
  select string_agg(
    substr(
      '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz',
      (get_byte(extensions.gen_random_bytes(1), 0) % 62) + 1,
      1
    ),
    ''
  )
  from generate_series(1, p_length);
$function$
;

CREATE OR REPLACE FUNCTION crm._link_tracker_url(p_token text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select base_url || '/' || p_token from crm.link_tracker_config limit 1;
$function$
;

CREATE OR REPLACE FUNCTION crm._render_campaign_component_params(p_variable_mapping jsonb, p_component text, p_count integer, p_example_values text[], p_organization_id uuid, p_campaign_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_params jsonb := '[]'::jsonb;
  v_i int;
  v_entry jsonb;
  v_value text;
  v_token text;
begin
  for v_i in 1..p_count loop
    select e into v_entry from jsonb_array_elements(p_variable_mapping) e
    where e->>'component' = p_component and (e->>'index')::int = v_i;

    if v_entry is null then
      v_value := '';
    elsif v_entry->>'type' = 'fixed' then
      v_value := v_entry->>'value';
    elsif v_entry->>'type' = 'tracked_link' then
      v_token := crm._create_tracked_link(p_organization_id, v_entry->>'value', p_campaign_id, null);
      v_value := crm._link_tracker_url(v_token);
    else
      v_value := coalesce(p_example_values[v_i], '');
    end if;

    v_params := v_params || jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_value));
  end loop;

  return v_params;
end;
$function$
;

CREATE OR REPLACE FUNCTION crm._render_campaign_recipient_params(p_variable_mapping jsonb, p_component text, p_count integer, p_contact crm.contacts, p_organization_id uuid, p_campaign_id uuid, p_campaign_recipient_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_params jsonb := '[]'::jsonb;
  v_i int;
  v_entry jsonb;
  v_field text;
  v_value text;
  v_token text;
begin
  for v_i in 1..p_count loop
    select e into v_entry from jsonb_array_elements(p_variable_mapping) e
    where e->>'component' = p_component and (e->>'index')::int = v_i;

    if v_entry is null then
      v_value := '';
    elsif v_entry->>'type' = 'fixed' then
      v_value := v_entry->>'value';
    elsif v_entry->>'type' = 'tracked_link' then
      v_token := crm._create_tracked_link(
        p_organization_id, v_entry->>'value', p_campaign_id, p_campaign_recipient_id
      );
      v_value := crm._link_tracker_url(v_token);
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

CREATE OR REPLACE FUNCTION crm.get_link_click_stats(p_campaign_id uuid)
 RETURNS TABLE(campaign_recipient_id uuid, contact_id uuid, total_clicks bigint, unique_human_clicks bigint)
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
    cr.id,
    cr.contact_id,
    count(lc.id),
    count(distinct lc.ip_hash) filter (where not lc.is_bot and lc.ip_hash is not null and lc.ip_hash <> '')
  from crm.campaign_recipients cr
  join crm.tracked_links tl on tl.campaign_recipient_id = cr.id
  left join crm.link_clicks lc on lc.tracked_link_id = tl.id
  where cr.campaign_id = p_campaign_id
  group by cr.id, cr.contact_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.record_link_click(p_token text, p_user_agent text, p_ip_hash text, p_is_bot boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_tracked_link crm.tracked_links;
begin
  select * into v_tracked_link from crm.tracked_links where token = p_token;
  if not found then
    raise exception 'link not found' using errcode = 'P0002';
  end if;

  insert into crm.link_clicks (organization_id, tracked_link_id, user_agent, ip_hash, is_bot)
  values (v_tracked_link.organization_id, v_tracked_link.id, p_user_agent, p_ip_hash, p_is_bot);

  return v_tracked_link.destination_url;
end;
$function$
;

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
  v_recipient_id uuid;
begin
  v_address := crm._resolve_contact_whatsapp_address(p_campaign.organization_id, p_contact.id);

  if v_address is null then
    update crm.campaign_recipients
    set status = 'skipped', skip_reason = 'no_whatsapp_address', updated_at = now()
    where campaign_id = p_campaign.id and contact_id = p_contact.id;
    return;
  end if;

  select id into v_recipient_id from crm.campaign_recipients
  where campaign_id = p_campaign.id and contact_id = p_contact.id;

  if p_header_n > 0 then
    v_message_components := v_message_components || jsonb_build_array(
      jsonb_build_object(
        'type', 'header',
        'parameters', crm._render_campaign_recipient_params(
          p_campaign.variable_mapping, 'header', p_header_n, p_contact,
          p_campaign.organization_id, p_campaign.id, v_recipient_id
        )
      )
    );
  end if;

  if p_body_n > 0 then
    v_message_components := v_message_components || jsonb_build_array(
      jsonb_build_object(
        'type', 'body',
        'parameters', crm._render_campaign_recipient_params(
          p_campaign.variable_mapping, 'body', p_body_n, p_contact,
          p_campaign.organization_id, p_campaign.id, v_recipient_id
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

CREATE OR REPLACE FUNCTION crm._validate_campaign_variable_mapping(p_organization_id uuid, p_components jsonb, p_mapping jsonb)
 RETURNS void
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  v_header_text text;
  v_body_text text;
  v_header_n int;
  v_body_n int;
  v_entry jsonb;
  v_component text;
  v_type text;
  v_field_key text;
begin
  select c->>'text' into v_header_text
  from jsonb_array_elements(p_components) c where c->>'type' = 'HEADER';
  select c->>'text' into v_body_text
  from jsonb_array_elements(p_components) c where c->>'type' = 'BODY';

  v_header_n := crm._template_placeholder_count(v_header_text);
  v_body_n := crm._template_placeholder_count(v_body_text);

  if (
    select coalesce(array_agg((e->>'index')::int order by (e->>'index')::int), '{}')
    from jsonb_array_elements(p_mapping) e where e->>'component' = 'header'
  ) <> (select coalesce(array_agg(g), '{}') from generate_series(1, v_header_n) g) then
    raise exception 'variable_mapping must cover exactly the header''s % placeholder(s), no more, no fewer', v_header_n
      using errcode = '22023';
  end if;

  if (
    select coalesce(array_agg((e->>'index')::int order by (e->>'index')::int), '{}')
    from jsonb_array_elements(p_mapping) e where e->>'component' = 'body'
  ) <> (select coalesce(array_agg(g), '{}') from generate_series(1, v_body_n) g) then
    raise exception 'variable_mapping must cover exactly the body''s % placeholder(s), no more, no fewer', v_body_n
      using errcode = '22023';
  end if;

  for v_entry in select * from jsonb_array_elements(p_mapping)
  loop
    v_component := v_entry->>'component';
    v_type := v_entry->>'type';

    if v_component not in ('header', 'body') then
      raise exception 'variable_mapping component must be header or body' using errcode = '22023';
    end if;
    -- [crm] P4-10: 'tracked_link' is a third placeholder kind -- its own
    -- 'value' is a destination URL, not a literal or a field name.
    if v_type not in ('fixed', 'field', 'tracked_link') then
      raise exception 'variable_mapping entry type must be fixed, field, or tracked_link'
        using errcode = '22023';
    end if;

    if v_type = 'field' then
      v_field_key := v_entry->>'value';
      if v_field_key is distinct from 'display_name'
        and crm.custom_field_definition(p_organization_id, 'contact', v_field_key) is null then
        raise exception 'unknown contact field %', v_field_key using errcode = '22023';
      end if;
    end if;

    if v_type = 'tracked_link'
      and coalesce(v_entry->>'value' !~* '^https?://', true) then
      raise exception 'tracked_link destination must be an http(s) URL' using errcode = '22023';
    end if;
  end loop;
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.send_test_campaign_message(p_campaign_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign crm.campaigns;
  v_components jsonb;
  v_user_id uuid := auth.uid();
  v_agent_id uuid;
  v_whatsapp_address text;
  v_header_text text;
  v_body_text text;
  v_header_n int;
  v_body_n int;
  v_examples_header text[];
  v_examples_body text[];
  v_message_components jsonb := '[]'::jsonb;
  v_conversation_id uuid;
  v_message_id uuid;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_campaign.organization_id, 'broadcasts.create');

  if v_user_id is null then
    raise exception 'a signed-in member is required to send a test' using errcode = '42501';
  end if;

  select a.id into v_agent_id from public.agents a
  where a.organization_id = v_campaign.organization_id and a.user_id = v_user_id;

  select mr.whatsapp_address into v_whatsapp_address
  from crm.member_roles mr where mr.agent_id = v_agent_id;

  if v_whatsapp_address is null then
    raise exception 'set your own WhatsApp number first, under Settings > Members' using errcode = 'P0001';
  end if;

  select components into v_components
  from crm.templates
  where organization_id = v_campaign.organization_id
    and organization_address = v_campaign.organization_address
    and name = v_campaign.template_name
    and language = v_campaign.template_language;

  if v_components is null then
    raise exception 'template not found for this number' using errcode = 'P0002';
  end if;

  select c->>'text' into v_header_text from jsonb_array_elements(v_components) c where c->>'type' = 'HEADER';
  select c->>'text' into v_body_text from jsonb_array_elements(v_components) c where c->>'type' = 'BODY';
  v_header_n := crm._template_placeholder_count(v_header_text);
  v_body_n := crm._template_placeholder_count(v_body_text);

  select array(select jsonb_array_elements_text(c->'example'->'header_text'))
  into v_examples_header
  from jsonb_array_elements(v_components) c where c->>'type' = 'HEADER';

  select array(select jsonb_array_elements_text(c->'example'->'body_text'->0))
  into v_examples_body
  from jsonb_array_elements(v_components) c where c->>'type' = 'BODY';

  if v_header_n > 0 then
    v_message_components := v_message_components || jsonb_build_array(
      jsonb_build_object(
        'type', 'header',
        'parameters', crm._render_campaign_component_params(
          v_campaign.variable_mapping, 'header', v_header_n, v_examples_header,
          v_campaign.organization_id, v_campaign.id
        )
      )
    );
  end if;

  if v_body_n > 0 then
    v_message_components := v_message_components || jsonb_build_array(
      jsonb_build_object(
        'type', 'body',
        'parameters', crm._render_campaign_component_params(
          v_campaign.variable_mapping, 'body', v_body_n, v_examples_body,
          v_campaign.organization_id, v_campaign.id
        )
      )
    );
  end if;

  insert into public.conversations (organization_id, service, organization_address, address)
  values (v_campaign.organization_id, 'whatsapp', v_campaign.organization_address, v_whatsapp_address)
  on conflict (organization_id, organization_address, service, address) do nothing;

  select c.id into v_conversation_id from public.conversations c
  where c.organization_id = v_campaign.organization_id
    and c.organization_address = v_campaign.organization_address
    and c.service = 'whatsapp' and c.address = v_whatsapp_address;

  insert into public.messages (
    organization_id, conversation_id, service, organization_address, conversation_address, content
  )
  values (
    v_campaign.organization_id, v_conversation_id, 'whatsapp', v_campaign.organization_address, v_whatsapp_address,
    jsonb_build_object(
      'version', '1', 'type', 'data', 'kind', 'template',
      'data', jsonb_build_object(
        'name', v_campaign.template_name,
        'language', jsonb_build_object('code', v_campaign.template_language, 'policy', 'deterministic'),
        'components', v_message_components
      )
    )
  )
  returning id into v_message_id;

  perform crm.write_audit(
    v_campaign.organization_id, 'campaign.test_sent', 'campaign', p_campaign_id::text,
    jsonb_build_object('message_id', v_message_id)
  );

  return v_message_id;
end;
$function$
;

grant select on table "crm"."link_clicks" to "anon";

grant select on table "crm"."link_clicks" to "authenticated";

grant delete on table "crm"."link_clicks" to "service_role";

grant insert on table "crm"."link_clicks" to "service_role";

grant references on table "crm"."link_clicks" to "service_role";

grant select on table "crm"."link_clicks" to "service_role";

grant trigger on table "crm"."link_clicks" to "service_role";

grant truncate on table "crm"."link_clicks" to "service_role";

grant update on table "crm"."link_clicks" to "service_role";

grant select on table "crm"."link_tracker_config" to "anon";

grant select on table "crm"."link_tracker_config" to "authenticated";

grant delete on table "crm"."link_tracker_config" to "service_role";

grant insert on table "crm"."link_tracker_config" to "service_role";

grant references on table "crm"."link_tracker_config" to "service_role";

grant select on table "crm"."link_tracker_config" to "service_role";

grant trigger on table "crm"."link_tracker_config" to "service_role";

grant truncate on table "crm"."link_tracker_config" to "service_role";

grant update on table "crm"."link_tracker_config" to "service_role";

grant select on table "crm"."tracked_links" to "anon";

grant select on table "crm"."tracked_links" to "authenticated";

grant delete on table "crm"."tracked_links" to "service_role";

grant insert on table "crm"."tracked_links" to "service_role";

grant references on table "crm"."tracked_links" to "service_role";

grant select on table "crm"."tracked_links" to "service_role";

grant trigger on table "crm"."tracked_links" to "service_role";

grant truncate on table "crm"."tracked_links" to "service_role";

grant update on table "crm"."tracked_links" to "service_role";


  create policy "members can read their orgs link clicks"
  on "crm"."link_clicks"
  as permissive
  for select
  to authenticated, anon
using ((organization_id IN ( SELECT public.get_authorized_orgs('member'::public.role) AS get_authorized_orgs)));



  create policy "members can read their orgs tracked links"
  on "crm"."tracked_links"
  as permissive
  for select
  to authenticated, anon
using ((organization_id IN ( SELECT public.get_authorized_orgs('member'::public.role) AS get_authorized_orgs)));

-- Hand-appended: db diff never emits the EXECUTE revoke/grant half for a
-- brand-new function, or for a function whose signature changed (both
-- cases here) -- same known gap as every prior migration this project has
-- generated. Without this, every function below defaults to PUBLIC
-- execute on a real (already-migrated) database, unlike a fresh
-- `db reset`, where 10-40_grants.sql's blanket statement runs AFTER these
-- are created and already covers them.
revoke execute on function crm._generate_short_token(integer) from public;
revoke execute on function crm._create_tracked_link(uuid, text, uuid, uuid) from public;
revoke execute on function crm._link_tracker_url(text) from public;
revoke execute on function crm.record_link_click(text, text, text, boolean) from public;
revoke execute on function crm.get_link_click_stats(uuid) from public;
revoke execute on function crm._render_campaign_component_params(jsonb, text, integer, text[], uuid, uuid) from public;
revoke execute on function crm._render_campaign_recipient_params(jsonb, text, integer, crm.contacts, uuid, uuid, uuid) from public;

grant execute on function crm._generate_short_token(integer) to service_role;
grant execute on function crm._create_tracked_link(uuid, text, uuid, uuid) to service_role;
grant execute on function crm._link_tracker_url(text) to service_role;
grant execute on function crm.record_link_click(text, text, text, boolean) to service_role;
grant execute on function crm.get_link_click_stats(uuid) to service_role, authenticated;
grant execute on function crm._render_campaign_component_params(jsonb, text, integer, text[], uuid, uuid) to service_role;
grant execute on function crm._render_campaign_recipient_params(jsonb, text, integer, crm.contacts, uuid, uuid, uuid) to service_role;



