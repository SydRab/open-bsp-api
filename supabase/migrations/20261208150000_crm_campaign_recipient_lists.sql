-- [crm] P4-09 part 2: per-recipient lists, CSV export, campaign picker for reps.
-- Source of truth: supabase/schemas/10_crm/10-29zs_campaign_analytics.sql.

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
-- stage_moved, pending.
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
      'failed', 'opted_out', 'skipped', 'stage_moved', 'pending'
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

-- Privileges --------------------------------------------------------------
revoke execute on function crm._campaign_list_scope(uuid) from public, anon, authenticated;
revoke execute on function crm._campaign_bucket_rows(uuid, uuid[], text, uuid, int) from public, anon, authenticated;
revoke execute on function crm._campaign_list_access(uuid, text) from public, anon, authenticated;
revoke execute on function crm.list_campaign_recipients(uuid, text, uuid, int) from public, anon;
revoke execute on function crm.export_campaign_recipients(uuid, text) from public, anon;
revoke execute on function crm.list_campaigns_for_results(uuid) from public, anon;
grant execute on function crm.list_campaign_recipients(uuid, text, uuid, int) to authenticated;
grant execute on function crm.export_campaign_recipients(uuid, text) to authenticated;
grant execute on function crm.list_campaigns_for_results(uuid) to authenticated;
