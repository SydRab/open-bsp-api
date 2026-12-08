-- [crm] Pre-pilot hardening, part 1 (2026-12-08): no platform-token
-- fallback. Source of truth: supabase/schemas/10_crm/
-- 10-29zt_whatsapp_credentials_missing.sql and 10-29zo_campaign_send_engine.sql
-- (hand-written per api/api CLAUDE.md while declarative sync is blocked).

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

-- Campaign sender: pause before releasing a batch when the number has no
-- stored token (10-29zo).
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

-- Service role only (the dispatcher, token health, the campaign sweep).
revoke execute on function crm._whatsapp_address_has_token(uuid, text) from public, anon, authenticated;
revoke execute on function crm.handle_whatsapp_credentials_missing(uuid, text, uuid) from public, anon, authenticated;
revoke execute on function crm._move_legacy_whatsapp_tokens_to_vault() from public, anon, authenticated;
grant execute on function crm._whatsapp_address_has_token(uuid, text) to service_role;
grant execute on function crm.handle_whatsapp_credentials_missing(uuid, text, uuid) to service_role;
grant execute on function crm._move_legacy_whatsapp_tokens_to_vault() to service_role;

-- The one-time data fix itself.
select crm._move_legacy_whatsapp_tokens_to_vault();
