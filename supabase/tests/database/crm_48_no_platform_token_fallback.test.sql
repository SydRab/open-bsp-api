-- Pre-pilot hardening, part 1: no platform-token fallback.
-- A WhatsApp number with no stored token can no longer send on the
-- platform's Meta token (the fallback is gone from the edge functions;
-- see _shared/whatsapp_credentials_test.ts). This file tests what happens
-- next in the database: crm.handle_whatsapp_credentials_missing (alert
-- owners/admins once a day, never from the broken number; pause the
-- number's campaigns and requeue the affected recipient), the campaign
-- sweep's own pre-send check, and the one-time move of legacy raw tokens
-- into Vault.
begin;
\ir _helpers.psql

select plan(22);

select tests.create_user('owner48@test.local') as owner_user \gset
select tests.create_user('admin48@test.local') as admin_user \gset
select tests.create_user('marketing48@test.local') as marketing_user \gset
select tests.create_user('rep48@test.local') as rep_user \gset
select tests.create_user('other48@test.local') as other_user \gset
select tests.create_org('owner48@test.local', 'Credentials Academy') as org \gset
select tests.create_org('other48@test.local', 'Other Academy') as other_org \gset
select tests.add_member(:'org', 'admin48@test.local', 'admin') as admin_agent \gset
select tests.add_member(:'org', 'marketing48@test.local', 'marketing') as marketing_agent \gset
select tests.add_member(:'org', 'rep48@test.local', 'sales_rep') as rep_agent \gset

select tests.as_postgres();
select id as owner_agent from public.agents
where organization_id = :'org' and user_id = :'owner_user' \gset

-- The broken number (no token) is connected first, so it is the default
-- alert sender too. The working number has a token.
insert into public.organizations_addresses (organization_id, service, address, status, created_at)
values
  (:'org', 'whatsapp', '910000000048', 'connected', now() - interval '1 day'),
  (:'org', 'whatsapp', '910000000049', 'connected', now()),
  (:'other_org', 'whatsapp', '910000000050', 'connected', now());
select crm.set_whatsapp_access_token(:'org', '910000000049', 'tenant-token');
select crm.set_whatsapp_access_token(:'other_org', '910000000050', 'other-token');

-- The owner and admin have their own WhatsApp numbers and an approved alert
-- template exists on the broken number, so a WhatsApp alert WOULD be sent
-- from it if the function did not refuse.
update crm.member_roles set whatsapp_address = '919999000048' where agent_id = :'owner_agent';
update crm.member_roles set whatsapp_address = '919999000049' where agent_id = :'admin_agent';
insert into crm.templates (organization_id, organization_address, meta_id, name, category, language, status, components)
values
  (:'org', '910000000048', 'meta-alert-48', 'internal_lead_alert', 'UTILITY', 'en', 'APPROVED',
   '[{"type":"BODY","text":"Alert: {{1}}"}]'::jsonb),
  (:'org', '910000000048', 'meta-offer-48', 'creds_offer', 'MARKETING', 'en', 'APPROVED',
   '[{"type":"BODY","text":"Hi there!"}]'::jsonb),
  (:'org', '910000000049', 'meta-offer-49', 'creds_offer', 'MARKETING', 'en', 'APPROVED',
   '[{"type":"BODY","text":"Hi there!"}]'::jsonb);

-- Token presence -----------------------------------------------------------------------------

select is(crm._whatsapp_address_has_token(:'org', '910000000048'), false, 'a number with no Vault secret has no token');
select is(crm._whatsapp_address_has_token(:'org', '910000000049'), true, 'a number with a Vault secret has a token');
select is(
  crm._whatsapp_address_has_token(:'org', '910000000050'), false,
  'another organization''s token never counts for this organization'
);

select tests.as_user('owner48@test.local');
select throws_ok(
  format($$ select crm.handle_whatsapp_credentials_missing(%L, '910000000048') $$, :'org'),
  '42501', null, 'a member cannot call the alert function directly (service role only)'
);

-- Alert --------------------------------------------------------------------------------------

select tests.as_service();
select crm.handle_whatsapp_credentials_missing(:'org', '910000000048');

select tests.as_postgres();
select results_eq(
  format($$ select agent_id from crm.notifications
            where organization_id = %L and kind = 'whatsapp_credentials_missing' order by agent_id $$, :'org'),
  format($$ select unnest(array[%L, %L]::uuid[]) order by 1 $$, :'owner_agent', :'admin_agent'),
  'the owner and the admin each get one in-app alert; marketing and reps do not'
);
select is(
  (select count(*)::int from public.messages where organization_id = :'org' and organization_address = '910000000048'),
  0,
  'no WhatsApp alert is sent from the broken number itself'
);
select is(
  (select count(*)::int from crm.audit_log where organization_id = :'org' and action = 'number.credentials_missing'),
  1,
  'the alert is audited'
);

select tests.as_service();
select crm.handle_whatsapp_credentials_missing(:'org', '910000000048');
select tests.as_postgres();
select is(
  (select count(*)::int from crm.notifications where organization_id = :'org' and kind = 'whatsapp_credentials_missing'),
  2,
  'a second failure within 24 hours does not alert again'
);
select is(
  (select count(*)::int from crm.notifications where organization_id = :'other_org'),
  0,
  'another organization is never alerted'
);

-- Campaign sweep: pause before sending anything --------------------------------------------

select tests.as_postgres();
insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
values
  (:'org', '910000000048', 'whatsapp', '919000004801', '{"name": "First48"}'),
  (:'org', '910000000048', 'whatsapp', '919000004802', '{"name": "Second48"}');

select tests.as_user('marketing48@test.local');
select crm.create_segment(:'org', 'Everyone 48', 'dynamic', '[]'::jsonb) as seg \gset
select crm.create_campaign(:'org', 'Broken number', '910000000048', 'creds_offer', 'en', :'seg', '[]'::jsonb) as broken_campaign \gset
select crm.submit_campaign_for_approval(:'broken_campaign');
select tests.as_user('owner48@test.local');
select crm.approve_campaign(:'broken_campaign');
select tests.as_user('marketing48@test.local');
select crm.schedule_campaign(:'broken_campaign', (current_date + 365), '10:00');

select tests.as_postgres();
update crm.campaigns set scheduled_at = now() - interval '1 minute' where id = :'broken_campaign';
select crm.sweep_campaign_fan_out();

select is(
  (select status from crm.campaigns where id = :'broken_campaign'),
  'paused',
  'a campaign on a number with no token is paused by the sweep'
);
select results_eq(
  format($$ select status, count(*)::int from crm.campaign_recipients where campaign_id = %L group by status $$, :'broken_campaign'),
  $$ values ('queued'::text, 2) $$,
  'its audience is frozen and every recipient is still queued -- none failed'
);
select is(
  (select count(*)::int from public.messages where organization_id = :'org' and organization_address = '910000000048'),
  0,
  'not a single campaign message was released'
);
select is(
  (select details->>'reason' from crm.audit_log
   where organization_id = :'org' and action = 'campaign.auto_paused' and target_id = :'broken_campaign'),
  'credentials_missing',
  'the pause reason is recorded'
);

-- Resuming before reconnecting pauses it again, still without sending.
select tests.as_user('marketing48@test.local');
select crm.resume_campaign(:'broken_campaign');
select tests.as_postgres();
select crm.sweep_campaign_fan_out();
select is(
  (select status from crm.campaigns where id = :'broken_campaign'),
  'paused',
  'resuming before reconnecting just pauses it again'
);

-- Reconnect (store a token), resume: everyone is sent.
select tests.as_service();
select crm.set_whatsapp_access_token(:'org', '910000000048', 'reconnected-token');
select tests.as_user('marketing48@test.local');
select crm.resume_campaign(:'broken_campaign');
select tests.as_postgres();
select crm.sweep_campaign_fan_out();
select is(
  (select status from crm.campaigns where id = :'broken_campaign'),
  'completed',
  'after reconnecting and resuming, the campaign completes'
);
select is(
  (select count(*)::int from crm.campaign_recipients where campaign_id = :'broken_campaign' and status = 'attempted'),
  2,
  'every recipient is attempted after resuming'
);

-- Dispatcher path: a token that disappears mid-campaign ---------------------------------------

select tests.as_user('marketing48@test.local');
select crm.create_campaign(:'org', 'Mid-flight', '910000000049', 'creds_offer', 'en', :'seg', '[]'::jsonb) as live_campaign \gset
select crm.submit_campaign_for_approval(:'live_campaign');
select tests.as_user('owner48@test.local');
select crm.approve_campaign(:'live_campaign');
select tests.as_user('marketing48@test.local');
select crm.schedule_campaign(:'live_campaign', (current_date + 365), '10:00');
select tests.as_postgres();
insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
values (:'org', '910000000049', 'whatsapp', '919000004801', '{"name": "First48"}')
on conflict do nothing;
update crm.campaigns set scheduled_at = now() - interval '1 minute' where id = :'live_campaign';
select crm.sweep_campaign_fan_out();
-- Simulate "still sending" (the small audience drained in one tick).
update crm.campaigns set status = 'sending' where id = :'live_campaign';

select message_id as failed_message, contact_id as failed_contact
from crm.campaign_recipients where campaign_id = :'live_campaign' and status = 'attempted'
order by created_at limit 1 \gset

select tests.as_service();
select crm.handle_whatsapp_credentials_missing(:'org', '910000000049', :'failed_message');
select tests.as_postgres();

select is(
  (select status from crm.campaigns where id = :'live_campaign'),
  'paused',
  'the dispatcher''s first credentials_missing failure pauses the campaign'
);
select results_eq(
  format($$ select status, message_id from crm.campaign_recipients where campaign_id = %L and contact_id = %L $$,
    :'live_campaign', :'failed_contact'),
  $$ values ('queued'::text, null::uuid) $$,
  'the failed recipient is put back in the queue, to be retried on resume'
);
select is(
  (select count(*)::int from crm.campaign_recipients
   where campaign_id = :'live_campaign' and contact_id <> :'failed_contact' and status = 'queued'),
  0,
  'other recipients are untouched'
);

-- Legacy raw tokens move into Vault -----------------------------------------------------------

select tests.as_postgres();
insert into public.organizations_addresses (organization_id, service, address, status, extra)
values (:'org', 'whatsapp', '910000000051', 'connected', '{"access_token": "legacy-raw-token", "phone_number": "51"}');

select is(crm._move_legacy_whatsapp_tokens_to_vault(), 1, 'one legacy token is moved');
select is(
  (select crm.get_whatsapp_access_token(:'org', '910000000051')),
  'legacy-raw-token',
  'the legacy token is now in Vault'
);
select is(
  (select extra ? 'access_token' from public.organizations_addresses
   where organization_id = :'org' and address = '910000000051'),
  false,
  'the raw token is stripped from extra (other keys kept)'
);

select * from finish();
rollback;
