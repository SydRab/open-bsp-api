-- [crm] Pre-pilot hardening part 3 (2026-12-08): kill switches for the
-- inherited features we are not ready to support, and organization creation
-- limited to platform admins. Hand-written (declarative sync blocked, see
-- CLAUDE.md); function and policy DDL copied verbatim from
-- schemas/10_crm/10-29zv_pre_pilot_kill_switches.sql, 10-29zu, and the two
-- upstream functions marked [crm] in 02-03 and 04-01.

-- Catalog (data). Killed for every organization; mapped to Pro for when a
-- switch is lifted later (no tier_features FK to billing.tiers, see 10-18).
insert into crm.features (key, category, label, description, kill_switch, sort_order) values
  ('media_preprocessing', 'modules', 'Media pre-processing', 'Transcribes audio and reads images and documents with an external AI service.', true, 120),
  ('instagram', 'modules', 'Instagram', 'Instagram direct messages.', true, 130),
  ('mcp_access', 'modules', 'MCP access', 'Lets outside AI tools read and act on this organization through the MCP server.', true, 140),
  ('webhooks', 'modules', 'Webhooks', 'Sends this organization''s events to outside servers.', true, 150),
  ('api_keys', 'modules', 'API keys', 'Programmatic access with API keys.', true, 160),
  ('billing_usage', 'modules', 'Quotas and usage', 'Statistics > Quotas and Usage pages.', true, 170);

update crm.features set kill_switch = true, updated_at = now() where key = 'ai_agents';

insert into crm.tier_features (tier_id, feature_key)
select 'pro', k from unnest(array[
  'media_preprocessing', 'instagram', 'mcp_access', 'webhooks', 'api_keys', 'billing_usage'
]) k
on conflict do nothing;

create function crm._feature_enabled(
  p_organization_id uuid,
  p_feature_key text
) returns boolean
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_kill_switch boolean;
  v_override boolean;
  v_tier_id text;
begin
  select f.kill_switch into v_kill_switch
  from crm.features f
  where f.key = p_feature_key;
  if not found or v_kill_switch then
    return false;
  end if;

  select o.enabled into v_override
  from crm.organization_features o
  where o.organization_id = p_organization_id
    and o.feature_key = p_feature_key
    and (o.expires_at is null or o.expires_at > now());
  if found then
    return v_override;
  end if;

  select s.tier_id into v_tier_id
  from billing.subscriptions s
  where s.organization_id = p_organization_id;
  if not found then
    return true;
  end if;

  return exists (
    select 1 from crm.tier_features tf
    where tf.tier_id = v_tier_id and tf.feature_key = p_feature_key
  );
end;
$$;

-- AI agents: creating, editing or removing an AI agent row (no user_id)
-- needs the ai_agents feature. Human members are untouched.
create policy "crm: ai agents need the ai_agents feature (insert)"
on public.agents
as restrictive
for insert
to authenticated, anon
with check (
  user_id is not null
  or crm._feature_enabled(organization_id, 'ai_agents')
);

create policy "crm: ai agents need the ai_agents feature (update)"
on public.agents
as restrictive
for update
to authenticated, anon
using (
  user_id is not null
  or crm._feature_enabled(organization_id, 'ai_agents')
)
with check (
  user_id is not null
  or crm._feature_enabled(organization_id, 'ai_agents')
);

create policy "crm: ai agents need the ai_agents feature (delete)"
on public.agents
as restrictive
for delete
to authenticated, anon
using (
  user_id is not null
  or crm._feature_enabled(organization_id, 'ai_agents')
);

-- Webhooks: every command needs the webhooks feature. Existing webhooks
-- also stop firing (public.notify_webhook, one [crm] line).
create policy "crm: webhooks need the webhooks feature"
on public.webhooks
as restrictive
for all
to authenticated, anon
using (crm._feature_enabled(organization_id, 'webhooks'))
with check (crm._feature_enabled(organization_id, 'webhooks'));

-- API keys: every command needs the api_keys feature. Existing keys also
-- stop authenticating (public.get_authorized_orgs, one [crm] line).
create policy "crm: api keys need the api_keys feature"
on public.api_keys
as restrictive
for all
to authenticated, anon
using (crm._feature_enabled(organization_id, 'api_keys'))
with check (crm._feature_enabled(organization_id, 'api_keys'));

-- New organizations: platform admins only. The upstream "users can create
-- orgs" policy stays; this restrictive one narrows it. A platform admin who
-- creates an institute becomes its first member and invites the owner.
-- The service role (seed, admin tooling) bypasses RLS as before.
create policy "crm: only platform admins create organizations"
on public.organizations
as restrictive
for insert
to authenticated
with check (crm.is_platform_admin());


create or replace function crm.block_disabled_channel_addresses() returns trigger
language plpgsql
set search_path to ''
as $$
begin
  if new.service in ('whatsapp-web'::public.service, 'slack'::public.service) and new.status = 'connected' then
    raise exception 'The % channel is disabled on this platform', new.service
      using errcode = 'P0001',
            hint = 'Only the official WhatsApp Cloud API is supported.';
  end if;
  -- [crm] Pre-pilot hardening part 3: Instagram needs its feature
  -- (kill switch / plan, 10-29zv).
  if new.service = 'instagram'::public.service
     and new.status = 'connected'
     and not crm._feature_enabled(new.organization_id, 'instagram') then
    raise exception 'Instagram is not available for this organization'
      using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create or replace function public.notify_webhook() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  webhook_record record;
  headers jsonb;
begin
  -- loop through all matching webhooks
  for webhook_record in
    select w.url, w.token
    from public.webhooks w
    where new.organization_id = w.organization_id
      and w.table_name = tg_table_name::public.webhook_table
      and lower(tg_op)::public.webhook_operation = any(w.operations)
      -- [crm] Pre-pilot hardening: webhooks need their feature (10-29zv).
      and crm._feature_enabled(w.organization_id, 'webhooks')
    limit 3
  loop
    -- prepare headers
    headers := case
      when webhook_record.token is not null then
        jsonb_build_object(
          'content-type', 'application/json',
          'authorization', 'Bearer ' || webhook_record.token
        )
      else
        jsonb_build_object(
          'content-type', 'application/json'
        )
      end;

    -- send webhook notification
    perform net.http_post(
      url := webhook_record.url,
      body := jsonb_build_object(
        'data', to_jsonb(new),
        'entity', tg_table_name,
        'action', lower(tg_op)
      ),
      headers := headers
    );
  end loop;

  return new;
end;
$$;

create or replace function public.get_authorized_orgs(role public.role default 'member') returns setof uuid
language plpgsql
security definer
set search_path to ''
as $$
declare
  req_level int;
  api_key text;
  org_id uuid;
begin
  req_level := case role::text
    when 'owner' then 3
    when 'admin' then 2
    else 1 -- 'member'
  end;

  -- First, try JWT authentication via auth.uid()
  if auth.uid() is not null then
    -- Aliased because the parameter is also called `role`: a bare `role` here
    -- would resolve to it, and every caller would come back an owner.
    --
    -- No invitation clause: an agents row is a member, full stop. It used to
    -- also have to exclude rows whose invitation was still pending, and every
    -- helper that forgot to was a hole. Invitations are their own table now.
    return query select a.organization_id from public.agents a
    where
      a.user_id = auth.uid()
    -- A deleted agent is a former member: this is what makes marking the row
    -- revoke access rather than merely rename it.
    and a.deleted_at is null
    -- [crm] A suspended or pending-deletion organization is invisible to
    -- every policy that goes through here (P1-01, docs/upstream-edits.md).
    and not exists (
      select 1 from crm.organization_profiles p
      where p.organization_id = a.organization_id
        and p.status <> 'active'
    )
    and (
      case a.role
        when 'owner' then 3
        when 'admin' then 2
        else 1 -- 'member'
      end
    ) >= req_level;

    -- Authenticated but lacking the requested role: return the empty set so RLS
    -- subqueries can fall through to other OR-combined policies (e.g. a member
    -- editing themselves while an owner-only policy is also evaluated).
    -- Raising here would short-circuit the whole RLS evaluation.
    -- raise exception using
    --   errcode = '42501',
    --   message = format('insufficient permissions, %s role required', role::text);
    return;
  end if;

  -- Fallback to API key authentication
  api_key := current_setting('request.headers', true)::json->>'api-key';

  if api_key is not null then
    select a.organization_id into org_id
    from public.api_keys a
    where a.key = api_key
    -- [crm] Same suspension filter as the JWT branch.
    and not exists (
      select 1 from crm.organization_profiles p
      where p.organization_id = a.organization_id
        and p.status <> 'active'
    )
    -- [crm] Pre-pilot hardening: API keys need their feature (10-29zv).
    and crm._feature_enabled(a.organization_id, 'api_keys')
    and (
      case (a.role::text)
        when 'owner' then 3
        when 'admin' then 2
        else 1 -- 'member'
      end
    ) >= req_level;

    if org_id is not null then
      return next org_id;
    end if;
    -- Same reasoning as the JWT branch: invalid key or insufficient role returns
    -- the empty set, not a raise. Validate api-key existence at the request edge
    -- (e.g. a pre-request hook) if you want loud failure for missing/invalid keys.
    -- raise exception using
    --   errcode = '42501',
    --   message = format('invalid api key or insufficient permissions, %s role required', role::text);
    return;
  end if;

  raise exception using
    errcode = '42501',
    message = 'authentication required',
    hint = 'use api-key header or jwt authentication';
end;
$$;

revoke all on function crm._feature_enabled(uuid, text) from public;
grant execute on function crm._feature_enabled(uuid, text) to anon, authenticated, service_role;
