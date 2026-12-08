-- [crm] Pre-pilot hardening (2026-12-08): the platform-token fallback is
-- gone (_shared/whatsapp_credentials.ts). A WhatsApp number with no stored
-- token now fails its sends with the category 'credentials_missing'
-- instead of quietly sending on the platform's own Meta token (CLAUDE.md,
-- "Tenant-isolated WhatsApp billing"). This file is what happens next:
-- campaigns on that number are paused (not failed recipient by recipient),
-- and the owners and admins are told to reconnect the number.

alter table crm.notifications drop constraint notifications_kind_check;
alter table crm.notifications
add constraint notifications_kind_check
check (kind in (
  'lead_sla_breached', 'lead_escalated_to_manager', 'lead_auto_reassigned',
  'task_due',
  'trial_booked',
  'lead_assigned',
  'template_category_flagged',
  'number_health_degraded',
  -- [crm] Pre-pilot hardening
  'whatsapp_credentials_missing'
));

-- True when this organization's WhatsApp number has a token in Vault --
-- the same lookup crm.get_whatsapp_access_token does, without returning
-- the secret. Used by the campaign sender before it releases a batch.
create function crm._whatsapp_address_has_token(
  p_organization_id uuid,
  p_address text
) returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select exists (
    select 1
    from public.organizations_addresses a
    join vault.decrypted_secrets s on s.id = (a.extra->>'access_token_secret_id')::uuid
    where a.organization_id = p_organization_id
      and a.service = 'whatsapp'
      and a.address = p_address
      and coalesce(s.decrypted_secret, '') <> ''
  );
$$;

-- Called by the WhatsApp dispatcher (with the failed message's id) and by
-- the daily token-health check (without one). Service role only.
--
-- 1. Campaigns: if the failed message was a campaign recipient's, that
--    recipient goes back in the queue, so nothing is lost. Every sending
--    campaign from this number is paused (same paused state and Resume
--    button as P4-06; the reason is in the audit entry, like the other
--    auto-pauses). Resuming before reconnecting just pauses it again on
--    the next sweep, without sending anything.
-- 2. Alert: every owner and admin gets an in-app notification, at most once
--    per number per 24 hours. The WhatsApp copy goes out only if the alert
--    sender is a different number that does have a token -- the broken
--    number cannot send it, and trying would only fail again.
create function crm.handle_whatsapp_credentials_missing(
  p_organization_id uuid,
  p_address text,
  p_message_id uuid default null
) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_campaign_id uuid;
  v_sender_address text;
  v_can_whatsapp boolean;
  v_agent_id uuid;
  v_message_id uuid;
  v_notified int := 0;
  v_via_whatsapp int := 0;
  v_body text;
begin
  if p_message_id is not null then
    update crm.campaign_recipients cr
    set status = 'queued', message_id = null, updated_at = now()
    where cr.message_id = p_message_id
      and cr.organization_id = p_organization_id
      and cr.status = 'attempted';
  end if;

  for v_campaign_id in
    update crm.campaigns c
    set status = 'paused', updated_at = now()
    where c.organization_id = p_organization_id
      and c.organization_address = p_address
      and c.status = 'sending'
    returning c.id
  loop
    perform crm.write_audit(
      p_organization_id, 'campaign.auto_paused', 'campaign', v_campaign_id::text,
      jsonb_build_object('reason', 'credentials_missing')
    );
  end loop;

  if exists (
    select 1 from crm.audit_log l
    where l.organization_id = p_organization_id
      and l.action = 'number.credentials_missing'
      and l.target_id = p_address
      and l.created_at > now() - interval '24 hours'
  ) then
    return;
  end if;

  v_body := format(
    'WhatsApp number %s has no stored access key, so it cannot send. Reconnect it under Integrations > WhatsApp. Paused campaigns can be resumed after that.',
    p_address
  );

  -- Same sender choice as crm._send_internal_whatsapp_alert.
  select ((select r.value from crm.resolve_setting(
    p_organization_id, 'notifications.whatsapp_sender_address'
  ) r) #>> '{}')
  into v_sender_address;

  if v_sender_address is null or v_sender_address = '' then
    select oa.address into v_sender_address
    from public.organizations_addresses oa
    where oa.organization_id = p_organization_id
      and oa.service = 'whatsapp' and oa.status = 'connected'
    order by oa.created_at asc
    limit 1;
  end if;

  v_can_whatsapp := v_sender_address is not null
    and v_sender_address <> p_address
    and crm._whatsapp_address_has_token(p_organization_id, v_sender_address);

  for v_agent_id in
    select id from public.agents
    where organization_id = p_organization_id and role in ('owner', 'admin')
  loop
    perform crm._create_notification(
      p_organization_id, v_agent_id, 'whatsapp_credentials_missing',
      'WhatsApp number needs reconnecting', v_body
    );
    v_notified := v_notified + 1;

    if v_can_whatsapp then
      v_message_id := crm._send_internal_whatsapp_alert(
        p_organization_id, v_agent_id, 'internal_lead_alert', v_body
      );
      if v_message_id is not null then
        v_via_whatsapp := v_via_whatsapp + 1;
      end if;
    end if;
  end loop;

  perform crm.write_audit(
    p_organization_id, 'number.credentials_missing', 'organization_address', p_address,
    jsonb_build_object(
      'message_id', p_message_id,
      'owners_notified', v_notified,
      'owners_notified_via_whatsapp', v_via_whatsapp
    )
  );
end;
$$;

-- One-time data fix, run by the pre-pilot hardening migration (and kept as
-- a function so it is tested and can be re-run safely): numbers connected
-- before P2-02 (2026-10-22) may still carry a raw token in
-- extra.access_token -- readable by any member through PostgREST -- with
-- no Vault secret. Until now they sent on the platform fallback; without
-- it they would stop. Each such token moves into Vault, then every raw
-- extra.access_token on a number that has a Vault secret is stripped
-- (merge-patch: a null removes the key). Returns how many were moved.
create function crm._move_legacy_whatsapp_tokens_to_vault() returns int
language plpgsql
security definer
set search_path to ''
as $$
declare
  r record;
  v_moved int := 0;
begin
  for r in
    select organization_id, address, extra->>'access_token' as token
    from public.organizations_addresses
    where service = 'whatsapp'
      and coalesce(extra->>'access_token', '') <> ''
      and extra->>'access_token_secret_id' is null
  loop
    perform crm.set_whatsapp_access_token(r.organization_id, r.address, r.token);
    v_moved := v_moved + 1;
  end loop;

  update public.organizations_addresses
  set extra = jsonb_build_object('access_token', null)
  where service = 'whatsapp'
    and extra ? 'access_token'
    and extra->>'access_token_secret_id' is not null;

  return v_moved;
end;
$$;
