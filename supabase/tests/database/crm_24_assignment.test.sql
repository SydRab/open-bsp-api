-- P3-05: assignment engine. Rule matching routes a qualified lead to a
-- crm.teams team; crm._pick_assignee distributes within that team by
-- weighted round robin, respecting a capacity cap and (team-scoped)
-- working hours; manual override and a timeout-driven cron reassign both
-- share the same engine internals.
begin;
\ir _helpers.psql

select plan(79);

select tests.create_user('owner@test.local') as owner_user \gset
select tests.create_user('viewer@test.local') as viewer_user \gset
select tests.create_user('rep.a@test.local') as rep_a_user \gset
select tests.create_user('rep.b@test.local') as rep_b_user \gset
select tests.create_org('owner@test.local', 'Vega Academy') as org \gset
select tests.add_member(:'org', 'viewer@test.local', 'viewer') as viewer_agent \gset
select tests.add_member(:'org', 'rep.a@test.local', 'sales_rep') as rep_a \gset
select tests.add_member(:'org', 'rep.b@test.local', 'sales_rep') as rep_b \gset

select tests.as_user('owner@test.local');
select crm.create_team(:'org', 'Hindi Sales') as hindi_team \gset
select crm.create_team(:'org', 'English Sales') as english_team \gset
select crm.set_team_member(:'hindi_team', :'rep_a', true);
select crm.set_team_member(:'english_team', :'rep_a', true);
select crm.set_team_member(:'english_team', :'rep_b', true);

-- Rule CRUD permission gate (organization.manage) ------------------------------------------

select lives_ok(
  format($$ select crm.set_assignment_rule(%L, %L, 'hi', null, null, 1) $$, :'org', :'hindi_team'),
  'the owner adds a Hindi-language rule'
);
select lives_ok(
  format($$ select crm.set_assignment_rule(%L, %L, null, null, null, 2) $$, :'org', :'english_team'),
  'the owner adds a catch-all default rule'
);

select tests.as_user('viewer@test.local');
select throws_ok(
  format($$ select crm.set_assignment_rule(%L, %L, 'en', null, null, 3) $$, :'org', :'english_team'),
  '42501',
  null,
  'a viewer cannot add an assignment rule'
);

-- Rule matching: language wins over the catch-all when it applies -------------------------

select tests.as_postgres();
insert into public.organizations_addresses (organization_id, service, address, status)
values (:'org', 'whatsapp', 'phone-1', 'connected');
insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
values
  (:'org', 'phone-1', 'whatsapp', '919000000060', '{"name": "Hindi Lead"}'),
  (:'org', 'phone-1', 'whatsapp', '919000000061', '{"name": "English Lead"}'),
  (:'org', 'phone-1', 'whatsapp', '919000000062', '{"name": "Capacity Lead"}'),
  (:'org', 'phone-1', 'whatsapp', '919000000063', '{"name": "Second Capacity Lead"}'),
  (:'org', 'phone-1', 'whatsapp', '919000000064', '{"name": "Hours Lead"}'),
  (:'org', 'phone-1', 'whatsapp', '919000000065', '{"name": "Timeout Lead"}');

select contact_id as hi_contact from crm.contact_addresses where organization_id = :'org' and address = '919000000060' \gset
select contact_id as en_contact from crm.contact_addresses where organization_id = :'org' and address = '919000000061' \gset
select contact_id as cap1_contact from crm.contact_addresses where organization_id = :'org' and address = '919000000062' \gset
select contact_id as cap2_contact from crm.contact_addresses where organization_id = :'org' and address = '919000000063' \gset
select contact_id as hours_contact from crm.contact_addresses where organization_id = :'org' and address = '919000000064' \gset
select contact_id as timeout_contact from crm.contact_addresses where organization_id = :'org' and address = '919000000065' \gset

update crm.contacts set locale = 'hi' where id = :'hi_contact';

select crm._ensure_lead(:'org', :'hi_contact', 'organic') as hi_lead \gset
select is(
  crm._match_assignment_rule(:'org', :'hi_lead'),
  :'hindi_team'::uuid,
  'a Hindi-locale lead matches the language-specific rule, not the catch-all'
);

select crm._ensure_lead(:'org', :'en_contact', 'organic') as en_lead \gset
select is(
  crm._match_assignment_rule(:'org', :'en_lead'),
  :'english_team'::uuid,
  'an English-locale lead falls through to the catch-all rule'
);

-- Weighted round robin: within English Sales (rep_a weight 1, rep_b weight 2) --------------

select tests.as_user('owner@test.local');
select lives_ok(
  format($$ select crm.set_team_member_weight(%L, %L, 2) $$, :'english_team', :'rep_b'),
  'the owner sets rep_b''s weight to 2'
);
select tests.as_user('viewer@test.local');
select throws_ok(
  format($$ select crm.set_team_member_weight(%L, %L, 3) $$, :'english_team', :'rep_a'),
  '42501',
  null,
  'a viewer cannot change a team member''s weight'
);

select tests.as_postgres();
update crm.leads set status = 'qualified' where id = :'en_lead';

-- rep_a (weight 1, 0 open leads -> ratio 0) vs rep_b (weight 2, 0 open leads -> ratio 0):
-- a tie goes to whichever `order by` picks first (stable but unspecified) -- the real
-- weighting test is below, once rep_a already holds a lead.
select isnt(
  crm._pick_assignee(:'org', :'english_team'),
  null,
  'someone in English Sales is pickable with no load on anyone yet'
);

-- Give rep_a one open lead so the ratios differ: rep_a = 1/1 = 1, rep_b = 0/2 = 0 -> rep_b wins.
update crm.leads set assigned_to = :'rep_a', status = 'qualified' where id = :'hi_lead';
select is(
  crm._pick_assignee(:'org', :'english_team'),
  :'rep_b'::uuid,
  'rep_b (weight 2, unloaded) beats rep_a (weight 1, already holding a lead)'
);
update crm.leads set assigned_to = null, status = 'open' where id = :'hi_lead';

-- Capacity cap: both English Sales members at a cap of 1 -> nobody pickable -----------------

select tests.as_user('owner@test.local');
select lives_ok(
  format($$ select crm.set_setting(%L, 'assignment.capacity_cap', '1'::jsonb) $$, :'org'),
  'the owner lowers the capacity cap to 1'
);

select tests.as_postgres();
select crm._ensure_lead(:'org', :'cap1_contact', 'organic') as cap1_lead \gset
select crm._ensure_lead(:'org', :'cap2_contact', 'organic') as cap2_lead \gset
update crm.leads set assigned_to = :'rep_a', status = 'qualified' where id = :'cap1_lead';
update crm.leads set assigned_to = :'rep_b', status = 'qualified' where id = :'cap2_lead';

select is(
  crm._pick_assignee(:'org', :'english_team'),
  null,
  'both English Sales members are at the capacity cap -- nobody is pickable'
);

select tests.as_user('owner@test.local');
select lives_ok(
  format($$ select crm.set_setting(%L, 'assignment.capacity_cap', '20'::jsonb) $$, :'org'),
  'the owner raises the cap back up for the rest of the tests'
);

-- Working hours (team-scoped) ----------------------------------------------------------------

select lower(to_char(now() at time zone 'Asia/Kolkata', 'dy')) as today \gset
select to_char(now() at time zone 'Asia/Kolkata' - interval '1 hour', 'HH24:MI') as in_start \gset
select to_char(now() at time zone 'Asia/Kolkata' + interval '1 hour', 'HH24:MI') as in_end \gset
select to_char(now() at time zone 'Asia/Kolkata' + interval '2 hour', 'HH24:MI') as out_start \gset
select to_char(now() at time zone 'Asia/Kolkata' + interval '3 hour', 'HH24:MI') as out_end \gset

select lives_ok(
  format(
    $$ select crm.set_setting(%L, 'assignment.working_hours',
         '{"days": ["%s"], "start": "%s", "end": "%s"}'::jsonb, 'team', %L) $$,
    :'org', :'today', :'out_start', :'out_end', :'hindi_team'
  ),
  'the owner sets Hindi Sales'' working hours to a window that excludes right now'
);

select tests.as_postgres();
select is(
  crm._pick_assignee(:'org', :'hindi_team'),
  null,
  'outside configured working hours, nobody in the team is pickable'
);

select tests.as_user('owner@test.local');
select lives_ok(
  format(
    $$ select crm.set_setting(%L, 'assignment.working_hours',
         '{"days": ["%s"], "start": "%s", "end": "%s"}'::jsonb, 'team', %L) $$,
    :'org', :'today', :'in_start', :'in_end', :'hindi_team'
  ),
  '...and back to a window that includes right now'
);

select tests.as_postgres();
select isnt(
  crm._pick_assignee(:'org', :'hindi_team'),
  null,
  'inside configured working hours, rep_a is pickable again'
);

-- Manual assign/unassign (deals.edit) + audit trail ------------------------------------------

select tests.as_user('viewer@test.local');
select throws_ok(
  format($$ select crm.assign_lead(%L, %L) $$, :'hi_lead', :'rep_a'),
  '42501',
  null,
  'a viewer cannot manually assign a lead'
);

select tests.as_user('owner@test.local');
select lives_ok(
  format($$ select crm.assign_lead(%L, %L) $$, :'hi_lead', :'rep_a'),
  'the owner manually assigns a lead'
);
select is(
  (select assigned_to from crm.leads where id = :'hi_lead'),
  :'rep_a'::uuid,
  '...and it sticks'
);
select lives_ok(
  format($$ select crm.assign_lead(%L, %L) $$, :'hi_lead', :'rep_b'),
  'the owner reassigns it to someone else'
);
select results_eq(
  format($$ select action from crm.audit_log where organization_id = %L
            and target_id = %L and action in ('lead.assigned', 'lead.reassigned') order by id $$,
         :'org', :'hi_lead'),
  $$ values ('lead.assigned'::text), ('lead.reassigned') $$,
  'the audit trail records the first assign and the reassign'
);
select lives_ok(
  format($$ select crm.unassign_lead(%L) $$, :'hi_lead'),
  'the owner unassigns it'
);
select is(
  (select assigned_to from crm.leads where id = :'hi_lead'),
  null,
  '...and it is cleared'
);

-- Auto-assign on qualification (opt-in, confirmed off by default) --------------------------

select tests.as_postgres();
select is(
  (select assigned_to from crm.leads where id = :'en_lead'),
  null,
  'auto_assign is off by default -- becoming qualified earlier did not assign en_lead'
);

select tests.as_user('owner@test.local');
select lives_ok(
  format($$ select crm.set_setting(%L, 'assignment.auto_assign', 'true'::jsonb) $$, :'org'),
  'the owner turns auto-assign on'
);

select tests.as_postgres();
update crm.leads set status = 'open' where id = :'en_lead';
update crm.leads set status = 'qualified' where id = :'en_lead';
select isnt(
  (select assigned_to from crm.leads where id = :'en_lead'),
  null,
  'the status transition to qualified auto-assigns en_lead once the setting is on'
);

-- Cron sweep: reassign on timeout, but only without activity --------------------------------

select crm._ensure_lead(:'org', :'timeout_contact', 'organic') as timeout_lead \gset
update crm.leads set status = 'qualified', assigned_to = :'rep_a',
  assigned_at = now() - interval '48 hours'
where id = :'timeout_lead';

select crm.sweep_lead_reassignment();
select isnt(
  (select action from crm.audit_log
   where organization_id = :'org' and target_id = :'timeout_lead' and action = 'lead.reassigned'
   order by created_at desc limit 1),
  null,
  'a stalled lead past the timeout with no activity gets reassigned by the cron sweep'
);

update crm.leads set assigned_to = :'rep_a', assigned_at = now() - interval '48 hours'
where id = :'timeout_lead';
select crm.write_audit(:'org', 'lead.stage_changed', 'lead', :'timeout_lead', '{}'::jsonb);
select crm.sweep_lead_reassignment();
select is(
  (select assigned_to from crm.leads where id = :'timeout_lead'),
  :'rep_a'::uuid,
  'a recent lead.* activity entry (the rep took action) blocks the reassign'
);

-- Cross-org isolation on assignment rules ----------------------------------------------------

select tests.create_user('other.owner@test.local') as other_user \gset
select tests.create_org('other.owner@test.local', 'Other Academy') as other \gset

select is_empty(
  format($$ select 1 from crm.assignment_rules where organization_id = %L $$, :'other'),
  'a second org has no assignment rules of its own'
);

-- P3-05b: Teams & Routing -- a fresh org, zero teams, starting from the
-- exact 1-manager + 2-reps setup scenario -------------------------------------------------

select tests.create_user('nova.owner@test.local') as nova_owner_user \gset
select tests.create_user('nova.manager@test.local') as nova_manager_user \gset
select tests.create_user('nova.rep1@test.local') as nova_rep1_user \gset
select tests.create_user('nova.rep2@test.local') as nova_rep2_user \gset
select tests.create_org('nova.owner@test.local', 'Nova Academy') as nova \gset
select tests.add_member(:'nova', 'nova.manager@test.local', 'sales_manager') as nova_manager \gset
select tests.add_member(:'nova', 'nova.rep1@test.local', 'sales_rep') as nova_rep1 \gset
select tests.add_member(:'nova', 'nova.rep2@test.local', 'sales_rep') as nova_rep2 \gset

-- Default team bootstrap -- now trigger-driven ----------------------------------------------
--
-- Found 2026-12-07 via manual click-through: the original auto_join_default_team trigger only
-- *joined* an already-existing sole team, so an org whose reps were added before any lead ever
-- qualified (crm._ensure_assignment is the other bootstrap caller, and it only runs then) never
-- got a "Sales" team created at all. The trigger now calls crm._ensure_default_team itself the
-- moment a sales_rep/sales_manager role is assigned -- so by the time the manager and both reps
-- were added above (tests.add_member, which goes through crm.set_member_role's own update path),
-- the team already exists; nothing here needs to call the bootstrap manually anymore.

select tests.as_postgres();
select is(
  (select count(*) from crm.teams where organization_id = :'nova'),
  1::bigint,
  'adding the sales_manager/sales_rep members above already created the default team via the ' ||
  'role-change trigger -- no lead needed to qualify first'
);
select id as nova_team from crm.teams where organization_id = :'nova' \gset
select is(
  (select name from crm.teams where id = :'nova_team'),
  'Sales',
  'the trigger-driven bootstrap creates a team named Sales'
);
select is(
  (select count(*) from crm.team_members where team_id = :'nova_team'),
  3::bigint,
  'the manager and both reps are already members, with no manual bootstrap call needed'
);
select is(
  crm._ensure_default_team(:'nova'),
  :'nova_team'::uuid,
  'calling the bootstrap function directly is still a no-op -- same team id'
);
select is(
  (select count(*) from crm.teams where organization_id = :'nova'),
  1::bigint,
  '...still exactly one team, no duplicate'
);

-- Trigger-driven bootstrap on a genuinely empty org, isolated from Nova Academy's setup above --

select tests.create_user('echo.owner@test.local') as echo_owner_user \gset
select tests.create_org('echo.owner@test.local', 'Echo Academy') as echo \gset
select tests.create_user('echo.rep1@test.local') as echo_rep1_user \gset

select tests.as_postgres();
select is(
  (select count(*) from crm.teams where organization_id = :'echo'),
  0::bigint,
  'Echo Academy starts with zero teams -- no sales role assigned yet'
);

select tests.add_member(:'echo', 'echo.rep1@test.local', 'sales_rep') as echo_rep1 \gset
select is(
  (select count(*) from crm.teams where organization_id = :'echo'),
  1::bigint,
  'assigning the very first sales_rep role creates the default team immediately'
);
select id as echo_team from crm.teams where organization_id = :'echo' \gset
select is(
  (select name from crm.teams where id = :'echo_team'),
  'Sales',
  'the auto-created team is named Sales'
);
select isnt(
  (select 1 from crm.team_members where team_id = :'echo_team' and agent_id = :'echo_rep1'),
  null,
  'the rep whose role assignment triggered the bootstrap is already a member of it'
);

-- crm.ensure_default_team: the second entry point (opening Teams & routing with no team yet) ---

select tests.create_user('foxtrot.owner@test.local') as foxtrot_owner_user \gset
select tests.create_org('foxtrot.owner@test.local', 'Foxtrot Academy') as foxtrot \gset
select tests.create_user('foxtrot.viewer@test.local') as foxtrot_viewer_user \gset
select tests.add_member(:'foxtrot', 'foxtrot.viewer@test.local', 'viewer') as foxtrot_viewer \gset

select tests.as_postgres();
select is(
  (select count(*) from crm.teams where organization_id = :'foxtrot'),
  0::bigint,
  'Foxtrot Academy has no sales_rep/sales_manager yet, so still zero teams'
);

select tests.as_user('foxtrot.viewer@test.local');
select throws_ok(
  format($$ select crm.ensure_default_team(%L) $$, :'foxtrot'),
  '42501', null,
  'a viewer cannot call ensure_default_team directly -- requires teams.manage'
);

select tests.as_user('foxtrot.owner@test.local');
select crm.ensure_default_team(:'foxtrot') as foxtrot_team \gset
select is(
  (select name from crm.teams where id = :'foxtrot_team'),
  'Sales',
  'an owner opening Teams & routing on a team-less org creates the default team on demand'
);
select is(
  crm.ensure_default_team(:'foxtrot'),
  :'foxtrot_team'::uuid,
  'calling it again is a no-op -- same team id, matching the page''s own repeated-mount guard'
);

select tests.as_postgres();

-- Auto-join on a later sales_rep role grant, while there's still exactly one team ----------

select tests.create_user('nova.rep3@test.local') as nova_rep3_user \gset
select tests.add_member(:'nova', 'nova.rep3@test.local', 'viewer') as nova_rep3 \gset
select is_empty(
  format($$ select 1 from crm.team_members where team_id = %L and agent_id = %L $$, :'nova_team', :'nova_rep3'),
  'a new viewer is not auto-joined to the default team'
);

select tests.as_user('nova.owner@test.local');
select crm.set_member_role(:'nova_rep3', 'sales_rep');

select tests.as_postgres();
select isnt(
  (select 1 from crm.team_members where team_id = :'nova_team' and agent_id = :'nova_rep3'),
  null,
  'granting sales_rep with exactly one team in the org auto-joins them to it'
);

select tests.create_user('nova.rep4@test.local') as nova_rep4_user \gset
select tests.add_member(:'nova', 'nova.rep4@test.local', 'viewer') as nova_rep4 \gset
select tests.as_user('nova.owner@test.local');
select crm.set_member_role(:'nova_rep4', 'sales_manager');

select tests.as_postgres();
select is_empty(
  format($$ select 1 from crm.team_members where team_id = %L and agent_id = %L $$, :'nova_team', :'nova_rep4'),
  'granting sales_manager (not sales_rep) does not auto-join -- that stays a deliberate action'
);

-- Single-team fallback: zero assignment rules, one team, no ambiguity ---------------------

insert into public.organizations_addresses (organization_id, service, address, status)
values (:'nova', 'whatsapp', 'nova-phone', 'connected');
insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
values (:'nova', 'nova-phone', 'whatsapp', '919000000070', '{"name": "Nova Lead"}');
select contact_id as nova_contact from crm.contact_addresses where organization_id = :'nova' and address = '919000000070' \gset
select crm._ensure_lead(:'nova', :'nova_contact', 'organic') as nova_lead \gset
update crm.leads set status = 'qualified' where id = :'nova_lead';
select crm._ensure_assignment(:'nova', :'nova_lead');
select isnt(
  (select assigned_to from crm.leads where id = :'nova_lead'),
  null,
  'with zero assignment rules and exactly one team, the single-team fallback still assigns the lead'
);

-- Outside-hours bug fix: never-assigned leads are retried, not stuck forever --------------

select lower(to_char(now() at time zone 'Asia/Kolkata', 'dy')) as nova_today \gset
select to_char(now() at time zone 'Asia/Kolkata' + interval '2 hour', 'HH24:MI') as nova_out_start \gset
select to_char(now() at time zone 'Asia/Kolkata' + interval '3 hour', 'HH24:MI') as nova_out_end \gset
select to_char(now() at time zone 'Asia/Kolkata' - interval '1 hour', 'HH24:MI') as nova_in_start \gset
select to_char(now() at time zone 'Asia/Kolkata' + interval '1 hour', 'HH24:MI') as nova_in_end \gset

select tests.as_user('nova.owner@test.local');
select crm.set_setting(
  :'nova', 'assignment.working_hours',
  format('{"days": ["%s"], "start": "%s", "end": "%s"}', :'nova_today', :'nova_out_start', :'nova_out_end')::jsonb,
  'team', :'nova_team'
);

select tests.as_postgres();
insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
values (:'nova', 'nova-phone', 'whatsapp', '919000000072', '{"name": "Nova Hours Lead"}');
select contact_id as nova_hours_contact from crm.contact_addresses where organization_id = :'nova' and address = '919000000072' \gset
select crm._ensure_lead(:'nova', :'nova_hours_contact', 'organic') as nova_hours_lead \gset
update crm.leads set status = 'qualified' where id = :'nova_hours_lead';
select crm._ensure_assignment(:'nova', :'nova_hours_lead');
select is(
  (select assigned_to from crm.leads where id = :'nova_hours_lead'),
  null,
  'a lead that qualifies outside the single team''s working hours stays unassigned'
);

select crm.sweep_lead_reassignment();
select is(
  (select assigned_to from crm.leads where id = :'nova_hours_lead'),
  null,
  'the cron sweep retries it, but it is still outside hours -- still unassigned'
);

select tests.as_user('nova.owner@test.local');
select crm.set_setting(
  :'nova', 'assignment.working_hours',
  format('{"days": ["%s"], "start": "%s", "end": "%s"}', :'nova_today', :'nova_in_start', :'nova_in_end')::jsonb,
  'team', :'nova_team'
);

select tests.as_postgres();
select crm.sweep_lead_reassignment();
select isnt(
  (select assigned_to from crm.leads where id = :'nova_hours_lead'),
  null,
  'once the team is back in its working hours, the next sweep tick picks up the never-assigned lead'
);

-- Adding a second team removes the no-ambiguity single-team fallback ----------------------

select tests.as_user('nova.owner@test.local');
select crm.create_team(:'nova', 'Trading Desk') as nova_team2 \gset

select tests.as_postgres();
insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
values (:'nova', 'nova-phone', 'whatsapp', '919000000071', '{"name": "Nova Lead 2"}');
select contact_id as nova_contact2 from crm.contact_addresses where organization_id = :'nova' and address = '919000000071' \gset
select crm._ensure_lead(:'nova', :'nova_contact2', 'organic') as nova_lead2 \gset
update crm.leads set status = 'qualified' where id = :'nova_lead2';
select crm._ensure_assignment(:'nova', :'nova_lead2');
select is(
  (select assigned_to from crm.leads where id = :'nova_lead2'),
  null,
  'once a second team exists, the single-team fallback no longer applies -- unassigned, no guessing'
);

select tests.create_user('nova.rep5@test.local') as nova_rep5_user \gset
select tests.add_member(:'nova', 'nova.rep5@test.local', 'viewer') as nova_rep5 \gset
select tests.as_user('nova.owner@test.local');
select crm.set_member_role(:'nova_rep5', 'sales_rep');

select tests.as_postgres();
select is_empty(
  format($$ select 1 from crm.team_members where agent_id = %L $$, :'nova_rep5'),
  'with more than one team, granting sales_rep auto-joins no one -- the Members page shows No team instead of guessing'
);

-- Availability: crm._pick_assignee skips a member marked unavailable ----------------------

select tests.as_user('nova.owner@test.local');
select crm.create_team(:'nova', 'Availability Test') as nova_avail_team \gset
select crm.set_team_member(:'nova_avail_team', :'nova_rep1', true);
select crm.set_team_member(:'nova_avail_team', :'nova_rep2', true);

select tests.as_postgres();
select isnt(
  crm._pick_assignee(:'nova', :'nova_avail_team'),
  null,
  'both members available -- someone is pickable'
);

select tests.as_user('nova.owner@test.local');
select crm.set_team_member_availability(:'nova_avail_team', :'nova_rep1', false);

select tests.as_postgres();
select is(
  crm._pick_assignee(:'nova', :'nova_avail_team'),
  :'nova_rep2'::uuid,
  'rep1 marked unavailable -- round robin always picks rep2'
);
select is(
  crm._pick_assignee(:'nova', :'nova_avail_team'),
  :'nova_rep2'::uuid,
  '...consistently, not a tie-break fluke'
);

select tests.as_user('nova.rep1@test.local');
select lives_ok(
  format($$ select crm.set_team_member_availability(%L, %L, true) $$, :'nova_avail_team', :'nova_rep1'),
  'rep1 can mark themselves available again without teams.manage'
);

select tests.as_user('nova.rep2@test.local');
select throws_ok(
  format($$ select crm.set_team_member_availability(%L, %L, false) $$, :'nova_avail_team', :'nova_rep1'),
  '42501',
  null,
  'rep2 cannot mark a DIFFERENT member unavailable without teams.manage'
);

-- Team manager: label only, requires existing membership -----------------------------------

select tests.as_user('nova.owner@test.local');
select throws_ok(
  format($$ select crm.set_team_manager(%L, %L) $$, :'nova_avail_team', :'nova_manager'),
  '22023',
  null,
  'cannot mark a non-member as the team manager'
);
select lives_ok(
  format($$ select crm.set_team_manager(%L, %L) $$, :'nova_avail_team', :'nova_rep2'),
  'can mark an existing member as the manager'
);
select is(
  (select manager_agent_id from crm.teams where id = :'nova_avail_team'),
  :'nova_rep2'::uuid,
  '...and it sticks'
);
select lives_ok(
  format($$ select crm.set_team_manager(%L, null) $$, :'nova_avail_team'),
  'clearing the manager with null succeeds'
);
select is(
  (select manager_agent_id from crm.teams where id = :'nova_avail_team'),
  null,
  '...and it is cleared'
);

-- Permission matrix: Sales Manager gets teams.manage, never members.manage/organization.manage --

select tests.as_user('nova.manager@test.local');
select lives_ok(
  format($$ select crm.create_team(%L, 'Manager Test Team') $$, :'nova'),
  'a Sales Manager can create a team (teams.manage)'
);
select id as nova_mgr_team from crm.teams where organization_id = :'nova' and name = 'Manager Test Team' \gset

select lives_ok(
  format($$ select crm.set_team_member(%L, %L, true) $$, :'nova_mgr_team', :'nova_rep1'),
  'a Sales Manager can add a member to a team'
);
select lives_ok(
  format($$ select crm.set_team_member_weight(%L, %L, 2) $$, :'nova_mgr_team', :'nova_rep1'),
  'a Sales Manager can set a member''s weight'
);
select lives_ok(
  format($$ select crm.set_team_manager(%L, %L) $$, :'nova_mgr_team', :'nova_rep1'),
  'a Sales Manager can mark the team manager'
);
select lives_ok(
  format($$ select crm.set_team_member_availability(%L, %L, false) $$, :'nova_mgr_team', :'nova_rep1'),
  'a Sales Manager can mark another member unavailable'
);
select lives_ok(
  format($$ select crm.set_assignment_rule(%L, %L, null, null, null, 1) $$, :'nova', :'nova_mgr_team'),
  'a Sales Manager can create an assignment rule'
);
select id as nova_mgr_rule from crm.assignment_rules
  where organization_id = :'nova' and team_id = :'nova_mgr_team' \gset
select lives_ok(
  format($$ select crm.update_assignment_rule(%L, %L, 'hi', null, null, 1, true) $$, :'nova_mgr_rule', :'nova_mgr_team'),
  'a Sales Manager can update an assignment rule'
);
select lives_ok(
  format($$ select crm.delete_assignment_rule(%L) $$, :'nova_mgr_rule'),
  'a Sales Manager can delete an assignment rule'
);
select lives_ok(
  format(
    $$ select crm.set_setting(%L, 'assignment.working_hours',
         '{"days": ["mon"], "start": "09:00", "end": "18:00"}'::jsonb, 'team', %L) $$,
    :'nova', :'nova_mgr_team'
  ),
  'a Sales Manager can set their team''s working hours'
);

select tests.as_user('nova.owner@test.local');
select crm.invite_member(:'nova', 'nova.invitee@test.local', 'sales_rep') as nova_invitation \gset

select tests.as_user('nova.manager@test.local');
select throws_ok(
  format($$ select crm.invite_member(%L, 'nova.invitee2@test.local', 'sales_rep') $$, :'nova'),
  '42501', null,
  'a Sales Manager cannot invite a member (members.invite)'
);
select throws_ok(
  format($$ select crm.revoke_invitation(%L) $$, :'nova_invitation'),
  '42501', null,
  'a Sales Manager cannot revoke an invitation (members.invite)'
);
select throws_ok(
  format($$ select crm.set_member_role(%L, 'sales_rep') $$, :'nova_rep1'),
  '42501', null,
  'a Sales Manager cannot change a member''s role (members.manage)'
);
select throws_ok(
  format($$ select crm.deactivate_member(%L) $$, :'nova_rep1'),
  '42501', null,
  'a Sales Manager cannot deactivate a member (members.manage)'
);
select throws_ok(
  format($$ select crm.set_setting(%L, 'assignment.auto_assign', 'true'::jsonb) $$, :'nova'),
  '42501', null,
  'a Sales Manager cannot change the tenant-wide auto-assign default (organization.manage)'
);

-- Confirming regression: owner-tier billing RLS is untouched by teams.manage ---------------

select tests.as_postgres();
insert into billing.invoices (organization_id) values (:'nova') returning id as nova_invoice \gset
insert into billing.payments (invoice_id, organization_id, amount) values (:'nova_invoice', :'nova', 100);

select tests.as_user('nova.manager@test.local');
select is_empty(
  format($$ select 1 from billing.invoices where organization_id = %L $$, :'nova'),
  'a Sales Manager cannot read their org''s billing invoices (owner-tier RLS, unaffected by teams.manage)'
);
select is_empty(
  format($$ select 1 from billing.payments where organization_id = %L $$, :'nova'),
  'a Sales Manager cannot read their org''s billing payments'
);

select tests.as_user('nova.owner@test.local');
select isnt(
  (select count(*) from billing.invoices where organization_id = :'nova'),
  0::bigint,
  'sanity check: the owner CAN see it -- confirms RLS, not a missing row, blocked the manager above'
);
select isnt(
  (select count(*) from billing.payments where organization_id = :'nova'),
  0::bigint,
  '...same sanity check for payments'
);

select * from finish();
rollback;
