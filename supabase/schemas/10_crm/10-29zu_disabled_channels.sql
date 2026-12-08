-- [crm] Pre-pilot hardening (2026-12-08): WhatsApp Web (the unofficial
-- whatsmeow bridge, CLAUDE.md "No unofficial WhatsApp libraries, ever") and
-- Slack are switched off at the backend. The upstream code, the service enum
-- values and the functions stay in place for clean OpenBSP merges; the
-- functions answer 410 (_shared/crm_disabled_channels.ts) and these two
-- triggers make sure the database cannot route anything to them either.
--
-- Hard-disabled, not a per-tenant feature flag: these are platform
-- decisions, so no override can turn them back on.

-- A WhatsApp Web or Slack number/workspace can no longer be connected (or
-- reconnected). Rows can still be written as disconnected, so upstream
-- disconnect/cleanup paths keep working.
create function crm.block_disabled_channel_addresses() returns trigger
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

create trigger crm_block_disabled_channel_addresses
before insert or update of status, service
on public.organizations_addresses
for each row
execute function crm.block_disabled_channel_addresses();

-- An outgoing message on a disabled channel is stored as failed instead of
-- armed (pending), so neither the dispatcher trigger nor the 12-hour retry
-- cron (both require status->>'pending') ever sends it anywhere. Named zz_
-- so it runs after every other before-insert trigger on messages.
create function crm.fail_disabled_channel_messages() returns trigger
language plpgsql
set search_path to ''
as $$
begin
  if new.service in ('whatsapp-web'::public.service, 'slack'::public.service)
     and new.sender_address is null
     and new.status ->> 'pending' is not null then
    new.status := jsonb_build_object(
      'pending', null,
      'failed', now(),
      'errors', jsonb_build_array(jsonb_build_object(
        'category', 'channel_disabled',
        'message', 'This channel is disabled on this platform.'
      ))
    );
  end if;
  return new;
end;
$$;

create trigger zz_crm_fail_disabled_channel_messages
before insert
on public.messages
for each row
execute function crm.fail_disabled_channel_messages();
