-- [crm] P4-09: campaign analytics. Everything here is read-only and
-- computed live from data other tasks already write -- nothing is
-- denormalized into a second copy that could drift:
--   - delivery state: public.messages.status (sent/delivered/read/failed
--     timestamps + errors[] + pricing), via crm.campaign_recipients.message_id
--     (P4-06). pricing is captured from Meta's status webhook since P4-09
--     (_shared/whatsapp_webhook_processing.ts); campaigns sent before that
--     simply have no pricing data, shown as "not available", not guessed.
--   - replies: inbound public.messages (sender_address set) in the same
--     conversation within 72h of sending -- the same window Interakt uses,
--     fixed here so numbers are comparable across campaigns.
--   - clicks: crm.tracked_links/crm.link_clicks (P4-10), human clicks only.
--   - opt-outs: crm.contacts_consent (P4-01/P4-02), opted_out within 72h.
--   - stage moves: crm.audit_log lead.stage_changed/lead.status_changed
--     within 7 days of the recipient's reply or first click.
--
-- Access (crm._campaign_analytics_scope): 'all' for broadcasts.create, or
-- reports.view with lead_scope 'all' (owner/admin/sales_manager/marketing/
-- finance by default); 'own'/'team' for pipeline.view with that lead_scope
-- (sales_rep) -- those callers see ONLY recipients whose lead is assigned
-- to them (or their team), in counts as well as lists. Anyone else: 42501.

-- Internal: the Meta error code of a message's first error, wherever it
-- lives. A status-webhook failure stores Meta's WebhookError as-is
-- ({code, title, ...}); a synchronous dispatcher failure stores the Graph
-- API error body ({error: {code, ...}, category}); a send-policy block or a
-- campaign cancel stores {category, message} with no code at all.
create function crm._message_error_code(p_status jsonb) returns int
language sql
immutable
set search_path to ''
as $$
  select coalesce(
    case when jsonb_typeof(p_status -> 'errors' -> 0 -> 'code') = 'number'
      then (p_status -> 'errors' -> 0 ->> 'code')::int end,
    case when jsonb_typeof(p_status -> 'errors' -> 0 -> 'error' -> 'code') = 'number'
      then (p_status -> 'errors' -> 0 -> 'error' ->> 'code')::int end
  );
$$;

-- Internal: one plain-language failure group per failed recipient. Codes
-- checked against Meta's own list on 2026-12-08:
-- https://developers.facebook.com/documentation/business-messaging/whatsapp/support/error-codes
--   131049  per-user marketing limit ("healthy ecosystem engagement")
--   131026  not a WhatsApp number / old app / terms not accepted
--   131050  recipient stopped marketing messages in WhatsApp itself
--   130403  this business blocked the user
--   131047  24h window closed
--   131008/131009/131051/131053, 132000/132001/132005/132007/132012/
--   132015/132016/132018, 132068/132069  template or parameter problems
--   131042/134011 payment; 131031/368/130497/131048 account restricted;
--   131063 marketing disabled on Cloud API; 131064 limit after template
--   classification violations -- all "account or payment"
--   4/2/80007/130429/131056/133016  rate limits (retried for 12h first)
-- category values come from our own code: send-policy blocks
-- (_shared/send_policy.ts) and crm.cancel_campaign.
create function crm._campaign_failure_group(p_code int, p_category text) returns text
language sql
immutable
set search_path to ''
as $$
  select case
    when p_category = 'campaign_canceled' then 'canceled'
    when p_category = 'marketing_cap' then 'own_frequency_cap'
    when p_category = 'opted_out' or p_code in (131050, 130403) then 'opted_out'
    when p_category = 'window_closed' or p_code = 131047 then 'window_closed'
    when p_code = 131049 then 'marketing_cap'
    when p_code = 131026 then 'not_on_whatsapp'
    when p_code in (
      131008, 131009, 131051, 131053, 132000, 132001, 132005, 132007, 132012,
      132015, 132016, 132018, 132068, 132069
    ) then 'template_problem'
    when p_code in (131042, 134011, 131031, 368, 130497, 131048, 131063, 131064) then 'account_or_payment'
    when p_code in (2, 4, 80007, 130429, 131056, 133016) then 'rate_limit'
    else 'other'
  end;
$$;

-- Internal: what the caller may see of a campaign's results in this org.
-- 'all' | 'own' | 'team' | null (no access).
create function crm._campaign_analytics_scope(p_organization_id uuid) returns text
language sql
stable
security definer
set search_path to ''
as $$
  select case
    when crm.has_permission(p_organization_id, 'broadcasts.create') then 'all'
    when crm.has_permission(p_organization_id, 'reports.view')
      and crm.resolve_lead_scope(p_organization_id) = 'all' then 'all'
    when crm.has_permission(p_organization_id, 'pipeline.view')
      and crm.resolve_lead_scope(p_organization_id) in ('own', 'team')
      then crm.resolve_lead_scope(p_organization_id)
    else null
  end;
$$;

-- Internal: the agent ids whose assigned leads the caller may see, for a
-- non-'all' scope -- the same own/team predicate crm._lead_visible_to_caller
-- (10-29w) uses, computed once per call instead of per row. null = no
-- restriction ('all').
create function crm._campaign_visible_agents(p_organization_id uuid, p_scope text) returns uuid[]
language sql
stable
security definer
set search_path to ''
as $$
  select case p_scope
    when 'all' then null
    when 'own' then array[(crm.caller_agent(p_organization_id)).id]
    when 'team' then array(
      select tm2.agent_id
      from crm.team_members tm1
      join crm.team_members tm2 on tm2.team_id = tm1.team_id
      where tm1.agent_id = (crm.caller_agent(p_organization_id)).id
      union
      select (crm.caller_agent(p_organization_id)).id
    )
    else array[]::uuid[]
  end;
$$;

-- Internal: one row per campaign recipient with its full outcome. The one
-- source both the counts and the per-recipient lists read from, so a count
-- and its drill-down list can never disagree. Each lookup is a lateral
-- probe down an existing index (messages_org_conv_timestamp_idx,
-- link tracker FKs, contacts_consent_lookup_idx, audit_log_lead_target_idx),
-- never a scan of a whole table.
create function crm._campaign_recipient_outcomes(p_campaign_id uuid, p_visible_agents uuid[])
returns table (
  recipient_id uuid,
  contact_id uuid,
  lead_id uuid,
  assigned_to uuid,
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
  pricing_type text,
  pricing_category text,
  stage_moved_at timestamp with time zone
)
language sql
stable
set search_path to ''
as $$
  -- Timestamps are inline expressions, not a helper function: a function
  -- with its own search_path is never inlined, and calling one several
  -- times per row was 5x slower over 5,000 recipients. 'materialized'
  -- computes them once per row before the lateral probes reuse them.
  -- (messages.status.read is a per-reader map for group chats -- see
  -- _shared/types/status_types.ts -- so only a string is ever cast.)
  with raw as materialized (
    select
      cr.id as recipient_id,
      cr.organization_id,
      cr.contact_id,
      cr.status as recipient_status,
      cr.skip_reason,
      l.id as lead_id,
      l.assigned_to,
      m.conversation_id,
      m.organization_address,
      m.conversation_address,
      m.status as ms,
      case when jsonb_typeof(m.status -> 'failed') = 'string' then (m.status ->> 'failed')::timestamp with time zone end as failed_at,
      case when jsonb_typeof(m.status -> 'sent') = 'string' then (m.status ->> 'sent')::timestamp with time zone end as raw_sent,
      case when jsonb_typeof(m.status -> 'delivered') = 'string' then (m.status ->> 'delivered')::timestamp with time zone end as raw_delivered,
      case when jsonb_typeof(m.status -> 'read') = 'string' then (m.status ->> 'read')::timestamp with time zone end as raw_read
    from crm.campaign_recipients cr
    left join crm.leads l on l.organization_id = cr.organization_id and l.contact_id = cr.contact_id
    left join public.messages m on m.id = cr.message_id
    where cr.campaign_id = p_campaign_id
      and (p_visible_agents is null or l.assigned_to = any(p_visible_agents))
  ),
  st as materialized (
    -- A failure is terminal and wins: Meta can report 'sent' and then
    -- 'failed' for the same message.
    select
      b.*,
      case when b.failed_at is null then coalesce(b.raw_sent, b.raw_delivered, b.raw_read) end as ok_sent_at,
      case when b.failed_at is null then coalesce(b.raw_delivered, b.raw_read) end as ok_delivered_at,
      case when b.failed_at is null then b.raw_read end as ok_read_at,
      case when b.failed_at is not null then crm._message_error_code(b.ms) end as error_code
    from raw b
  )
  select
    s.recipient_id,
    s.contact_id,
    s.lead_id,
    s.assigned_to,
    s.recipient_status,
    s.skip_reason,
    s.ok_sent_at,
    s.ok_delivered_at,
    s.ok_read_at,
    s.failed_at,
    s.error_code,
    case
      when s.recipient_status = 'skipped' then 'skipped'
      when s.failed_at is not null
        then crm._campaign_failure_group(s.error_code, s.ms -> 'errors' -> 0 ->> 'category')
    end,
    r.replied_at,
    k.first_click_at,
    o.opted_out_at,
    s.ms -> 'pricing' ->> 'type',
    s.ms -> 'pricing' ->> 'category',
    sm.stage_moved_at
  from st s
  left join lateral (
    select min(i.timestamp) as replied_at
    from public.messages i
    where s.ok_sent_at is not null
      and i.organization_id = s.organization_id
      and i.conversation_id = s.conversation_id
      and i.sender_address is not null
      and i.timestamp > s.ok_sent_at
      and i.timestamp <= s.ok_sent_at + interval '72 hours'
  ) r on true
  left join lateral (
    select min(lc.created_at) as first_click_at
    from crm.tracked_links tl
    join crm.link_clicks lc on lc.tracked_link_id = tl.id
    where tl.campaign_recipient_id = s.recipient_id
      and not lc.is_bot
  ) k on true
  left join lateral (
    select min(cc.created_at) as opted_out_at
    from crm.contacts_consent cc
    where s.ok_sent_at is not null
      and cc.organization_id = s.organization_id
      and cc.organization_address = s.organization_address
      and cc.service = 'whatsapp'
      and cc.address = s.conversation_address
      and cc.status = 'opted_out'
      and cc.created_at > s.ok_sent_at
      and cc.created_at <= s.ok_sent_at + interval '72 hours'
  ) o on true
  left join lateral (
    select min(a.created_at) as stage_moved_at
    from crm.audit_log a
    where s.lead_id is not null
      and least(r.replied_at, k.first_click_at) is not null
      and a.organization_id = s.organization_id
      and a.target_type = 'lead'
      and a.target_id = s.lead_id::text
      and a.action in ('lead.stage_changed', 'lead.status_changed')
      and a.created_at > least(r.replied_at, k.first_click_at)
      and a.created_at <= least(r.replied_at, k.first_click_at) + interval '7 days'
  ) sm on true;
$$;

-- The stage-move probe above: one lead's audit entries in a time range.
-- Partial, since only lead entries are ever probed this way.
create index audit_log_lead_target_idx
on crm.audit_log (organization_id, target_id, created_at)
where target_type = 'lead';

-- Results for one campaign, as one aggregated row. Read is a minimum
-- (people with read receipts off never show as read). Cost fields are
-- only returned for scope 'all' -- a rep has no use for them.
--   actual_cost   = recipients Meta marked billable (pricing.type
--                   'regular'), per pricing category, x the current
--                   billing.costs '<category>/in' rate (P4-04; approximate)
--   estimated_cost = every non-skipped recipient x the campaign template's
--                   own category rate -- the snapshot equivalent of
--                   crm.estimate_campaign_cost's pre-launch figure
--   pricing_known = sent recipients whose status carries Meta pricing at
--                   all; 0 for campaigns sent before P4-09 captured it
create function crm.get_campaign_analytics(p_campaign_id uuid)
returns table (
  scope text,
  audience bigint,
  skipped bigint,
  pending bigint,
  sent bigint,
  delivered bigint,
  read bigint,
  failed bigint,
  replied bigint,
  clicked bigint,
  opted_out bigint,
  stage_moved bigint,
  pricing_known bigint,
  billable bigint,
  billable_by_category jsonb,
  actual_cost numeric,
  estimated_cost numeric,
  currency text,
  failures jsonb
)
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_campaign crm.campaigns;
  v_scope text;
  v_template_rate numeric;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  v_scope := crm._campaign_analytics_scope(v_campaign.organization_id);
  if v_scope is null then
    raise exception 'permission denied: campaign results' using errcode = '42501';
  end if;

  if v_scope = 'all' then
    select (c.pricing ->> 'price')::numeric into v_template_rate
    from crm.templates t
    join billing.costs c
      on c.provider = 'whatsapp' and c.product = lower(t.category) || '/in' and c.effective_at <= now()
    where t.organization_id = v_campaign.organization_id
      and t.organization_address = v_campaign.organization_address
      and t.name = v_campaign.template_name
      and t.language = v_campaign.template_language
    order by c.effective_at desc
    limit 1;
  end if;

  return query
  with o as (
    select * from crm._campaign_recipient_outcomes(
      p_campaign_id, crm._campaign_visible_agents(v_campaign.organization_id, v_scope)
    )
  ),
  billed as (
    select o.pricing_category as category, count(*) as n
    from o
    where o.sent_at is not null and o.pricing_type = 'regular'
    group by o.pricing_category
  ),
  billed_cost as (
    select
      b.category,
      b.n,
      (
        select (c.pricing ->> 'price')::numeric
        from billing.costs c
        where c.provider = 'whatsapp' and c.product = b.category || '/in' and c.effective_at <= now()
        order by c.effective_at desc
        limit 1
      ) as rate
    from billed b
  ),
  fails as (
    select o.failure_group, o.error_code, count(*) as n
    from o
    where o.failure_group is not null
    group by o.failure_group, o.error_code
  )
  select
    v_scope,
    (select count(*) from o),
    (select count(*) from o where o.recipient_status = 'skipped'),
    (
      select count(*) from o
      where o.recipient_status <> 'skipped' and o.failed_at is null and o.sent_at is null
    ),
    (select count(*) from o where o.sent_at is not null),
    (select count(*) from o where o.delivered_at is not null),
    (select count(*) from o where o.read_at is not null),
    (select count(*) from o where o.failed_at is not null),
    (select count(*) from o where o.replied_at is not null),
    (select count(*) from o where o.first_click_at is not null),
    (select count(*) from o where o.opted_out_at is not null),
    (select count(*) from o where o.stage_moved_at is not null),
    (select count(*) from o where o.sent_at is not null and o.pricing_type is not null),
    (select coalesce(sum(bc.n), 0)::bigint from billed_cost bc),
    case when v_scope = 'all' then
      (select coalesce(jsonb_object_agg(bc.category, bc.n), '{}'::jsonb) from billed_cost bc)
    end,
    case when v_scope = 'all' then
      (select round(sum(bc.n * bc.rate), 2) from billed_cost bc)
    end,
    case when v_scope = 'all' and v_template_rate is not null then
      round((select count(*) from o where o.recipient_status <> 'skipped') * v_template_rate, 2)
    end,
    'INR'::text,
    (
      select coalesce(
        jsonb_agg(
          jsonb_build_object('group', f.failure_group, 'code', f.error_code, 'count', f.n)
          order by f.n desc, f.failure_group, f.error_code
        ),
        '[]'::jsonb
      )
      from fails f
    );
end;
$$;

-- P4-09 part 2: per-recipient lists, CSV export, and the campaign picker
-- that lets reps (no reports.view, no broadcasts.create) reach the results
-- of campaigns that touched their own leads.
--
-- Lists show names and phone numbers, so the bar is higher than for counts:
-- scope 'all' additionally needs broadcasts.create or deals.view_all
-- (owner/admin/marketing/sales_manager by default) -- finance and viewer see
-- counts only. Reps ('own'/'team') get lists of their own assigned rows.
-- Export needs list access with scope 'all' AND contacts.export.

-- Internal: the caller's list scope -- crm._campaign_analytics_scope, minus
-- 'all' for callers without broadcasts.create or deals.view_all.
create function crm._campaign_list_scope(p_organization_id uuid) returns text
language sql
stable
security definer
set search_path to ''
as $$
  select case
    when s.scope = 'all'
      and not crm.has_permission(p_organization_id, 'broadcasts.create')
      and not crm.has_permission(p_organization_id, 'deals.view_all')
      then null
    else s.scope
  end
  from (select crm._campaign_analytics_scope(p_organization_id) as scope) s;
$$;

-- Internal: the recipients of one bucket, with who they are. Reads the same
-- crm._campaign_recipient_outcomes the counts read, so a list always
-- matches its count. Keyset pagination on recipient_id (p_after = the last
-- id of the previous page), never an offset; p_limit null = every row.
-- Names, phones and rep names are joined after the page is cut.
-- Buckets: all, delivered_not_read, read_not_replied, replied, clicked,
-- clicked_not_replied, failed, failed:<failure group>, opted_out, skipped,
-- stage_moved, pending, marketing_capped (part 3: Meta 131049, or skipped
-- by the 24h cooldown -- the "try again after 24h" group).
create function crm._campaign_bucket_rows(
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
create function crm._campaign_list_access(p_campaign_id uuid, p_bucket text, out organization_id uuid, out scope text)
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

-- One page of a bucket's recipients (default 50, at most 200). A rep sees
-- only rows whose lead is assigned to them (or their team).
create function crm.list_campaign_recipients(
  p_campaign_id uuid,
  p_bucket text default 'all',
  p_after uuid default null,
  p_limit int default 50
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
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_access record;
begin
  select * into v_access from crm._campaign_list_access(p_campaign_id, p_bucket);

  return query
  select * from crm._campaign_bucket_rows(
    p_campaign_id,
    crm._campaign_visible_agents(v_access.organization_id, v_access.scope),
    p_bucket,
    p_after,
    least(greatest(coalesce(p_limit, 50), 1), 200)
  );
end;
$$;

-- Every recipient of a bucket, for a CSV the UI builds itself (the
-- crm.export_contacts pattern, P3-11b). Scope 'all' with contacts.export
-- only -- reps cannot export. Each export is audited with the bucket and
-- the row count, never the rows themselves.
create function crm.export_campaign_recipients(p_campaign_id uuid, p_bucket text default 'all')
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
language plpgsql
volatile
security definer
set search_path to ''
as $$
declare
  v_access record;
  v_count bigint;
begin
  select * into v_access from crm._campaign_list_access(p_campaign_id, p_bucket);
  if v_access.scope <> 'all' then
    raise exception 'permission denied: campaign export needs access to every recipient' using errcode = '42501';
  end if;
  perform crm.require_permission(v_access.organization_id, 'contacts.export');

  return query
  select * from crm._campaign_bucket_rows(p_campaign_id, null, p_bucket, null, null);
  get diagnostics v_count = row_count;

  perform crm.write_audit(
    v_access.organization_id,
    'campaign.recipients_exported',
    'campaign',
    p_campaign_id::text,
    jsonb_build_object('bucket', p_bucket, 'count', v_count)
  );
end;
$$;

-- The campaigns whose results the caller can open: every launched campaign
-- for scope 'all'; for a rep, only launched campaigns that reached at least
-- one lead assigned to them (or their team). This is how a rep -- who has
-- no Statistics menu and no broadcast access -- finds results at all.
create function crm.list_campaigns_for_results(p_organization_id uuid)
returns table (
  id uuid,
  name text,
  status text,
  scheduled_at timestamp with time zone,
  created_at timestamp with time zone,
  scope text
)
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_scope text := crm._campaign_analytics_scope(p_organization_id);
  v_agents uuid[];
begin
  if v_scope is null then
    raise exception 'permission denied: campaign results' using errcode = '42501';
  end if;
  v_agents := crm._campaign_visible_agents(p_organization_id, v_scope);

  return query
  select c.id, c.name, c.status, c.scheduled_at, c.created_at, v_scope
  from crm.campaigns c
  where c.organization_id = p_organization_id
    and c.status in ('sending', 'paused', 'completed', 'canceled')
    and (
      v_agents is null
      or exists (
        select 1
        from crm.campaign_recipients cr
        join crm.leads l on l.organization_id = cr.organization_id and l.contact_id = cr.contact_id
        where cr.campaign_id = c.id and l.assigned_to = any(v_agents)
      )
    )
  order by coalesce(c.scheduled_at, c.created_at) desc;
end;
$$;

-- Part 3: one-click follow-up groups ------------------------------------------------------

-- A follow-up group remembers the campaign it came from. Set null (not
-- cascade) when that campaign is deleted: the group itself is still a
-- valid list, and source_bucket keeps it marked as a follow-up group.
alter table only crm.segments
add constraint segments_source_campaign_id_fkey
foreign key (source_campaign_id) references crm.campaigns(id) on delete set null;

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
