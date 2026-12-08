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
