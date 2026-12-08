-- Pre-pilot hardening, part 2: WhatsApp Web and Slack are disabled at the
-- backend (10-29zu_disabled_channels.sql). Connecting them is refused;
-- outgoing messages on them are stored failed and never armed for the
-- dispatcher; the official WhatsApp and local channels are unaffected;
-- Slack's token-refresh cron is gone.
begin;
\ir _helpers.psql

select plan(10);

select tests.create_user('owner49@test.local') as owner_user \gset
select tests.create_org('owner49@test.local', 'Channels Academy') as org \gset

select tests.as_postgres();

select throws_ok(
  format($$ insert into public.organizations_addresses (organization_id, service, address, status)
            values (%L, 'whatsapp-web', '910000000049', 'connected') $$, :'org'),
  'P0001', 'The whatsapp-web channel is disabled on this platform',
  'a WhatsApp Web number cannot be connected'
);
select throws_ok(
  format($$ insert into public.organizations_addresses (organization_id, service, address, status)
            values (%L, 'slack', 'T049', 'connected') $$, :'org'),
  'P0001', 'The slack channel is disabled on this platform',
  'a Slack workspace cannot be connected'
);

-- Disconnected rows are still allowed (upstream cleanup paths), but cannot
-- be switched back on.
insert into public.organizations_addresses (organization_id, service, address, status)
values (:'org', 'whatsapp-web', '910000000049', 'disconnected');
select throws_ok(
  format($$ update public.organizations_addresses set status = 'connected'
            where organization_id = %L and service = 'whatsapp-web' $$, :'org'),
  'P0001', null,
  'a disconnected WhatsApp Web number cannot be reconnected'
);

select lives_ok(
  format($$ insert into public.organizations_addresses (organization_id, service, address, status)
            values (%L, 'whatsapp', '910000000149', 'connected') $$, :'org'),
  'the official WhatsApp channel still connects'
);

-- Messages ------------------------------------------------------------------------------------

insert into public.conversations (id, organization_id, organization_address, address, service, name) values
  ('49000000-0000-0000-0000-000000000001', :'org', '910000000049', '919000004901', 'whatsapp-web', 'Web chat'),
  ('49000000-0000-0000-0000-000000000002', :'org', '910000000149', '919000004901', 'whatsapp', 'Cloud chat');

insert into public.messages (organization_id, conversation_id, organization_address, conversation_address, service, content, status)
values (:'org', '49000000-0000-0000-0000-000000000001', '910000000049', '919000004901', 'whatsapp-web',
        '{"version": "1", "type": "text", "kind": "text", "text": "hi"}', '{"pending": "2026-12-08T00:00:00Z"}');

select is(
  (select status ->> 'pending' from public.messages where organization_id = :'org' and service = 'whatsapp-web'),
  null,
  'an outgoing WhatsApp Web message is never armed for the dispatcher'
);
select is(
  (select status -> 'errors' -> 0 ->> 'category' from public.messages where organization_id = :'org' and service = 'whatsapp-web'),
  'channel_disabled',
  'it is stored failed with the reason channel_disabled'
);
select isnt(
  (select status ->> 'failed' from public.messages where organization_id = :'org' and service = 'whatsapp-web'),
  null,
  'it carries a failed timestamp'
);

insert into public.messages (organization_id, conversation_id, organization_address, conversation_address, service, content, status)
values (:'org', '49000000-0000-0000-0000-000000000002', '910000000149', '919000004901', 'whatsapp',
        '{"version": "1", "type": "text", "kind": "text", "text": "hi"}', '{"pending": "2026-12-08T00:00:00Z"}');
select isnt(
  (select status ->> 'pending' from public.messages where organization_id = :'org' and service = 'whatsapp'),
  null,
  'an outgoing official WhatsApp message is still armed'
);
select is(
  (select status -> 'errors' from public.messages where organization_id = :'org' and service = 'whatsapp'),
  null,
  'and is not marked failed'
);

select is(
  (select count(*)::int from cron.job where jobname = 'refresh-slack-tokens'),
  0,
  'the Slack token-refresh cron is unscheduled'
);

select * from finish();
rollback;
