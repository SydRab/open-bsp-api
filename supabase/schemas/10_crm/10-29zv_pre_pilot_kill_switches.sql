-- [crm] Pre-pilot hardening (2026-12-08): inherited OpenBSP features we are
-- not ready to support are hidden in the UI AND refused by the backend,
-- with all upstream code kept. The switch is the platform feature kill
-- switch (P1-09, crm.features.kill_switch), not role permissions: owners
-- hold every permission, so only a platform-level switch can stop them. It
-- applies to every institute, shows in the Admin console, and can be lifted
-- later without a code change.
--
-- Feature keys (seeded, killed, by migration 20261208240000):
--   ai_agents            AI agents (existing key, now killed)
--   media_preprocessing  Gemini media pre-processing (edge guard only)
--   instagram            Instagram connection
--   mcp_access           MCP server / "Allow access" (edge guard only)
--   webhooks             Settings > Webhooks
--   api_keys             Settings > API keys
--   billing_usage        Statistics > Quotas and Usage (UI only: the same
--                        billing tables feed Settings > Plan)
--
-- Also here: only platform admins can create organizations.

-- Same precedence as crm.has_feature (kill switch, then a live per-org
-- override, then the tier; no subscription = everything), but without its
-- membership check, so it can run inside RLS policies, triggers and
-- service-role edge functions. It reveals only whether a feature is on for
-- an organization id the caller already knows. An unknown key is off.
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

-- Instagram: a connected Instagram address needs the instagram feature;
-- enforced in crm.block_disabled_channel_addresses (10-29zu).
