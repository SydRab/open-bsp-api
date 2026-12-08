-- [crm] P4-06: the send engine. Fans a campaign (P4-04) out to its segment's
-- (P4-03) real members. Deliberately reuses almost everything that already
-- exists rather than re-implementing it:
--   - opt-in, quiet hours, marketing frequency cap, pacing, and
--     quality/tier-based throttling are ALL already enforced, per message,
--     by _shared/send_policy.ts's checkSendPolicy the moment a row lands in
--     public.messages -- a fan-out row is not special-cased there at all.
--   - the existing dispatch_cron_backoff sweep already retries a transient
--     failure for 12h and marks a permanent one status.failed with a
--     categorized reason -- that already IS the per-message dead-letter.
--   - crm.send_test_campaign_message's own conversation/message insert
--     shape is reused verbatim per real recipient, just with real content
--     instead of a one-off to the caller's own number.
-- What's genuinely new: enumerating a segment into a fixed, idempotent
-- per-campaign audience snapshot; batching that snapshot out through the
-- existing send path over time (so pause/resume/cancel and pacing-at-the-
-- fan-out-level are simple); and campaign-level progress/dead-letter
-- visibility, since nothing upstream groups messages by campaign.
--
-- crm.campaign_recipients is the audience snapshot + idempotency ledger. A
-- campaign's audience is fixed at launch (the moment status flips
-- 'scheduled' -> 'sending'), even for a dynamic segment that could keep
-- matching new contacts afterwards -- same "freeze the membership" instinct
-- a STATIC segment already applies at refresh time, just applied once more
-- at the campaign level so a progress bar's own denominator never moves
-- mid-send. 'queued' rows haven't been attempted yet; 'skipped' rows never
-- will be (no resolvable WhatsApp address -- visible with a reason, not a
-- silent drop, same philosophy segments' own stage/is_empty handling
-- already follows); 'attempted' rows have a real public.messages row and
-- their live fate (sent/delivered/read/failed) is read via that join,
-- never duplicated into a second status column that could drift out of
-- sync with the message's own.
create table crm.campaign_recipients (
  id uuid default gen_random_uuid() not null,
  campaign_id uuid not null,
  organization_id uuid not null,
  contact_id uuid not null,
  status text default 'queued'::text not null,
  message_id uuid,
  skip_reason text,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null
);

alter table only crm.campaign_recipients add constraint campaign_recipients_pkey primary key (id);

-- The idempotency key: a fan-out batch (and a cron tick re-running after a
-- prior one's audience-snapshot insert already landed) can never create a
-- second row for the same contact in the same campaign.
alter table only crm.campaign_recipients
add constraint campaign_recipients_campaign_id_contact_id_key unique (campaign_id, contact_id);

alter table only crm.campaign_recipients
add constraint campaign_recipients_organization_id_fkey
foreign key (organization_id) references public.organizations(id) on delete cascade;

alter table only crm.campaign_recipients
add constraint campaign_recipients_campaign_id_fkey
foreign key (campaign_id) references crm.campaigns(id) on delete cascade;

alter table only crm.campaign_recipients
add constraint campaign_recipients_contact_id_fkey
foreign key (organization_id, contact_id) references crm.contacts(organization_id, id) on delete cascade;

alter table only crm.campaign_recipients
add constraint campaign_recipients_status_check
check (status in ('queued', 'attempted', 'skipped'));

-- message_id is deliberately NOT a foreign key -- a soft reference, like
-- conversation_address/thread_id elsewhere in public.messages, so this row
-- (and its place in the campaign's own progress/dead-letter view) does not
-- vanish if the message is ever purged by a future retention job.

alter table only crm.campaign_recipients
add constraint campaign_recipients_message_id_attempted_check
check (
  (status = 'attempted' and message_id is not null)
  or (status <> 'attempted' and message_id is null)
);

alter table only crm.campaign_recipients
add constraint campaign_recipients_skip_reason_check
check (
  (status = 'skipped' and skip_reason is not null)
  or (status <> 'skipped' and skip_reason is null)
);

-- Every fan-out batch tick's own query: "give me the next N queued rows for
-- this campaign." Partial, since 'attempted'/'skipped' rows are never
-- re-scanned this way again.
create index campaign_recipients_queued_idx
on crm.campaign_recipients (campaign_id, created_at)
where status = 'queued';

create index campaign_recipients_message_id_idx
on crm.campaign_recipients (message_id)
where message_id is not null;

-- [crm] P4-06: the send engine adds four states after 'scheduled'.
alter table crm.campaigns drop constraint campaigns_status_check;
alter table crm.campaigns
add constraint campaigns_status_check
check (status in ('draft', 'scheduled', 'sending', 'paused', 'completed', 'canceled'));

-- A contact's own most recent WHATSAPP address specifically -- unlike
-- crm.preview_segment_count's own lateral join (which picks a contact's
-- latest address regardless of service, fine for a rough count), an actual
-- send through one specific WhatsApp number cannot guess: a contact whose
-- only channel address is Telegram has no resolvable recipient here at all.
create function crm._resolve_contact_whatsapp_address(
  p_organization_id uuid,
  p_contact_id uuid
) returns text
language sql
stable
set search_path to ''
as $$
  select ca.address
  from crm.contact_addresses ca
  where ca.organization_id = p_organization_id
    and ca.contact_id = p_contact_id
    and ca.service = 'whatsapp'::public.service
  order by ca.created_at desc
  limit 1;
$$;

-- Same placeholder-filling job as crm._render_campaign_component_params,
-- for a REAL recipient instead of a test send's no-recipient fallback: a
-- 'field' mapping resolves against the contact's own display_name or
-- custom_fields, not the template's Meta-approved example text. A sibling
-- function, not a shared one with an optional contact param -- the two
-- fallback behaviors (blank-if-missing for a real send vs. the template's
-- own example for a preview) are different enough in intent that forcing
-- one signature to cover both would need its own branching flag anyway.
--
-- [crm] P4-10: a 'tracked_link' entry creates one crm.tracked_links row
-- per placeholder per recipient (so a click can be attributed to this
-- exact recipient) and fills the slot with that link's own short redirect
-- URL instead of the raw destination. This is why the function can no
-- longer be `stable` -- it now writes.
create function crm._render_campaign_recipient_params(
  p_variable_mapping jsonb,
  p_component text,
  p_count int,
  p_contact crm.contacts,
  p_organization_id uuid,
  p_campaign_id uuid,
  p_campaign_recipient_id uuid
) returns jsonb
language plpgsql
set search_path to ''
as $$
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
$$;

-- Internal: attempts ONE recipient -- resolve address, find-or-create the
-- conversation, render and insert the message (the exact same shape
-- crm.send_test_campaign_message already uses), or record a skip. Never
-- raises on a per-recipient problem (a skip is a recorded outcome, not an
-- error) -- the caller's loop must not abort partway through a batch over
-- one bad contact.
create function crm._attempt_campaign_recipient(
  p_campaign crm.campaigns,
  p_contact crm.contacts,
  p_header_n int,
  p_body_n int
) returns void
language plpgsql
set search_path to ''
as $$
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
$$;

-- Internal: does the campaign's own most recent batch of attempts look
-- like Meta is actively rejecting on a marketing-limit basis right now?
-- Checked BEFORE each new batch, not after, so a tripped breaker stops the
-- very next tick rather than one more batch's worth of doomed sends.
--
-- [crm] P4-09 part 3: also matches the raw Meta code. Only the synchronous
-- dispatcher path stamps category 'marketing-limit'; a failure reported
-- later by the status webhook stores Meta's error as-is ({code, title}),
-- so before this fix the breaker never fired for the usual 131049 case.
-- Same three codes _shared/send_policy.ts categorizeMetaErrorCode maps to
-- marketing-limit: 131049 per-person marketing limit, 131063 marketing
-- disabled, 131064 limited after template classification violations
-- (https://developers.facebook.com/documentation/business-messaging/whatsapp/support/error-codes).
-- The code is read inline (both error shapes, as crm._message_error_code
-- does) because that helper is defined later, in 10-29zs.
create function crm._campaign_hitting_marketing_limit(p_campaign_id uuid) returns boolean
language sql
stable
set search_path to ''
as $$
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
        or (case when jsonb_typeof(e -> 'code') = 'number' then (e ->> 'code')::int end)
          in (131049, 131063, 131064)
        or (case when jsonb_typeof(e -> 'error' -> 'code') = 'number' then (e -> 'error' ->> 'code')::int end)
          in (131049, 131063, 131064)
    );
$$;

-- Internal: one fan-out tick for one campaign -- launches a due scheduled
-- campaign (snapshotting its audience), checks the circuit breaker, then
-- attempts up to v_batch_size queued recipients. Called only from
-- crm.sweep_campaign_fan_out's loop (the cron entry point) or directly by
-- a pgTAP test; never exposed over PostgREST (see 10-40_grants.sql).
create function crm._fan_out_campaign_batch(p_campaign crm.campaigns) returns void
language plpgsql
set search_path to ''
as $$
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
  v_category text;
  v_capped text[];
begin
  if p_campaign.status = 'scheduled' and p_campaign.scheduled_at <= now() then
    -- Inlined, not crm.get_segment_contacts -- that wrapper gates on
    -- crm.require_permission, which needs a real auth.uid() session this
    -- cron-driven caller never has. Same "gated public wrapper vs. plain
    -- internal query" split crm._filter_contact_rows/preview_segment_count
    -- already establish for exactly this reason.
    select * into v_segment from crm.segments where id = p_campaign.segment_id;

    -- [crm] P4-09 part 3: a "try again after 24h" follow-up group is not
    -- launched before it unlocks. crm.schedule_campaign already refuses an
    -- earlier time; this is the backstop. The campaign just stays
    -- scheduled and a later tick launches it.
    if v_segment.available_after is not null and v_segment.available_after > now() then
      return;
    end if;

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

    -- [crm] P4-09 part 3: the 24h cooldown backstop, for every MARKETING
    -- campaign. Anyone whose marketing message from this organization
    -- failed with Meta 131049 (per-person marketing limit) in the last 24h
    -- is skipped, visibly, with reason 'marketing_cap_cooldown': Meta asks
    -- to wait 24h, and resending sooner fails again and hurts the number's
    -- quality. 131049 only applies to marketing templates, so a utility
    -- campaign still reaches them. The capped addresses are found once,
    -- from the last 48h of messages (messages_timestamp_idx).
    select upper(t.category) into v_category
    from crm.templates t
    where t.organization_id = p_campaign.organization_id
      and t.organization_address = p_campaign.organization_address
      and t.name = p_campaign.template_name
      and t.language = p_campaign.template_language;

    if v_category = 'MARKETING' then
      select array_agg(distinct m.conversation_address) into v_capped
      from public.messages m
      where m.organization_id = p_campaign.organization_id
        and m.service = 'whatsapp'
        and m.timestamp > now() - interval '48 hours'
        and jsonb_typeof(m.status -> 'failed') = 'string'
        and (m.status ->> 'failed')::timestamp with time zone > now() - interval '24 hours'
        and crm._message_error_code(m.status) = 131049;

      if v_capped is not null then
        update crm.campaign_recipients cr
        set status = 'skipped', skip_reason = 'marketing_cap_cooldown', updated_at = now()
        where cr.campaign_id = p_campaign.id
          and cr.status = 'queued'
          and crm._resolve_contact_whatsapp_address(p_campaign.organization_id, cr.contact_id) = any(v_capped);
      end if;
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

  -- [crm] Pre-pilot hardening: no platform-token fallback, so a number
  -- without its own stored token cannot send. Pause before releasing a
  -- single message (after launch, so the audience is already frozen and
  -- Resume continues normally once the number is reconnected) and alert
  -- the owners (deduped to once a day).
  if not crm._whatsapp_address_has_token(p_campaign.organization_id, p_campaign.organization_address) then
    perform crm.handle_whatsapp_credentials_missing(
      p_campaign.organization_id, p_campaign.organization_address
    );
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
$$;

-- Cron entry point (hand-written migration, like every other pg_cron job
-- here -- db diff cannot model cron.schedule). Every campaign due to
-- launch or already sending gets one batch per tick; a campaign untouched
-- this tick (draft/approved-not-yet-due/paused/completed/canceled) is
-- simply not selected, no per-row branching needed in the loop body.
create function crm.sweep_campaign_fan_out() returns void
language plpgsql
security definer
set search_path to ''
as $$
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
$$;

create function crm.pause_campaign(p_campaign_id uuid) returns void
language plpgsql
security definer
set search_path to ''
as $$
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
$$;

create function crm.resume_campaign(p_campaign_id uuid) returns void
language plpgsql
security definer
set search_path to ''
as $$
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
$$;

-- Cancel is terminal (unlike pause, never resumable) and, unlike pause,
-- actively withdraws whatever it still can: any still-pending message this
-- campaign already created is stamped failed with a 'campaign_canceled'
-- category, the same terminal status shape the dispatcher itself uses for
-- a permanent Meta rejection -- merged, not overwritten, via the existing
-- generic jsonb merge-update trigger (public.merge_update) every other
-- status write on this table already relies on. Already-sent/delivered
-- messages are untouched -- there is no "unsend."
create function crm.cancel_campaign(p_campaign_id uuid) returns void
language plpgsql
security definer
set search_path to ''
as $$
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
$$;

-- Progress for the UI: counts by outcome, read live off public.messages for
-- every 'attempted' row rather than a denormalized copy, so there is
-- nothing to keep in sync. 'failed' here includes a canceled campaign's own
-- withdrawn messages -- cancellation uses the same terminal shape on
-- purpose, so a canceled campaign's progress view reads consistently with
-- any other failure instead of needing a special case.
create function crm.get_campaign_progress(p_campaign_id uuid)
returns table (
  total bigint,
  queued bigint,
  skipped bigint,
  sent bigint,
  delivered bigint,
  read bigint,
  failed bigint,
  pending bigint
)
language plpgsql
stable
security definer
set search_path to ''
as $$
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
$$;

-- A rough, informational-only pre-launch warning, not an enforced cap --
-- Meta's own API still enforces the real limit at send time (the existing
-- marketing-limit error handling). Compares the segment's own total size
-- against the connected number's current numeric tier cap (Meta's own
-- rolling-24h unique-customer limit per tier); does NOT account for anyone
-- already messaged from other sources in that same window, which would
-- need a live rolling count this deliberately skips for simplicity.
create function crm.estimate_campaign_tier_headroom(p_campaign_id uuid)
returns table (audience_count bigint, messaging_limit_tier text, tier_cap int)
language plpgsql
stable
security definer
set search_path to ''
as $$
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
    -- [crm] P4-09 part 3: frozen members for a static segment (see
    -- crm._segment_audience_counts), not its criteria re-run live.
    (select p.total_count from crm._segment_audience_counts(s.id) p),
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
$$;

-- The dead-letter drill-down: every skipped/failed recipient, by name, with
-- its reason. A plain crm.contact_addresses/public.messages join done here
-- rather than client-side, since crm.campaign_recipients.contact_id is a
-- composite FK to crm.contacts(organization_id, id) -- PostgREST's
-- relationship embedding across a composite key is not worth fighting for
-- what is otherwise a one-line join.
create function crm.list_campaign_dead_letters(p_campaign_id uuid)
returns table (
  contact_id uuid,
  display_name text,
  status text,
  skip_reason text,
  error_category text
)
language plpgsql
stable
security definer
set search_path to ''
as $$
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
    cr.contact_id,
    c.display_name,
    cr.status,
    cr.skip_reason,
    m.status -> 'errors' -> 0 ->> 'category'
  from crm.campaign_recipients cr
  join crm.contacts c on c.id = cr.contact_id
  left join public.messages m on m.id = cr.message_id
  where cr.campaign_id = p_campaign_id
    and (cr.status = 'skipped' or (cr.status = 'attempted' and (m.status ->> 'failed') is not null))
  order by cr.updated_at desc;
end;
$$;
