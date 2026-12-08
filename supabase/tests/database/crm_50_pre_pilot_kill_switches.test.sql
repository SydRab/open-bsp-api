-- Pre-pilot hardening, part 3 (10-29zv): inherited features switched off
-- with the platform kill switch, enforced by the database (not only hidden
-- in the UI), and organization creation limited to platform admins.
begin;
\ir _helpers.psql

select plan(30);

select tests.create_user('owner50@test.local') as owner_user \gset
select tests.create_user('other50@test.local') as other_user \gset
select tests.create_user('plain50@test.local') as plain_user \gset
select tests.create_user('padmin50@test.local') as padmin_user \gset
select tests.create_org('owner50@test.local', 'Kill Switch Academy') as org \gset
select tests.create_org('other50@test.local', 'Other Academy') as other_org \gset

-- Catalog --------------------------------------------------------------------------------------

select tests.as_postgres();
select results_eq(
  $$ select key from crm.features where kill_switch order by key $$,
  $$ values ('ai_agents'), ('api_keys'), ('billing_usage'), ('instagram'),
            ('mcp_access'), ('media_preprocessing'), ('webhooks') $$,
  'exactly the pre-pilot features are killed'
);
select ok(
  (select count(*) = 6 from crm.tier_features where tier_id = 'pro' and feature_key in
    ('media_preprocessing', 'instagram', 'mcp_access', 'webhooks', 'api_keys', 'billing_usage')),
  'the new keys are mapped to Pro for when a switch is lifted'
);

-- crm._feature_enabled -------------------------------------------------------------------------

select is(crm._feature_enabled(:'org', 'webhooks'), false, 'a killed feature is off even on Pro');
select is(crm._feature_enabled(:'org', 'inbox'), true, 'an unkilled feature in the tier is on');
select is(crm._feature_enabled(:'org', 'no_such_feature'), false, 'an unknown feature is off (no error)');

insert into crm.organization_features (organization_id, feature_key, enabled) values (:'org', 'webhooks', true);
select is(crm._feature_enabled(:'org', 'webhooks'), false, 'a per-org override cannot beat the kill switch');

select tests.lift_kill_switch('webhooks');
select is(crm._feature_enabled(:'org', 'webhooks'), true, 'with the switch lifted, the override applies');
update billing.subscriptions set tier_id = 'free' where organization_id = :'other_org';
select is(
  crm._feature_enabled(:'other_org', 'webhooks'), false,
  'one org''s override never turns the feature on for another org (Free tier)'
);
update crm.features set kill_switch = true where key = 'webhooks';
delete from crm.organization_features where organization_id = :'org' and feature_key = 'webhooks';
update billing.subscriptions set tier_id = 'pro' where organization_id = :'other_org';

-- AI agents ------------------------------------------------------------------------------------

select tests.as_user('owner50@test.local', 'aal2');
select throws_ok(
  format($$ insert into public.agents (organization_id, name, role) values (%L, 'Bot', 'member') $$, :'org'),
  '42501', null,
  'an owner cannot create an AI agent while ai_agents is killed'
);

select tests.as_postgres();
insert into public.agents (organization_id, name, role) values (:'org', 'Legacy bot', 'member');
select tests.as_user('owner50@test.local', 'aal2');
update public.agents set name = 'Renamed bot' where organization_id = :'org' and name = 'Legacy bot';
delete from public.agents where organization_id = :'org' and name = 'Legacy bot';
select tests.as_postgres();
select is(
  (select count(*)::int from public.agents where organization_id = :'org' and name = 'Legacy bot'),
  1,
  'an existing AI agent can be neither edited nor deleted by the owner while killed'
);
select tests.as_user('owner50@test.local', 'aal2');
update public.agents set name = 'Owner Renamed' where user_id = :'owner_user';
select tests.as_postgres();
select is(
  (select name from public.agents where user_id = :'owner_user'),
  'Owner Renamed',
  'human members are unaffected'
);

select tests.lift_kill_switch('ai_agents');
select tests.as_user('owner50@test.local', 'aal2');
select lives_ok(
  format($$ insert into public.agents (organization_id, name, role) values (%L, 'Bot', 'member') $$, :'org'),
  'with the switch lifted, the owner can create an AI agent'
);
select tests.as_postgres();
update crm.features set kill_switch = true where key = 'ai_agents';

-- Webhooks -------------------------------------------------------------------------------------

select tests.as_user('owner50@test.local', 'aal2');
select throws_ok(
  format($$ insert into public.webhooks (organization_id, table_name, operations, url)
            values (%L, 'contacts_addresses', '{insert}', 'https://example.test/hook') $$, :'org'),
  '42501', null,
  'an owner cannot create a webhook while webhooks is killed'
);

select tests.as_postgres();
insert into public.webhooks (organization_id, table_name, operations, url)
values (:'org', 'contacts_addresses', '{insert}', 'https://example.test/hook-50');
select tests.as_user('owner50@test.local', 'aal2');
select is_empty(
  'select 1 from public.webhooks',
  'an existing webhook is hidden from the owner while killed'
);

select tests.as_postgres();
insert into public.organizations_addresses (organization_id, service, address, status)
values (:'org', 'whatsapp', '910000000050', 'connected');
insert into public.contacts_addresses (organization_id, organization_address, service, address)
values (:'org', '910000000050', 'whatsapp', '919000005001');
select is(
  (select count(*)::int from net.http_request_queue where url = 'https://example.test/hook-50'),
  0,
  'an existing webhook does not fire while killed'
);

select tests.lift_kill_switch('webhooks');
insert into public.contacts_addresses (organization_id, organization_address, service, address)
values (:'org', '910000000050', 'whatsapp', '919000005002');
select is(
  (select count(*)::int from net.http_request_queue where url = 'https://example.test/hook-50'),
  1,
  'with the switch lifted, it fires again'
);
select tests.as_user('owner50@test.local', 'aal2');
select isnt_empty('select 1 from public.webhooks', 'and the owner sees it again');
select tests.as_postgres();
update crm.features set kill_switch = true where key = 'webhooks';

-- API keys -------------------------------------------------------------------------------------

select tests.as_user('owner50@test.local', 'aal2');
select throws_ok(
  format($$ insert into public.api_keys (organization_id, key, role, name) values (%L, 'k50-new', 'member', 'k') $$, :'org'),
  '42501', null,
  'an owner cannot create an API key while api_keys is killed'
);

select tests.as_postgres();
insert into public.api_keys (organization_id, key, role, name) values (:'org', 'k50', 'member', 'k');
select tests.as_api_key('k50');
select is_empty(
  'select 1 from public.organizations',
  'an existing API key authenticates nothing while killed'
);

select tests.as_postgres();
select tests.lift_kill_switch('api_keys');
select tests.as_api_key('k50');
select isnt_empty(
  'select 1 from public.organizations',
  'with the switch lifted, the key works again'
);
select tests.as_postgres();
update crm.features set kill_switch = true where key = 'api_keys';

-- Instagram ------------------------------------------------------------------------------------

select throws_ok(
  format($$ insert into public.organizations_addresses (organization_id, service, address, status)
            values (%L, 'instagram', 'ig-50', 'connected') $$, :'org'),
  'P0001', 'Instagram is not available for this organization',
  'an Instagram account cannot be connected while instagram is killed'
);
select tests.lift_kill_switch('instagram');
select lives_ok(
  format($$ insert into public.organizations_addresses (organization_id, service, address, status)
            values (%L, 'instagram', 'ig-50', 'connected') $$, :'org'),
  'with the switch lifted, it can'
);
update billing.subscriptions set tier_id = 'free' where organization_id = :'other_org';
select throws_ok(
  format($$ insert into public.organizations_addresses (organization_id, service, address, status)
            values (%L, 'instagram', 'ig-50b', 'connected') $$, :'other_org'),
  'P0001', null,
  'but not for an organization whose plan does not include it'
);
update crm.features set kill_switch = true where key = 'instagram';

-- New organizations ----------------------------------------------------------------------------

select tests.as_user('plain50@test.local');
select throws_ok(
  $$ insert into public.organizations (name) values ('Self-made Academy') $$,
  '42501', null,
  'an ordinary signed-in user cannot create an organization'
);
select tests.as_user('owner50@test.local', 'aal2');
select throws_ok(
  $$ insert into public.organizations (name) values ('Second Academy') $$,
  '42501', null,
  'nor can an existing institute owner'
);

select tests.as_postgres();
insert into crm.platform_admins (user_id) values (:'padmin_user');
select tests.as_user('padmin50@test.local');
select lives_ok(
  $$ insert into public.organizations (name) values ('Admin-made Academy') $$,
  'a platform admin can'
);
select tests.as_postgres();
select is(
  (select a.role::text from public.agents a
   join public.organizations o on o.id = a.organization_id
   where o.name = 'Admin-made Academy' and a.user_id = :'padmin_user'),
  'owner',
  'and becomes its first member, to invite the institute''s owner'
);

select tests.as_service();
select lives_ok(
  $$ insert into public.organizations (name) values ('Service-made Academy') $$,
  'the service role (seed, admin tooling) still can'
);

-- Unchanged features ---------------------------------------------------------------------------

select tests.as_postgres();
select is(crm._feature_enabled(:'org', 'broadcasts'), true, 'features outside the list are unaffected');
select is(
  (select count(*)::int from crm.features where kill_switch and key in ('inbox', 'contacts', 'pipeline', 'broadcasts')),
  0,
  'no core feature is killed'
);

select * from finish();
rollback;
