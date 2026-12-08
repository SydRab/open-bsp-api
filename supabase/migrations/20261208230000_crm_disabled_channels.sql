-- [crm] Pre-pilot hardening part 2 (2026-12-08): WhatsApp Web and Slack
-- disabled at the backend. Hand-written (declarative sync blocked, see
-- CLAUDE.md); the function and trigger DDL below is copied verbatim from
-- supabase/schemas/10_crm/10-29zu_disabled_channels.sql.

-- Existing connections go first, before the trigger that forbids them.
update public.organizations_addresses
set status = 'disconnected'
where service in ('whatsapp-web', 'slack') and status = 'connected';

-- Anything still armed on those channels will never be sent.
update public.messages
set status = jsonb_build_object(
  'pending', null,
  'failed', now(),
  'errors', jsonb_build_array(jsonb_build_object(
    'category', 'channel_disabled',
    'message', 'This channel is disabled on this platform.'
  ))
)
where service in ('whatsapp-web', 'slack')
  and sender_address is null
  and status ->> 'pending' is not null;

-- Slack's 4-hourly token refresh would only call a disabled function.
select cron.unschedule('refresh-slack-tokens')
where exists (select 1 from cron.job where jobname = 'refresh-slack-tokens');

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

-- Trigger-only functions.
revoke all on function crm.block_disabled_channel_addresses() from public, anon, authenticated;
revoke all on function crm.fail_disabled_channel_messages() from public, anon, authenticated;
