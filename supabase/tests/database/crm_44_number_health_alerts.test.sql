-- P2-10 follow-up: crm.alert_number_health_degraded, the owner/admin
-- WhatsApp alert that the quality-rating poller and the messaging-limit
-- webhook branch both call once a real degradation is detected (the pure
-- detection logic itself -- isQualityDegraded/isLimitDowngraded -- is a
-- Deno unit test, number_health_test.ts). Same multi-recipient shape as
-- crm.alert_template_category_flagged (crm_42), mirrored rather than
-- reused since the message content is number-specific, not template-specific.
begin;
\ir _helpers.psql

select plan(8);

select tests.create_user('owner@test.local') as owner_user \gset
select tests.create_user('admin@test.local') as admin_user \gset
select tests.create_user('rep@test.local') as rep_user \gset
select tests.create_org('owner@test.local', 'Number Health Academy') as org \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'admin@test.local', 'admin') as admin_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'rep@test.local', 'sales_rep') as rep_agent \gset

select id as owner_agent_id from public.agents
where organization_id = :'org' and role = 'owner' \gset

-- notifications_kind_check --------------------------------------------------------------------

select lives_ok(
  format(
    $$ insert into crm.notifications (organization_id, agent_id, kind, title, body)
       values (%L, %L, 'number_health_degraded', 'x', 'y') $$,
    :'org', :'owner_agent_id'
  ),
  'number_health_degraded is a valid notification kind'
);
delete from crm.notifications where organization_id = :'org';

-- No approved internal_lead_alert template yet -- notifications still land, WhatsApp doesn't ----

select tests.as_postgres();
select crm.alert_number_health_degraded(
  :'org', '910000000099', 'quality_rating', 'RED', 'GREEN'
);

select is(
  (select count(*)::int from crm.notifications where organization_id = :'org' and kind = 'number_health_degraded'),
  2,
  'owner and admin both get an in-app notification -- sales_rep does not'
);
select is(
  (select count(*)::int from crm.notifications
   where organization_id = :'org' and kind = 'number_health_degraded' and agent_id = :'rep_agent'),
  0,
  'confirmed: no sales_rep notification'
);
select isnt_empty(
  format(
    $$ select 1 from crm.notifications where organization_id = %L and agent_id = %L
       and kind = 'number_health_degraded' and body like '%%910000000099%%GREEN%%RED%%' $$,
    :'org', :'owner_agent_id'
  ),
  'the notification body names the number and both quality values'
);

select isnt_empty(
  format(
    $$ select 1 from crm.audit_log where organization_id = %L and action = 'number.health_degraded'
       and target_id = '910000000099' and details->>'issue' = 'quality_rating'
       and details->>'owners_notified' = '2' and details->>'owners_notified_via_whatsapp' = '0' $$,
    :'org'
  ),
  'audited with the issue, target, and counts -- 0 via whatsapp since no approved template exists yet'
);

delete from crm.notifications where organization_id = :'org';

-- messaging_limit issue gets its own body shape ---------------------------------------------------

select crm.alert_number_health_degraded(
  :'org', '910000000099', 'messaging_limit', 'TIER_250', 'TIER_2K'
);
select isnt_empty(
  format(
    $$ select 1 from crm.notifications where organization_id = %L and kind = 'number_health_degraded'
       and body like '%%messaging limit%%TIER_2K%%TIER_250%%' $$,
    :'org'
  ),
  'a messaging_limit issue names the number and the tier downgrade'
);
delete from crm.notifications where organization_id = :'org';

-- Approve the internal_lead_alert template and re-test the WhatsApp path -------------------------

select tests.as_postgres();
insert into public.organizations_addresses (organization_id, service, address, status)
values (:'org', 'whatsapp', '910000000001', 'connected');
insert into crm.templates (organization_id, organization_address, meta_id, name, category, language, status, components)
values (:'org', '910000000001', 'meta-health-1', 'internal_lead_alert', 'UTILITY', 'en', 'APPROVED', '[]'::jsonb);

select tests.as_user('owner@test.local');
select crm.set_my_whatsapp_address(:'org', '919000000802');

select tests.as_postgres();
select crm.alert_number_health_degraded(
  :'org', '910000000099', 'quality_rating', 'RED', 'GREEN'
);
select isnt_empty(
  format(
    $$ select 1 from crm.audit_log where organization_id = %L and action = 'number.health_degraded'
       and details->>'owners_notified_via_whatsapp' = '1' $$,
    :'org'
  ),
  'once the owner has a whatsapp_address and an approved alert template, exactly one owner is reached via whatsapp (the admin still has no address set)'
);

-- Cross-org isolation ---------------------------------------------------------------------

select tests.as_postgres();
select tests.create_user('other.owner@test.local') as other_owner \gset
select tests.as_user('owner@test.local');
select tests.create_org('other.owner@test.local', 'Other Number Health Org') as other_org \gset

select tests.as_postgres();
select crm.alert_number_health_degraded(
  :'other_org', '910000009999', 'quality_rating', 'RED', 'GREEN'
);
select is(
  (select count(*)::int from crm.notifications where organization_id = :'org' and body like '%910000009999%'),
  0,
  'an alert for a different org never lands in this org''s own notifications'
);

select * from finish();
