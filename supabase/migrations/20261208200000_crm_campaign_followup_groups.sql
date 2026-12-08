-- [crm] P4-09 part 3: one-click follow-up groups, the 24h "try again"
-- lock, the 131049 cooldown skip at launch, and the auto-pause fix.
-- Source of truth: supabase/schemas/10_crm/10-29zm_segments.sql,
-- 10-29zn_campaigns.sql, 10-29zo_campaign_send_engine.sql,
-- 10-29zs_campaign_analytics.sql, 10-40_grants.sql.

alter table crm.segments
add column source_campaign_id uuid,
add column source_bucket text,
add column available_after timestamp with time zone;

alter table only crm.segments
add constraint segments_source_bucket_check
check (
  source_bucket is null
  or (
    type = 'static'
    and source_bucket in ('delivered_not_read', 'read_not_replied', 'clicked_not_replied', 'marketing_capped')
  )
);

alter table only crm.segments
add constraint segments_available_after_check
check (available_after is null or source_bucket is not null);

alter table only crm.segments
add constraint segments_source_campaign_id_fkey
foreign key (source_campaign_id) references crm.campaigns(id) on delete set null;

-- Segments: follow-up groups can be renamed but never re-filtered or
-- refreshed; static segments are counted by their frozen members.

create or replace function crm.update_segment(
  p_segment_id uuid,
  p_name text,
  p_criteria jsonb
) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_segment crm.segments;
begin
  select * into v_segment from crm.segments where id = p_segment_id;
  if not found then
    raise exception 'segment not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_segment.organization_id, 'broadcasts.create');

  -- [crm] P4-09 part 3: a follow-up group can be renamed, never
  -- re-filtered -- its empty criteria would otherwise match everyone.
  if v_segment.source_bucket is not null then
    if p_criteria is distinct from v_segment.criteria then
      raise exception 'a follow-up group is a fixed list from a campaign; its conditions cannot be changed'
        using errcode = '22023';
    end if;
    update crm.segments set name = trim(p_name) where id = p_segment_id;
    return;
  end if;

  perform 1 from crm._filter_contact_rows(v_segment.organization_id, p_criteria) limit 1;

  update crm.segments
  set name = trim(p_name), criteria = p_criteria
  where id = p_segment_id;

  -- A static segment's old membership was built from the old criteria --
  -- never left stale once the criteria it was built from has changed.
  if v_segment.type = 'static' then
    perform crm.refresh_segment(p_segment_id);
  end if;
end;
$$;

-- Re-evaluates a static segment's criteria right now and replaces its
-- membership snapshot. A no-op (not an error) for a dynamic segment --
-- it has no snapshot to refresh, since every read already re-evaluates
-- live.
create or replace function crm.refresh_segment(p_segment_id uuid) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_segment crm.segments;
begin
  select * into v_segment from crm.segments where id = p_segment_id;
  if not found then
    raise exception 'segment not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_segment.organization_id, 'broadcasts.create');

  if v_segment.type <> 'static' then
    return;
  end if;

  -- [crm] P4-09 part 3: refreshing a follow-up group would re-run its
  -- empty criteria and replace the campaign result with every contact.
  if v_segment.source_bucket is not null then
    raise exception 'a follow-up group is a fixed list from a campaign and cannot be refreshed'
      using errcode = '22023';
  end if;

  delete from crm.segment_members where segment_id = p_segment_id;

  insert into crm.segment_members (organization_id, segment_id, contact_id)
  select v_segment.organization_id, p_segment_id, c.id
  from crm._filter_contact_rows(v_segment.organization_id, v_segment.criteria) c;

  update crm.segments set refreshed_at = now() where id = p_segment_id;
end;
$$;

-- [crm] P4-09 part 3: internal. A saved segment's audience size, the way a
-- campaign will actually see it: a dynamic segment counts its live
-- criteria (crm.preview_segment_count), a static one counts its frozen
-- members -- which is what the fan-out really snapshots. Before this, the
-- cost and tier estimates re-ran a static segment's criteria live, so they
-- drifted from the snapshot, and for a follow-up group (empty criteria)
-- they would have counted every contact. Same consent lookup as
-- crm.preview_segment_count. No grant: called only from
-- crm.estimate_campaign_cost and crm.estimate_campaign_tier_headroom,
-- which check broadcasts.create first.
create function crm._segment_audience_counts(p_segment_id uuid)
returns table (total_count bigint, opted_in_count bigint)
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_segment crm.segments;
begin
  select * into v_segment from crm.segments where id = p_segment_id;
  if not found then
    return query select 0::bigint, 0::bigint;
    return;
  end if;

  if v_segment.type = 'dynamic' then
    return query
    select p.total_count, p.opted_in_count
    from crm.preview_segment_count(v_segment.organization_id, v_segment.criteria) p;
    return;
  end if;

  return query
  select
    count(*),
    count(*) filter (where consent.status = 'opted_in')
  from crm.segment_members sm
  left join lateral (
    select ca2.service, ca2.address
    from crm.contact_addresses ca2
    where ca2.contact_id = sm.contact_id and ca2.organization_id = v_segment.organization_id
    order by ca2.created_at desc
    limit 1
  ) ca on true
  left join lateral (
    select conv2.organization_address
    from public.conversations conv2
    where conv2.organization_id = v_segment.organization_id
      and conv2.service = ca.service and conv2.address = ca.address
    order by conv2.last_inbound_at desc nulls last
    limit 1
  ) conv on true
  left join lateral (
    select cc.status
    from crm.contacts_consent cc
    where cc.organization_id = v_segment.organization_id
      and cc.organization_address = conv.organization_address
      and cc.service = ca.service and cc.address = ca.address
    order by cc.seq desc
    limit 1
  ) consent on true
  where sm.segment_id = p_segment_id;
end;
$$;

-- Campaigns: the scheduling lock and the static-segment estimate.

-- p_local_date/p_local_time are wall-clock in the organization's own
-- timezone -- same `(date || time)::timestamp at time zone tz` conversion
-- crm.upcoming_trial_slots (P3-08) already uses, converted here instead of
-- client-side since the UI has no reliable way to know the tenant's own
-- timezone rules (DST etc.) the way Postgres's tz database does.
create or replace function crm.schedule_campaign(
  p_campaign_id uuid,
  p_local_date date,
  p_local_time text
) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_organization_id uuid;
  v_tz text;
  v_scheduled_at timestamp with time zone;
  v_available_after timestamp with time zone;
begin
  select organization_id into v_organization_id from crm.campaigns where id = p_campaign_id;
  if v_organization_id is null then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_organization_id, 'broadcasts.create');

  -- [crm] P4-05: scheduling is the last step before a real send could ever
  -- fire (once P4-06 exists) -- never allowed on unreviewed content.
  if (select approval_status from crm.campaigns where id = p_campaign_id) <> 'approved' then
    raise exception 'a campaign must be approved before it can be scheduled' using errcode = '22023';
  end if;

  select coalesce(timezone, 'Asia/Kolkata') into v_tz
  from crm.organization_profiles where organization_id = v_organization_id;

  v_scheduled_at := (p_local_date::text || ' ' || p_local_time)::timestamp at time zone v_tz;

  if v_scheduled_at <= now() then
    raise exception 'scheduled time must be in the future' using errcode = '22023';
  end if;

  -- [crm] P4-09 part 3: a "try again after 24h" follow-up group stays
  -- locked until Meta's per-person marketing limit (131049) has had 24h to
  -- reset. Sending earlier just fails again and hurts the number's quality.
  select s.available_after into v_available_after
  from crm.campaigns c
  join crm.segments s on s.id = c.segment_id
  where c.id = p_campaign_id;

  if v_available_after is not null and v_scheduled_at < v_available_after then
    raise exception 'this follow-up group can be sent from % (%): Meta asks to wait 24 hours after its marketing limit',
      to_char(v_available_after at time zone v_tz, 'YYYY-MM-DD HH24:MI'), v_tz
      using errcode = '22023';
  end if;

  update crm.campaigns
  set status = 'scheduled', scheduled_at = v_scheduled_at
  where id = p_campaign_id;

  perform crm.write_audit(
    v_organization_id, 'campaign.scheduled', 'campaign', p_campaign_id::text,
    jsonb_build_object('scheduled_at', v_scheduled_at)
  );
end;
$$;

-- billing.costs (upstream OpenBSP's own rate table, seeded but unused by
-- any function anywhere until now -- same "reserved, never consumed"
-- pattern this project keeps finding in its own catalogs) keys WhatsApp
-- rows as (provider: 'whatsapp', product: '<category>/<country>'). Reads
-- the row with the latest effective_at that has already passed, same
-- "pick the current rate" semantics billing's own cost tables are seeded
-- to support (see e.g. the google gemini-3.8-flash two-tier seed). India
-- rows are seeded by this task's own migration (20261102.../crm_campaigns),
-- sourced from third-party research, not Meta's own authoritative rate
-- card file (unreachable at build time) -- flagged there, not assumed
-- exact.
create or replace function crm.estimate_campaign_cost(p_campaign_id uuid)
returns table (
  audience_count bigint,
  opted_in_count bigint,
  rate numeric,
  currency text,
  estimated_total numeric
)
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_campaign crm.campaigns;
  v_category text;
  v_rate numeric;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_campaign.organization_id, 'broadcasts.create');

  select lower(t.category) into v_category
  from crm.templates t
  where t.organization_id = v_campaign.organization_id
    and t.organization_address = v_campaign.organization_address
    and t.name = v_campaign.template_name
    and t.language = v_campaign.template_language;

  if v_category is not null then
    select (c.pricing->>'price')::numeric into v_rate
    from billing.costs c
    where c.provider = 'whatsapp'
      and c.product = v_category || '/in'
      and c.effective_at <= now()
    order by c.effective_at desc
    limit 1;
  end if;

  return query
  select
    p.total_count,
    p.opted_in_count,
    v_rate,
    'INR'::text,
    case when v_rate is null then null else round(p.opted_in_count * v_rate, 4) end
  -- [crm] P4-09 part 3: crm._segment_audience_counts, not
  -- preview_segment_count(criteria) -- a static segment is counted by its
  -- frozen members, which is what the fan-out really sends to.
  from crm._segment_audience_counts(v_campaign.segment_id) p;
end;
$$;

-- Send engine: auto-pause fix, launch lock, 24h cooldown skip.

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
create or replace function crm._campaign_hitting_marketing_limit(p_campaign_id uuid) returns boolean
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
create or replace function crm._fan_out_campaign_batch(p_campaign crm.campaigns) returns void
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

-- A rough, informational-only pre-launch warning, not an enforced cap --
-- Meta's own API still enforces the real limit at send time (the existing
-- marketing-limit error handling). Compares the segment's own total size
-- against the connected number's current numeric tier cap (Meta's own
-- rolling-24h unique-customer limit per tier); does NOT account for anyone
-- already messaged from other sources in that same window, which would
-- need a live rolling count this deliberately skips for simplicity.
create or replace function crm.estimate_campaign_tier_headroom(p_campaign_id uuid)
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

-- Analytics: the marketing_capped list bucket and follow-up groups.

-- Internal: the recipients of one bucket, with who they are. Reads the same
-- crm._campaign_recipient_outcomes the counts read, so a list always
-- matches its count. Keyset pagination on recipient_id (p_after = the last
-- id of the previous page), never an offset; p_limit null = every row.
-- Names, phones and rep names are joined after the page is cut.
-- Buckets: all, delivered_not_read, read_not_replied, replied, clicked,
-- clicked_not_replied, failed, failed:<failure group>, opted_out, skipped,
-- stage_moved, pending, marketing_capped (part 3: Meta 131049, or skipped
-- by the 24h cooldown -- the "try again after 24h" group).
create or replace function crm._campaign_bucket_rows(
  p_campaign_id uuid,
  p_visible_agents uuid[],
  p_bucket text,
  p_after uuid,
  p_limit int
)
returns table (
  recipient_id uuid,
  contact_id uuid,
  display_name text,
  phone text,
  assigned_to uuid,
  assigned_to_name text,
  recipient_status text,
  skip_reason text,
  sent_at timestamp with time zone,
  delivered_at timestamp with time zone,
  read_at timestamp with time zone,
  failed_at timestamp with time zone,
  error_code int,
  failure_group text,
  replied_at timestamp with time zone,
  first_click_at timestamp with time zone,
  opted_out_at timestamp with time zone,
  stage_moved_at timestamp with time zone
)
language sql
stable
set search_path to ''
as $$
  with page as materialized (
    select o.*
    from crm._campaign_recipient_outcomes(p_campaign_id, p_visible_agents) o
    where (p_after is null or o.recipient_id > p_after)
      and case
        when p_bucket = 'all' then true
        when p_bucket = 'delivered_not_read' then o.delivered_at is not null and o.read_at is null
        when p_bucket = 'read_not_replied' then o.read_at is not null and o.replied_at is null
        when p_bucket = 'replied' then o.replied_at is not null
        when p_bucket = 'clicked' then o.first_click_at is not null
        when p_bucket = 'clicked_not_replied' then o.first_click_at is not null and o.replied_at is null
        when p_bucket = 'failed' then o.failed_at is not null
        when p_bucket like 'failed:%' then o.failure_group = substr(p_bucket, 8)
        when p_bucket = 'opted_out' then o.opted_out_at is not null
        when p_bucket = 'skipped' then o.recipient_status = 'skipped'
        when p_bucket = 'stage_moved' then o.stage_moved_at is not null
        when p_bucket = 'marketing_capped' then
          o.failure_group = 'marketing_cap' or o.skip_reason = 'marketing_cap_cooldown'
        when p_bucket = 'pending' then
          o.recipient_status <> 'skipped' and o.failed_at is null and o.sent_at is null
        else false
      end
    order by o.recipient_id
    limit p_limit
  )
  select
    p.recipient_id,
    p.contact_id,
    c.display_name,
    coalesce(m.conversation_address, ca.address),
    p.assigned_to,
    ag.name,
    p.recipient_status,
    p.skip_reason,
    p.sent_at,
    p.delivered_at,
    p.read_at,
    p.failed_at,
    p.error_code,
    p.failure_group,
    p.replied_at,
    p.first_click_at,
    p.opted_out_at,
    p.stage_moved_at
  from page p
  join crm.campaign_recipients cr on cr.id = p.recipient_id
  join crm.contacts c on c.id = p.contact_id
  left join public.messages m on m.id = cr.message_id
  left join lateral (
    -- No message (skipped): the contact's newest WhatsApp address, if any.
    select ca2.address
    from crm.contact_addresses ca2
    where m.id is null
      and ca2.organization_id = cr.organization_id
      and ca2.contact_id = p.contact_id
      and ca2.service = 'whatsapp'
    order by ca2.created_at desc
    limit 1
  ) ca on true
  left join public.agents ag on ag.id = p.assigned_to
  order by p.recipient_id;
$$;

-- Internal: shared entry checks for the list and the export. Returns the
-- campaign's organization and the caller's list scope, or raises
-- (P0002 unknown campaign, 42501 no list access, 22023 unknown bucket).
create or replace function crm._campaign_list_access(p_campaign_id uuid, p_bucket text, out organization_id uuid, out scope text)
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  select c.organization_id into organization_id from crm.campaigns c where c.id = p_campaign_id;
  if organization_id is null then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  scope := crm._campaign_list_scope(organization_id);
  if scope is null then
    raise exception 'permission denied: campaign recipient lists' using errcode = '42501';
  end if;

  if p_bucket is null or not (
    p_bucket in (
      'all', 'delivered_not_read', 'read_not_replied', 'replied', 'clicked', 'clicked_not_replied',
      'failed', 'opted_out', 'skipped', 'stage_moved', 'pending', 'marketing_capped'
    )
    or p_bucket ~ '^failed:[a-z_]+$'
  ) then
    raise exception 'unknown bucket: %', p_bucket using errcode = '22023';
  end if;
end;
$$;

-- Turns one result bucket into a static segment ("follow-up group") that a
-- new campaign can target. Members are frozen from the same
-- crm._campaign_recipient_outcomes the counts and lists read, so the group
-- matches the list the user was looking at. Buckets:
--   delivered_not_read, read_not_replied, clicked_not_replied
--   marketing_capped -- Meta 131049, or skipped by the 24h cooldown. Locked
--     with available_after = the latest cap in the group + 24h (for a
--     cooldown skip, the skip time + 24h -- its cap was at most 24h
--     before that, so this is never early).
-- broadcasts.create only (it creates a sendable audience). Raises 22023 for
-- an unknown bucket or an empty group, rather than saving an empty list.
create function crm.create_followup_segment(
  p_campaign_id uuid,
  p_bucket text,
  p_name text default null
) returns uuid
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_campaign crm.campaigns;
  v_id uuid;
  v_count bigint;
  v_available_after timestamp with time zone;
  v_name text;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_campaign.organization_id, 'broadcasts.create');

  if p_bucket is null
    or p_bucket not in ('delivered_not_read', 'read_not_replied', 'clicked_not_replied', 'marketing_capped')
  then
    raise exception 'unknown follow-up group: %', p_bucket using errcode = '22023';
  end if;

  v_name := left(coalesce(
    nullif(trim(p_name), ''),
    case p_bucket
      when 'delivered_not_read' then 'Delivered, not read'
      when 'read_not_replied' then 'Read, no reply'
      when 'clicked_not_replied' then 'Clicked, no reply'
      when 'marketing_capped' then 'Try again after 24h'
    end || ' – ' || v_campaign.name
  ), 100);

  with picked as materialized (
    select
      o.contact_id,
      case when o.failure_group = 'marketing_cap' then o.failed_at else cr.updated_at end as capped_at
    from crm._campaign_recipient_outcomes(p_campaign_id, null) o
    join crm.campaign_recipients cr on cr.id = o.recipient_id
    where case p_bucket
      when 'delivered_not_read' then o.delivered_at is not null and o.read_at is null
      when 'read_not_replied' then o.read_at is not null and o.replied_at is null
      when 'clicked_not_replied' then o.first_click_at is not null and o.replied_at is null
      when 'marketing_capped' then
        o.failure_group = 'marketing_cap' or o.skip_reason = 'marketing_cap_cooldown'
      else false
    end
  ),
  seg as (
    insert into crm.segments (
      organization_id, name, type, criteria, refreshed_at,
      source_campaign_id, source_bucket, available_after
    )
    select
      v_campaign.organization_id, v_name, 'static', '[]'::jsonb, now(),
      p_campaign_id, p_bucket,
      case when p_bucket = 'marketing_capped'
        then (select max(p.capped_at) from picked p) + interval '24 hours'
      end
    where exists (select 1 from picked)
    returning id, available_after
  ),
  members as (
    insert into crm.segment_members (organization_id, segment_id, contact_id)
    select v_campaign.organization_id, seg.id, p.contact_id
    from seg, picked p
    on conflict do nothing
    returning 1
  )
  select seg.id, seg.available_after, (select count(*) from members)
  into v_id, v_available_after, v_count
  from seg;

  if v_id is null then
    raise exception 'nobody is in this group' using errcode = '22023';
  end if;

  perform crm.write_audit(
    v_campaign.organization_id, 'segment.followup_created', 'segment', v_id::text,
    jsonb_build_object(
      'campaign_id', p_campaign_id, 'bucket', p_bucket, 'count', v_count,
      'available_after', v_available_after
    )
  );

  return v_id;
end;
$$;

-- Grants. New functions are executable by PUBLIC by default; the
-- schema-wide revoke in 10-40_grants.sql only covers functions that existed
-- when it ran.
revoke execute on function crm._segment_audience_counts(uuid) from public, anon, authenticated;
revoke execute on function crm.create_followup_segment(uuid, text, text) from public, anon;
grant execute on function crm.create_followup_segment(uuid, text, text) to authenticated;
