-- P4-07: template category rules' alerting half. The pre-submission
-- heuristic block itself lives in _shared/template_category_rules.ts
-- (Deno unit tests, template_category_rules_test.ts) -- nothing to test
-- here in SQL. This file covers crm.alert_template_category_flagged, the
-- one alert path shared by both async triggers (Meta reclassifying an
-- already-approved template; the sync-time heuristic catching a
-- pre-existing one): every owner/admin gets notified, sales reps don't,
-- same multi-recipient shape crm.sweep_speed_to_lead_escalation's own
-- manager-notification loop already established.
begin;
\ir _helpers.psql

select plan(9);

select tests.create_user('owner@test.local') as owner_user \gset
select tests.create_user('admin@test.local') as admin_user \gset
select tests.create_user('rep@test.local') as rep_user \gset
select tests.create_org('owner@test.local', 'Category Rules Academy') as org \gset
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
       values (%L, %L, 'template_category_flagged', 'x', 'y') $$,
    :'org', :'owner_agent_id'
  ),
  'template_category_flagged is a valid notification kind'
);
delete from crm.notifications where organization_id = :'org';

-- No approved internal_lead_alert template yet -- notifications still land, WhatsApp doesn't ----

select tests.as_postgres();
select crm.alert_template_category_flagged(
  :'org', 'promo_offer', 'en', 'meta_reclassified',
  jsonb_build_object('declared_category', 'UTILITY', 'assigned_category', 'MARKETING')
);

select is(
  (select count(*)::int from crm.notifications where organization_id = :'org' and kind = 'template_category_flagged'),
  2,
  'owner and admin both get an in-app notification -- sales_rep does not'
);
select is(
  (select count(*)::int from crm.notifications
   where organization_id = :'org' and kind = 'template_category_flagged' and agent_id = :'rep_agent'),
  0,
  'confirmed: no sales_rep notification'
);
select isnt_empty(
  format(
    $$ select 1 from crm.notifications where organization_id = %L and agent_id = %L
       and kind = 'template_category_flagged' and body like '%%promo_offer%%UTILITY%%MARKETING%%' $$,
    :'org', :'owner_agent_id'
  ),
  'the notification body names the template and both categories for a meta_reclassified reason'
);

select isnt_empty(
  format(
    $$ select 1 from crm.audit_log where organization_id = %L and action = 'template.category_flagged'
       and target_id = 'promo_offer' and details->>'reason' = 'meta_reclassified'
       and details->>'owners_notified' = '2' and details->>'owners_notified_via_whatsapp' = '0' $$,
    :'org'
  ),
  'audited with the reason, target, and counts -- 0 via whatsapp since no approved template exists yet'
);

delete from crm.notifications where organization_id = :'org';

-- heuristic_match reason gets its own body shape -------------------------------------------------

select crm.alert_template_category_flagged(
  :'org', 'order_update', 'en', 'heuristic_match',
  jsonb_build_object('declared_category', 'UTILITY', 'matched_phrase', 'discount code')
);
select isnt_empty(
  format(
    $$ select 1 from crm.notifications where organization_id = %L and kind = 'template_category_flagged'
       and body like '%%order_update%%UTILITY%%discount code%%' $$,
    :'org'
  ),
  'a heuristic_match reason names the template, its declared category, and the matched phrase'
);
delete from crm.notifications where organization_id = :'org';

-- Approve the internal_lead_alert template and re-test the WhatsApp path -------------------------

select tests.as_postgres();
insert into public.organizations_addresses (organization_id, service, address, status)
values (:'org', 'whatsapp', '910000000001', 'connected');
insert into crm.templates (organization_id, organization_address, meta_id, name, category, language, status, components)
values (:'org', '910000000001', 'meta-cat-1', 'internal_lead_alert', 'UTILITY', 'en', 'APPROVED', '[]'::jsonb);

select tests.as_user('owner@test.local');
select crm.set_my_whatsapp_address(:'org', '919000000801');

select tests.as_postgres();
select crm.alert_template_category_flagged(
  :'org', 'promo_offer', 'en', 'meta_reclassified',
  jsonb_build_object('declared_category', 'UTILITY', 'assigned_category', 'MARKETING')
);
select isnt_empty(
  format(
    $$ select 1 from crm.audit_log where organization_id = %L and action = 'template.category_flagged'
       and details->>'owners_notified_via_whatsapp' = '1' $$,
    :'org'
  ),
  'once the owner has a whatsapp_address and an approved alert template, exactly one owner is reached via whatsapp (the admin still has no address set)'
);

-- Cross-org isolation ---------------------------------------------------------------------

select tests.as_postgres();
select tests.create_user('other.owner@test.local') as other_owner \gset
select tests.as_user('owner@test.local');
select tests.create_org('other.owner@test.local', 'Other Category Rules Org') as other_org \gset

select tests.as_postgres();
select crm.alert_template_category_flagged(
  :'other_org', 'unrelated_template', 'en', 'heuristic_match',
  jsonb_build_object('declared_category', 'UTILITY', 'matched_phrase', 'buy now')
);
select is(
  (select count(*)::int from crm.notifications where organization_id = :'org' and body like '%unrelated_template%'),
  0,
  'an alert for a different org never lands in this org''s own notifications'
);
select is(
  (select count(*)::int from crm.audit_log where organization_id = :'org' and target_id = 'unrelated_template'),
  0,
  '...nor this org''s audit log'
);

select * from finish();
