-- P4-10: link tracker. A campaign variable-mapping placeholder of type
-- 'tracked_link' resolves to a short, per-recipient redirect URL at
-- fan-out time, backed by crm.tracked_links/crm.link_clicks. This file
-- tests: the save-time URL-scheme validation, the real redirect-URL
-- substitution at fan-out, crm.record_link_click (the edge function's own
-- entry point), crm.get_link_click_stats' total/unique-human math and
-- permission gate, and cross-org isolation on both new tables.
begin;
\ir _helpers.psql

select plan(18);

select tests.create_user('owner@test.local') as owner_user \gset
select tests.create_user('marketing@test.local') as marketing_user \gset
select tests.create_user('rep@test.local') as rep_user \gset
select tests.create_org('owner@test.local', 'Link Tracker Academy') as org \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'marketing@test.local', 'marketing') as marketing_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'rep@test.local', 'sales_rep') as rep_agent \gset

select tests.create_user('other-owner@test.local') as other_owner_user \gset
select tests.create_org('other-owner@test.local', 'Other Academy') as other_org \gset

select tests.as_postgres();
insert into public.organizations_addresses (organization_id, service, address, status)
values (:'org', 'whatsapp', '910000000000', 'connected');
-- Pre-pilot hardening: the campaign sweep pauses a number with no stored token.
select crm.set_whatsapp_access_token(:'org', '910000000000', 'test-token');

select tests.as_service();
insert into crm.templates (
  organization_id, organization_address, meta_id, name, category, language, status, components
)
values (
  :'org', '910000000000', 'meta-tpl-link-tracker', 'link_tracker_offer', 'MARKETING', 'en', 'APPROVED',
  '[{"type":"BODY","text":"Hi {{1}}, check this out: {{2}}","example":{"body_text":[["Friend","https://example.com"]]}}]'::jsonb
)
returning id as template_id \gset

select tests.as_postgres();
insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
values (:'org', '910000000000', 'whatsapp', '919000000901', '{"name": "Reachable"}');

select id as reachable_contact from crm.contacts
where organization_id = :'org' and display_name = 'Reachable' \gset

select tests.as_user('marketing@test.local');
select crm.create_segment(:'org', 'Everyone', 'dynamic', '[]'::jsonb) as seg \gset

-- Save-time validation ---------------------------------------------------------------------

select throws_ok(
  format(
    $$ select crm.create_campaign(%L, 'Bad URL', '910000000000', 'link_tracker_offer', 'en', %L,
       '[{"component":"body","index":1,"type":"field","value":"display_name"},
         {"component":"body","index":2,"type":"tracked_link","value":"javascript:alert(1)"}]'::jsonb) $$,
    :'org', :'seg'
  ),
  '22023', null, 'a non-http(s) tracked_link destination is rejected at save time'
);

select throws_ok(
  format(
    $$ select crm.create_campaign(%L, 'Missing URL', '910000000000', 'link_tracker_offer', 'en', %L,
       '[{"component":"body","index":1,"type":"field","value":"display_name"},
         {"component":"body","index":2,"type":"tracked_link"}]'::jsonb) $$,
    :'org', :'seg'
  ),
  '22023', null, 'a tracked_link entry with no value at all is rejected, not silently accepted as null !~* evaluating to false'
);

select crm.create_campaign(
  :'org', 'Launch Test', '910000000000', 'link_tracker_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"field","value":"display_name"},
    {"component":"body","index":2,"type":"tracked_link","value":"https://example.com/promo"}]'::jsonb
) as campaign_id \gset

select crm.set_my_whatsapp_address(:'org', '919999999999');

select lives_ok(
  format($$ select crm.send_test_campaign_message(%L) $$, :'campaign_id'),
  'a test send with a tracked_link placeholder succeeds'
);

-- Launch + fan-out ---------------------------------------------------------------------------

select crm.submit_campaign_for_approval(:'campaign_id');
select tests.as_user('owner@test.local');
select crm.approve_campaign(:'campaign_id');
select tests.as_user('marketing@test.local');
select crm.schedule_campaign(:'campaign_id', (current_date + 365), '10:00');

select tests.as_postgres();
update crm.campaigns set scheduled_at = now() - interval '1 minute' where id = :'campaign_id';
select crm.sweep_campaign_fan_out();

select id as recipient_id from crm.campaign_recipients
where campaign_id = :'campaign_id' and contact_id = :'reachable_contact' \gset

select is(
  (select count(*)::int from crm.tracked_links where campaign_recipient_id = :'recipient_id'),
  1,
  'fan-out creates exactly one tracked_links row for the one tracked_link placeholder'
);

select is(
  (select destination_url from crm.tracked_links where campaign_recipient_id = :'recipient_id'),
  'https://example.com/promo',
  'the tracked link remembers its real destination'
);

select is(
  (select token ~ '^[0-9A-Za-z]{9}$' from crm.tracked_links where campaign_recipient_id = :'recipient_id'),
  true,
  'the token is a 9-char base62 string, not a 36-char UUID'
);

select ok(
  (
    select content->'data'->'components'->0->'parameters'->1->>'text'
    from public.messages m
    join crm.campaign_recipients cr on cr.message_id = m.id
    where cr.id = :'recipient_id'
  ) like '%' || (select token from crm.tracked_links where campaign_recipient_id = :'recipient_id') || '%',
  'the rendered message body contains the tracked link''s own short redirect URL, not the raw destination'
);

select tests.as_postgres();
select token as recipient_token from crm.tracked_links where campaign_recipient_id = :'recipient_id' \gset

-- crm.record_link_click (the edge function's own entry point) -------------------------------

select throws_ok(
  $$ select crm.record_link_click('does-not-exist', 'curl/8.0', 'deadbeef', false) $$,
  'P0002', null, 'an unknown token is rejected, not silently redirected anywhere'
);

select is(
  (select crm.record_link_click(:'recipient_token', 'Mozilla/5.0 Chrome', 'hash-human-1', false)),
  'https://example.com/promo',
  'a real click returns the tracked link''s own destination'
);

select crm.record_link_click(:'recipient_token', 'Mozilla/5.0 Chrome', 'hash-human-1', false);
select crm.record_link_click(:'recipient_token', 'facebookexternalhit/1.1', 'hash-bot-1', true);

select is(
  (select count(*)::int from crm.link_clicks lc
   join crm.tracked_links tl on tl.id = lc.tracked_link_id
   where tl.campaign_recipient_id = :'recipient_id'),
  3,
  'every click is recorded as its own row, not deduped (two human taps + one bot hit)'
);

-- crm.get_link_click_stats -------------------------------------------------------------------

select tests.as_user('rep@test.local');
select throws_ok(
  format($$ select crm.get_link_click_stats(%L) $$, :'campaign_id'),
  '42501', null, 'a sales_rep (no broadcasts.create) cannot read link click stats'
);

select tests.as_user('marketing@test.local');
select results_eq(
  format(
    $$ select total_clicks, unique_human_clicks from crm.get_link_click_stats(%L)
       where campaign_recipient_id = %L $$,
    :'campaign_id', :'recipient_id'
  ),
  $$ values (3::bigint, 1::bigint) $$,
  'total_clicks counts every hit including the bot; unique_human_clicks counts one distinct non-bot ip_hash'
);

select throws_ok(
  $$ select crm.get_link_click_stats('00000000-0000-0000-0000-000000000000') $$,
  'P0002', null, 'a bogus campaign id is rejected, not a silent empty result'
);

-- Cross-org isolation -------------------------------------------------------------------------

select tests.as_user('other-owner@test.local');
select is(
  (select count(*)::int from crm.tracked_links where campaign_recipient_id = :'recipient_id'),
  0,
  'a different org cannot read this org''s tracked_links rows (RLS)'
);

select is(
  (select count(*)::int from crm.link_clicks lc
   join crm.tracked_links tl on tl.id = lc.tracked_link_id
   where tl.campaign_recipient_id = :'recipient_id'),
  0,
  'a different org cannot read this org''s link_clicks rows (RLS)'
);

select throws_ok(
  format($$ select crm.get_link_click_stats(%L) $$, :'campaign_id'),
  '42501', null, 'a different org cannot read link click stats for a campaign that is not theirs'
);

-- link_tracker_config is platform-wide, not tenant data ----------------------------------------

select tests.as_user('owner@test.local');
select is(
  (select count(*)::int from crm.link_tracker_config),
  0,
  'no role but service_role can read link_tracker_config at all -- not even an org owner'
);

select tests.as_postgres();
select is(
  (select count(*)::int from crm.link_tracker_config),
  1,
  'the singleton config row exists for service_role / the function''s own internal read'
);

select * from finish();
rollback;
