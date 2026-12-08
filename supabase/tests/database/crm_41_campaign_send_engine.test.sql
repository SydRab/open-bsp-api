-- P4-06: the send engine. crm.sweep_campaign_fan_out (the cron entry
-- point) launches a due scheduled campaign by snapshotting its segment
-- into crm.campaign_recipients, then attempts queued recipients in
-- batches through the exact same public.messages insert path every other
-- send already uses -- so every compliance check (opt-in, quiet hours,
-- frequency cap, pacing) still applies per message, untouched by this
-- file. What this file actually tests: the fan-out/idempotency/progress
-- mechanics themselves, pause/resume/cancel, and the two auto-pause
-- conditions (marketing-limit circuit breaker, a missing template).
begin;
\ir _helpers.psql

select plan(31);

select tests.create_user('owner@test.local') as owner_user \gset
select tests.create_user('marketing@test.local') as marketing_user \gset
select tests.create_user('rep@test.local') as rep_user \gset
select tests.create_org('owner@test.local', 'Send Engine Academy') as org \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'marketing@test.local', 'marketing') as marketing_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'rep@test.local', 'sales_rep') as rep_agent \gset

select tests.as_postgres();
-- Pre-pilot hardening: Instagram ships switched off; this test needs a
-- connected Instagram address as a non-WhatsApp sender.
select tests.lift_kill_switch('instagram');
insert into public.organizations_addresses (organization_id, service, address, status)
values
  (:'org', 'whatsapp', '910000000000', 'connected'),
  (:'org', 'instagram', 'ig-dummy', 'connected');
-- Pre-pilot hardening: the campaign sweep pauses a number with no stored token.
select crm.set_whatsapp_access_token(:'org', '910000000000', 'test-token');

select tests.as_service();
insert into crm.templates (
  organization_id, organization_address, meta_id, name, category, language, status, components
)
values (
  :'org', '910000000000', 'meta-tpl-send-engine', 'send_engine_offer', 'MARKETING', 'en', 'APPROVED',
  '[{"type":"BODY","text":"Hi {{1}}, enjoy {{2}}!","example":{"body_text":[["Friend","20% off"]]}}]'::jsonb
)
returning id as template_id \gset

-- One contact with a real WhatsApp address (reachable), one with only an
-- Instagram address (unreachable through this campaign's own number --
-- the skip case), both members of the same dynamic "everyone" segment.
select tests.as_postgres();
insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
values
  (:'org', '910000000000', 'whatsapp', '919000000901', '{"name": "Reachable"}'),
  (:'org', 'ig-dummy', 'instagram', 'ig-user-902', '{"name": "Unreachable"}');

select id as reachable_contact from crm.contacts
where organization_id = :'org' and display_name = 'Reachable' \gset
select id as unreachable_contact from crm.contacts
where organization_id = :'org' and display_name = 'Unreachable' \gset

select tests.as_user('owner@test.local');
select crm.create_custom_field(:'org', 'contact', 'offer', 'text', '{"en": "Offer"}'::jsonb) as offer_field \gset
select crm.set_contact_fields(:'reachable_contact', '{"offer": "20% off"}'::jsonb);

select tests.as_user('marketing@test.local');
select crm.create_segment(:'org', 'Everyone', 'dynamic', '[]'::jsonb) as seg \gset

select crm.create_campaign(
  :'org', 'Launch Test', '910000000000', 'send_engine_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"field","value":"display_name"},
    {"component":"body","index":2,"type":"field","value":"offer"}]'::jsonb
) as campaign_id \gset

select crm.submit_campaign_for_approval(:'campaign_id');
select tests.as_user('owner@test.local');
select crm.approve_campaign(:'campaign_id');
select tests.as_user('marketing@test.local');
select crm.schedule_campaign(:'campaign_id', (current_date + 365), '10:00');

-- Backdate into the past -- the same "simulate due" technique the token
-- bucket's own tests already use (backdating updated_at rather than a
-- real sleep) -- so the very next sweep treats it as due to launch.
select tests.as_postgres();
update crm.campaigns set scheduled_at = now() - interval '1 minute' where id = :'campaign_id';

-- Permission gate (read + action functions alike) --------------------------------------

select tests.as_user('rep@test.local');
select throws_ok(
  format($$ select crm.get_campaign_progress(%L) $$, :'campaign_id'),
  '42501', null, 'a sales_rep (no broadcasts.create) cannot read campaign progress'
);
select throws_ok(
  format($$ select crm.pause_campaign(%L) $$, :'campaign_id'),
  '42501', null, 'a sales_rep cannot pause a campaign'
);

-- Launch + fan-out ------------------------------------------------------------------------

select tests.as_postgres();
select crm.sweep_campaign_fan_out();

select is(
  (select status from crm.campaigns where id = :'campaign_id'),
  'completed',
  'a small audience (one reachable, one unreachable contact) fully drains and completes in one sweep tick'
);

select is(
  (select count(*)::int from crm.campaign_recipients where campaign_id = :'campaign_id'),
  2,
  'the audience snapshot has exactly one row per segment contact'
);

select results_eq(
  format(
    $$ select status, skip_reason from crm.campaign_recipients
       where campaign_id = %L and contact_id = %L $$,
    :'campaign_id', :'unreachable_contact'
  ),
  $$ values ('skipped'::text, 'no_whatsapp_address'::text) $$,
  'the contact with no resolvable WhatsApp address is skipped, visibly, with a reason -- not silently dropped'
);

select is(
  (select status from crm.campaign_recipients where campaign_id = :'campaign_id' and contact_id = :'reachable_contact'),
  'attempted',
  'the reachable contact was attempted'
);

select isnt(
  (select message_id from crm.campaign_recipients where campaign_id = :'campaign_id' and contact_id = :'reachable_contact'),
  null::uuid,
  'the attempted row records the real message id it created'
);

select tests.as_user('marketing@test.local');
select results_eq(
  format(
    $$ select content->'data'->'components' from public.messages m
       join crm.campaign_recipients cr on cr.message_id = m.id
       where cr.campaign_id = %L and cr.contact_id = %L $$,
    :'campaign_id', :'reachable_contact'
  ),
  $$ values (
    '[{"type":"body","parameters":[{"type":"text","text":"Reachable"},{"type":"text","text":"20% off"}]}]'::jsonb
  ) $$,
  'a real recipient''s field-mapped placeholders render from their OWN display_name/custom_fields -- unlike the test-send path, there is no example-text fallback here'
);

select results_eq(
  format($$ select total, queued, skipped, pending, failed from crm.get_campaign_progress(%L) $$, :'campaign_id'),
  $$ values (2::bigint, 0::bigint, 1::bigint, 1::bigint, 0::bigint) $$,
  'get_campaign_progress: 2 total, 0 still queued, 1 skipped, 1 pending (dispatch is async, not yet resolved), 0 failed'
);

-- Idempotency: re-running the sweep must never double-insert or re-attempt ---------------

select tests.as_postgres();
select crm.sweep_campaign_fan_out();
select is(
  (select count(*)::int from crm.campaign_recipients where campaign_id = :'campaign_id'),
  2,
  're-running the sweep on an already-completed campaign creates no duplicate rows'
);

-- Tier headroom estimate (informational only) --------------------------------------------

select tests.as_postgres();
update public.organizations_addresses set extra = '{"messaging_limit_tier": "TIER_250"}'::jsonb
where organization_id = :'org' and service = 'whatsapp' and address = '910000000000';

select tests.as_user('marketing@test.local');
select results_eq(
  format($$ select messaging_limit_tier, tier_cap from crm.estimate_campaign_tier_headroom(%L) $$, :'campaign_id'),
  $$ values ('TIER_250'::text, 250::int) $$,
  'estimate_campaign_tier_headroom maps the connected number''s own tier to its numeric cap'
);

-- Pause / resume / cancel, exercised on a freshly set-up 'sending' campaign ---------------
-- (state set up directly rather than through a real multi-batch launch --
-- pause/resume/cancel's own logic does not depend on how a campaign got
-- into 'sending', only on what it finds there.)

select tests.as_user('marketing@test.local');
select crm.create_campaign(
  :'org', 'Pause Test', '910000000000', 'send_engine_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"fixed","value":"x"},
    {"component":"body","index":2,"type":"fixed","value":"y"}]'::jsonb
) as campaign2_id \gset

select tests.as_postgres();
update crm.campaigns set status = 'sending' where id = :'campaign2_id';

-- The reachable contact's conversation already exists from campaign 1's
-- own real fan-out above -- reuse it rather than colliding on the same
-- (organization_id, organization_address, service, address) identity.
select id as conv2_id from public.conversations
where organization_id = :'org' and organization_address = '910000000000'
  and service = 'whatsapp' and address = '919000000901' \gset

insert into public.messages (organization_id, conversation_id, service, organization_address, conversation_address, content)
values (
  :'org', :'conv2_id', 'whatsapp', '910000000000', '919000000901',
  '{"version":"1","type":"data","kind":"template","data":{"name":"send_engine_offer","language":{"code":"en","policy":"deterministic"},"components":[]}}'::jsonb
)
returning id as pending_message_id \gset

insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status, message_id)
values (:'campaign2_id', :'org', :'reachable_contact', 'attempted', :'pending_message_id');
insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status)
values (:'campaign2_id', :'org', :'unreachable_contact', 'queued');

select tests.as_user('marketing@test.local');
select throws_ok(
  format($$ select crm.resume_campaign(%L) $$, :'campaign2_id'),
  '22023', null, 'only a paused campaign can be resumed -- this one is still sending'
);

select lives_ok(
  format($$ select crm.pause_campaign(%L) $$, :'campaign2_id'),
  'marketing (broadcasts.create) can pause a sending campaign'
);
select is(
  (select status from crm.campaigns where id = :'campaign2_id'),
  'paused',
  'pause_campaign flips status to paused'
);
select ok(
  (select (status ->> 'pending') is not null from public.messages where id = :'pending_message_id'),
  'pausing leaves an already-inserted, still-pending message untouched -- it finishes through the normal pipeline, not withdrawn'
);

select throws_ok(
  format($$ select crm.pause_campaign(%L) $$, :'campaign2_id'),
  '22023', null, 'only a sending campaign can be paused -- this one is already paused'
);

select lives_ok(
  format($$ select crm.resume_campaign(%L) $$, :'campaign2_id'),
  'marketing can resume a paused campaign'
);
select is(
  (select status from crm.campaigns where id = :'campaign2_id'),
  'sending',
  'resume_campaign flips status back to sending'
);

select throws_ok(
  format($$ select crm.update_campaign(%L, 'renamed', %L, '[]'::jsonb) $$, :'campaign2_id', :'seg'),
  '22023', null, 'a sending campaign cannot be edited -- its audience is already locked in'
);
select throws_ok(
  format($$ select crm.delete_campaign(%L) $$, :'campaign2_id'),
  '22023', null, 'a sending campaign cannot be deleted outright -- cancel it first'
);

select lives_ok(
  format($$ select crm.cancel_campaign(%L) $$, :'campaign2_id'),
  'marketing can cancel a sending campaign'
);
select is(
  (select status from crm.campaigns where id = :'campaign2_id'),
  'canceled',
  'cancel_campaign is terminal'
);
select results_eq(
  format(
    $$ select (status ->> 'pending') is null, (status ->> 'failed') is not null,
       status -> 'errors' -> 0 ->> 'category'
       from public.messages where id = %L $$,
    :'pending_message_id'
  ),
  $$ values (true, true, 'campaign_canceled'::text) $$,
  'cancel withdraws the still-pending message: terminal failed, categorized campaign_canceled -- merged into status via the existing merge-update trigger, same shape the dispatcher itself uses for a permanent rejection'
);

select throws_ok(
  format($$ select crm.cancel_campaign(%L) $$, :'campaign2_id'),
  '22023', null, 'a canceled campaign cannot be canceled again'
);

-- Auto-pause: marketing-limit circuit breaker --------------------------------------------

select tests.as_user('marketing@test.local');
select crm.create_campaign(
  :'org', 'Marketing Limit Test', '910000000000', 'send_engine_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"fixed","value":"x"},
    {"component":"body","index":2,"type":"fixed","value":"y"}]'::jsonb
) as campaign3_id \gset

select tests.as_postgres();
update crm.campaigns set status = 'sending' where id = :'campaign3_id';

-- Five already-attempted recipients, all failed with a marketing-limit
-- category -- the exact shape the dispatcher itself stamps on a
-- permanent 131049/131063 rejection. Plain top-level SQL, not a do $$ ... $$
-- block -- psql's :'var' substitution does not reach inside a dollar-quoted
-- function/do body, only the outer SQL text.
insert into crm.contacts (organization_id, display_name)
select :'org', 'Limit Test ' || g from generate_series(1, 5) g;

-- conversation_address must match conv2_id's own address (validated by
-- before_insert_on_messages) -- reusing the same address for all 5 is
-- fine here, this test only needs 5 distinct message ROWS, not 5 distinct
-- recipients' real addresses.
insert into public.messages (
  organization_id, conversation_id, service, organization_address, conversation_address, content, status
)
select :'org', :'conv2_id', 'whatsapp', '910000000000', '919000000901',
  jsonb_build_object(
    'version', '1', 'type', 'data', 'kind', 'template', 'data', jsonb_build_object(
      'name', 'send_engine_offer', 'language', jsonb_build_object('code', 'en', 'policy', 'deterministic'),
      'components', '[]'::jsonb, 'tag', g::text
    )
  ),
  jsonb_build_object('failed', now(), 'errors', jsonb_build_array(jsonb_build_object('category', 'marketing-limit')))
from generate_series(1, 5) g;

-- Pairs each of the 5 contacts with its own message via the matching
-- numeric tag embedded in display_name/content.data.tag above.
insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status, message_id)
select :'campaign3_id', :'org', c.id, 'attempted', m.id
from crm.contacts c
join public.messages m
  on m.organization_id = :'org'
  and m.content->'data'->>'tag' = substring(c.display_name from '\d+$')
where c.organization_id = :'org' and c.display_name like 'Limit Test %';

select crm.sweep_campaign_fan_out();
select results_eq(
  format($$ select status from crm.campaigns where id = %L $$, :'campaign3_id'),
  $$ values ('paused'::text) $$,
  '5 consecutive marketing-limit failures auto-pauses the campaign -- stop digging before one more doomed batch'
);
select ok(
  exists(
    select 1 from crm.audit_log
    where organization_id = :'org' and action = 'campaign.auto_paused'
      and target_id = :'campaign3_id' and details->>'reason' = 'marketing_limit'
  ),
  'the auto-pause is audited with its reason'
);

-- Auto-pause: template deleted/un-synced after scheduling ---------------------------------

select tests.as_user('marketing@test.local');
select crm.create_campaign(
  :'org', 'Missing Template Test', '910000000000', 'send_engine_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"fixed","value":"x"},
    {"component":"body","index":2,"type":"fixed","value":"y"}]'::jsonb
) as campaign4_id \gset

select tests.as_postgres();
update crm.campaigns set status = 'sending' where id = :'campaign4_id';
insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status)
values (:'campaign4_id', :'org', :'unreachable_contact', 'queued');
delete from crm.templates
where organization_id = :'org' and organization_address = '910000000000' and name = 'send_engine_offer';

select crm.sweep_campaign_fan_out();
select results_eq(
  format($$ select status from crm.campaigns where id = %L $$, :'campaign4_id'),
  $$ values ('paused'::text) $$,
  'a template that disappeared after scheduling pauses the campaign instead of crashing the whole sweep'
);

-- Dead-letter drill-down -------------------------------------------------------------------

select tests.as_user('marketing@test.local');
select results_eq(
  format(
    $$ select display_name, status, skip_reason from crm.list_campaign_dead_letters(%L) $$,
    :'campaign_id'
  ),
  $$ values ('Unreachable'::text, 'skipped'::text, 'no_whatsapp_address'::text) $$,
  'list_campaign_dead_letters surfaces the skipped recipient by name with its reason -- the dead-letter view this project''s own definition of done requires'
);

-- Cross-org isolation ---------------------------------------------------------------------

select tests.as_postgres();
select tests.create_user('other.owner@test.local') as other_owner \gset
select tests.as_user('owner@test.local');
select tests.create_org('other.owner@test.local', 'Other Send Engine Org') as other_org \gset

select tests.as_user('other.owner@test.local');
select throws_ok(
  format($$ select crm.get_campaign_progress(%L) $$, :'campaign_id'),
  '42501', null, 'another org''s owner cannot read progress on a campaign that is not theirs'
);
select throws_ok(
  format($$ select crm.pause_campaign(%L) $$, :'campaign2_id'),
  '42501', null, 'another org''s owner cannot pause a campaign that is not theirs'
);
select is(
  (select count(*)::int from crm.campaign_recipients where organization_id = :'other_org'),
  0,
  'a different org has no campaign recipients -- confirms the org filter, not a leak'
);

select * from finish();
