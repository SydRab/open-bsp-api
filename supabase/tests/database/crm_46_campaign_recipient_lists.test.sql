-- P4-09 part 2: per-recipient lists, CSV export, the campaign picker.
-- Same nine hand-built recipients as crm_45 (one per outcome):
--   c1 delivered+read, replied at +71h, stage moved             (rep A)
--   c2 delivered, reply outside the window                     (rep B)
--   c3 delivered, opted out                                    (rep A)
--   c4 failed, webhook 131049                                  (rep B)
--   c5 failed, Graph 131026, no lead                           (none)
--   c6 blocked by our own frequency cap                        (rep A)
--   c7 skipped (no WhatsApp address), no lead                  (none)
--   c8 sent, human click, no reply                             (rep A)
--   c9 pending                                                 (rep B)
-- Lists: marketing/sales_manager see everyone, reps only their own rows,
-- finance/viewer (counts-only) and outsiders are refused. Export: scope
-- 'all' + contacts.export, audited.
begin;
\ir _helpers.psql

select plan(48);

select tests.create_user('owner@test.local') as owner_user \gset
select tests.create_user('marketing@test.local') as marketing_user \gset
select tests.create_user('manager@test.local') as manager_user \gset
select tests.create_user('finance@test.local') as finance_user \gset
select tests.create_user('rep-a@test.local') as rep_a_user \gset
select tests.create_user('rep-b@test.local') as rep_b_user \gset
select tests.create_user('viewer@test.local') as viewer_user \gset
select tests.create_user('teacher@test.local') as teacher_user \gset
select tests.create_org('owner@test.local', 'Analytics Academy') as org \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'marketing@test.local', 'marketing') as marketing_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'manager@test.local', 'sales_manager') as manager_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'finance@test.local', 'finance') as finance_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'rep-a@test.local', 'sales_rep') as rep_a_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'rep-b@test.local', 'sales_rep') as rep_b_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'viewer@test.local', 'viewer') as viewer_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'teacher@test.local', 'teacher') as teacher_agent \gset

select tests.create_user('other-owner@test.local') as other_owner_user \gset
select tests.create_org('other-owner@test.local', 'Other Academy') as other_org \gset

select tests.as_postgres();
insert into public.organizations_addresses (organization_id, service, address, status)
values (:'org', 'whatsapp', '910000000045', 'connected');

select tests.as_service();
insert into crm.templates (
  organization_id, organization_address, meta_id, name, category, language, status, components
)
values (
  :'org', '910000000045', 'meta-tpl-analytics', 'analytics_offer', 'MARKETING', 'en', 'APPROVED',
  '[{"type":"BODY","text":"Hi {{1}}","example":{"body_text":[["Friend"]]}}]'::jsonb
);

select tests.as_user('marketing@test.local');
select crm.create_segment(:'org', 'Everyone', 'dynamic', '[]'::jsonb) as seg \gset
select crm.create_campaign(
  :'org', 'Analytics Test', '910000000045', 'analytics_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"field","value":"display_name"}]'::jsonb
) as campaign_id \gset

-- Build the nine recipients directly (no fan-out needed: analytics only
-- reads campaign_recipients + messages + the side tables) --------------------
select tests.as_postgres();
select set_config('t.org', :'org', true);
select set_config('t.campaign', :'campaign_id', true);
select set_config('t.rep_a', :'rep_a_agent', true);
select set_config('t.rep_b', :'rep_b_agent', true);

do $$
declare
  v_org uuid := current_setting('t.org')::uuid;
  v_campaign uuid := current_setting('t.campaign')::uuid;
  v_rep_a uuid := current_setting('t.rep_a')::uuid;
  v_rep_b uuid := current_setting('t.rep_b')::uuid;
  v_t timestamptz := now() - interval '20 days';  -- every send happens at v_t
  v_tpl jsonb := '{"version":"1","type":"data","kind":"template","data":{}}'::jsonb;
  v_txt jsonb := '{"version":"1","type":"text","kind":"text","text":"hi"}'::jsonb;
  r record;
  v_contact uuid;
  v_conv uuid;
  v_msg uuid;
  v_recipient uuid;
  v_lead uuid;
  v_link uuid;
begin
  for r in
    select * from (values
      (1, '919000004501', v_rep_a,
        jsonb_build_object('sent', v_t, 'delivered', v_t + interval '1 minute', 'read', v_t + interval '2 minutes',
          'pricing', '{"pricing_model":"PMP","category":"marketing","type":"regular"}'::jsonb)),
      (2, '919000004502', v_rep_b,
        jsonb_build_object('sent', v_t, 'delivered', v_t + interval '1 minute',
          'pricing', '{"pricing_model":"PMP","category":"marketing","type":"regular"}'::jsonb)),
      (3, '919000004503', v_rep_a,
        jsonb_build_object('sent', v_t, 'delivered', v_t + interval '1 minute',
          'pricing', '{"pricing_model":"PMP","category":"service","type":"free_customer_service"}'::jsonb)),
      (4, '919000004504', v_rep_b,
        jsonb_build_object('sent', v_t, 'failed', v_t + interval '1 minute',
          'errors', '[{"code":131049,"title":"healthy ecosystem","message":"x","error_data":{"details":""}}]'::jsonb)),
      (5, '919000004505', null::uuid,
        jsonb_build_object('failed', v_t,
          'errors', '[{"error":{"code":131026,"message":"Unable to deliver"},"category":"undeliverable"}]'::jsonb)),
      (6, '919000004506', v_rep_a,
        jsonb_build_object('failed', v_t,
          'errors', '[{"category":"marketing_cap","message":"frequency cap"}]'::jsonb)),
      (7, '919000004507', null::uuid, null::jsonb),
      (8, '919000004508', v_rep_a,
        jsonb_build_object('sent', v_t,
          'pricing', '{"pricing_model":"PMP","category":"marketing","type":"regular"}'::jsonb)),
      (9, '919000004509', v_rep_b, jsonb_build_object('pending', v_t))
    ) as t(n, phone, assignee, status)
  loop
    insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
    values (v_org, '910000000045', 'whatsapp', r.phone, jsonb_build_object('name', 'C' || r.n));
    select ca.contact_id into v_contact from crm.contact_addresses ca
    where ca.organization_id = v_org and ca.address = r.phone;

    if r.status is null then
      insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status, skip_reason)
      values (v_campaign, v_org, v_contact, 'skipped', 'no_whatsapp_address')
      returning id into v_recipient;
    else
      insert into public.conversations (organization_id, organization_address, address, service, name)
      values (v_org, '910000000045', r.phone, 'whatsapp', 'C' || r.n)
      returning id into v_conv;

      insert into public.messages (
        organization_id, conversation_id, service, organization_address, conversation_address, content, status, timestamp
      ) values (v_org, v_conv, 'whatsapp', '910000000045', r.phone, v_tpl, r.status, v_t)
      returning id into v_msg;

      insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status, message_id)
      values (v_campaign, v_org, v_contact, 'attempted', v_msg)
      returning id into v_recipient;
    end if;

    if r.assignee is not null then
      insert into crm.leads (organization_id, contact_id, source, assigned_to, assigned_at)
      values (v_org, v_contact, 'manual', r.assignee, v_t)
      returning id into v_lead;
    end if;

    -- Side effects per recipient.
    if r.n = 1 then
      insert into public.messages (organization_id, conversation_id, service, organization_address,
        conversation_address, sender_address, content, status, timestamp)
      values (v_org, v_conv, 'whatsapp', '910000000045', r.phone, r.phone, v_txt, '{}'::jsonb, v_t + interval '71 hours');
      insert into crm.audit_log (organization_id, actor_type, action, target_type, target_id, created_at)
      values (v_org, 'system', 'lead.stage_changed', 'lead', v_lead::text, v_t + interval '71 hours' + interval '6 days');
    elsif r.n = 2 then
      insert into public.messages (organization_id, conversation_id, service, organization_address,
        conversation_address, sender_address, content, status, timestamp)
      values (v_org, v_conv, 'whatsapp', '910000000045', r.phone, r.phone, v_txt, '{}'::jsonb, v_t + interval '73 hours');
    elsif r.n = 3 then
      insert into public.messages (organization_id, conversation_id, service, organization_address,
        conversation_address, sender_address, content, status, timestamp)
      values (v_org, v_conv, 'whatsapp', '910000000045', r.phone, r.phone, v_txt, '{}'::jsonb, v_t - interval '1 hour');
      insert into crm.contacts_consent (organization_id, organization_address, service, address, status, source, created_at)
      values (v_org, '910000000045', 'whatsapp', r.phone, 'opted_out', 'keyword', v_t + interval '10 hours');
    elsif r.n = 8 then
      insert into crm.tracked_links (organization_id, campaign_id, campaign_recipient_id, token, destination_url)
      values (v_org, v_campaign, v_recipient, 'tok450008', 'https://example.com')
      returning id into v_link;
      insert into crm.link_clicks (organization_id, tracked_link_id, user_agent, ip_hash, is_bot, created_at)
      values
        (v_org, v_link, 'WhatsApp/2.0', 'bot-hash', true, v_t + interval '5 minutes'),
        (v_org, v_link, 'Mozilla/5.0', 'human-hash', false, v_t + interval '1 hour');
      insert into crm.audit_log (organization_id, actor_type, action, target_type, target_id, created_at)
      values (v_org, 'system', 'lead.status_changed', 'lead', v_lead::text, v_t + interval '1 hour' + interval '8 days');
    end if;
  end loop;
end;
$$;

-- Results only list launched campaigns; mark this one completed, and add a
-- second launched campaign that reached nobody's assigned lead.
update crm.campaigns set status = 'completed' where id = :'campaign_id';

select tests.as_user('marketing@test.local');
select crm.create_campaign(
  :'org', 'Empty Launch', '910000000045', 'analytics_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"field","value":"display_name"}]'::jsonb
) as empty_campaign_id \gset
select crm.create_campaign(
  :'org', 'Still Draft', '910000000045', 'analytics_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"field","value":"display_name"}]'::jsonb
) as draft_campaign_id \gset
select tests.as_postgres();
update crm.campaigns set status = 'canceled' where id = :'empty_campaign_id';

-- Buckets (marketing: broadcasts.create) -------------------------------------------------------
select tests.as_user('marketing@test.local');
create temp table l as select * from crm.list_campaign_recipients(:'campaign_id', 'all', null, 50);

select is((select count(*) from l), 9::bigint, 'the all bucket lists every recipient');
select is(
  (select phone from l where display_name = 'C1'), '919000004501',
  'a sent recipient''s phone comes from the message'
);
select is(
  (select phone from l where display_name = 'C7'), '919000004507',
  'a skipped recipient''s phone falls back to the contact''s WhatsApp address'
);
select is(
  (select assigned_to from l where display_name = 'C1'), :'rep_a_agent'::uuid,
  'each row carries the assigned rep'
);
select isnt((select assigned_to_name from l where display_name = 'C1'), null, 'and the rep''s name');
select is(
  (select array_agg(recipient_id order by recipient_id) from l),
  (select array_agg(recipient_id) from l),
  'rows come back in recipient-id order (the keyset)'
);
drop table l;

select is(
  (select array_agg(display_name order by display_name) from crm.list_campaign_recipients(:'campaign_id', 'replied')),
  array['C1'], 'replied: only the 71h reply'
);
select is(
  (select array_agg(display_name order by display_name) from crm.list_campaign_recipients(:'campaign_id', 'delivered_not_read')),
  array['C2', 'C3'], 'delivered_not_read: delivered without a read receipt'
);
select is(
  (select count(*) from crm.list_campaign_recipients(:'campaign_id', 'read_not_replied')),
  0::bigint, 'read_not_replied: the only reader replied'
);
select is(
  (select array_agg(display_name) from crm.list_campaign_recipients(:'campaign_id', 'clicked_not_replied')),
  array['C8'], 'clicked_not_replied: the human click without a reply'
);
select is(
  (select array_agg(display_name order by display_name) from crm.list_campaign_recipients(:'campaign_id', 'failed')),
  array['C4', 'C5', 'C6'], 'failed: webhook, synchronous and policy failures'
);
select is(
  (select row(display_name, error_code, failure_group)::text from crm.list_campaign_recipients(:'campaign_id', 'failed:marketing_cap')),
  row('C4', 131049, 'marketing_cap')::text, 'failed:<group> narrows to one failure group, with Meta''s code'
);
select is(
  (select array_agg(display_name) from crm.list_campaign_recipients(:'campaign_id', 'skipped')),
  array['C7'], 'skipped: no WhatsApp address'
);
select is(
  (select array_agg(display_name) from crm.list_campaign_recipients(:'campaign_id', 'opted_out')),
  array['C3'], 'opted_out: within 72h of sending'
);
select is(
  (select array_agg(display_name) from crm.list_campaign_recipients(:'campaign_id', 'stage_moved')),
  array['C1'], 'stage_moved: within 7 days of the reply'
);
select is(
  (select array_agg(display_name) from crm.list_campaign_recipients(:'campaign_id', 'pending')),
  array['C9'], 'pending: not sent or failed yet'
);
select throws_ok(
  format($$ select * from crm.list_campaign_recipients(%L, 'everyone') $$, :'campaign_id'),
  '22023', null, 'an unknown bucket is refused'
);
select throws_ok(
  format($$ select * from crm.list_campaign_recipients(%L, 'failed:Robert''); drop table x') $$, :'campaign_id'),
  '22023', null, 'a malformed failed:<group> bucket is refused'
);

-- Keyset pagination: pages of 4 cover everyone once ------------------------------------------------
select set_config('t.p1', (select (array_agg(recipient_id order by recipient_id desc))[1]::text from crm.list_campaign_recipients(:'campaign_id', 'all', null, 4)), true);
select set_config('t.p2', (select (array_agg(recipient_id order by recipient_id desc))[1]::text from crm.list_campaign_recipients(:'campaign_id', 'all', current_setting('t.p1')::uuid, 4)), true);
create temp table pages as
  select 1 as page, * from crm.list_campaign_recipients(:'campaign_id', 'all', null, 4)
  union all
  select 2, * from crm.list_campaign_recipients(:'campaign_id', 'all', current_setting('t.p1')::uuid, 4)
  union all
  select 3, * from crm.list_campaign_recipients(:'campaign_id', 'all', current_setting('t.p2')::uuid, 4);
select is(
  (select array_agg(n order by page) from (select page, count(*) as n from pages group by page) x),
  array[4, 4, 1]::bigint[], 'pages of 4, 4 and 1'
);
select is(
  (select count(distinct recipient_id) from pages), 9::bigint,
  'the three pages hold nine distinct recipients: no duplicates, no gaps'
);
drop table pages;
select is(
  (select count(*) from crm.list_campaign_recipients(:'campaign_id', 'all', null, 0)), 1::bigint,
  'a page size below 1 is raised to 1'
);

-- Who may list ------------------------------------------------------------------------------------
select tests.as_user('manager@test.local');
select is(
  (select count(*) from crm.list_campaign_recipients(:'campaign_id')), 9::bigint,
  'sales_manager (deals.view_all) lists every recipient without broadcasts.create'
);

select tests.as_user('rep-a@test.local');
select is(
  (select array_agg(display_name order by display_name) from crm.list_campaign_recipients(:'campaign_id')),
  array['C1', 'C3', 'C6', 'C8'], 'rep A lists only their own assigned recipients'
);
select is(
  (select array_agg(display_name) from crm.list_campaign_recipients(:'campaign_id', 'failed')),
  array['C6'], 'rep A''s failed bucket holds only their own failure'
);

select tests.as_user('rep-b@test.local');
select is(
  (select count(*) from crm.list_campaign_recipients(:'campaign_id') where assigned_to is distinct from :'rep_b_agent'::uuid),
  0::bigint, 'rep B never sees a row that is not assigned to them'
);
select is(
  (select array_agg(display_name order by display_name) from crm.list_campaign_recipients(:'campaign_id')),
  array['C2', 'C4', 'C9'], 'rep B lists c2, c4, c9'
);

select tests.as_user('finance@test.local');
select throws_ok(
  format($$ select * from crm.list_campaign_recipients(%L) $$, :'campaign_id'),
  '42501', null, 'finance sees counts only, never names and phones'
);
select tests.as_user('viewer@test.local');
select throws_ok(
  format($$ select * from crm.list_campaign_recipients(%L) $$, :'campaign_id'),
  '42501', null, 'a viewer sees counts only, never names and phones'
);
select tests.as_user('teacher@test.local');
select throws_ok(
  format($$ select * from crm.list_campaign_recipients(%L) $$, :'campaign_id'),
  '42501', null, 'a teacher cannot list recipients'
);
select tests.as_user('other-owner@test.local');
select throws_ok(
  format($$ select * from crm.list_campaign_recipients(%L) $$, :'campaign_id'),
  '42501', null, 'another organization''s owner cannot list this campaign''s recipients'
);
select throws_ok(
  $$ select * from crm.list_campaign_recipients('00000000-0000-0000-0000-000000000000') $$,
  'P0002', null, 'an unknown campaign is not found'
);

-- Export -----------------------------------------------------------------------------------------
select tests.as_user('rep-a@test.local');
select throws_ok(
  format($$ select * from crm.export_campaign_recipients(%L) $$, :'campaign_id'),
  '42501', null, 'a rep cannot export, not even their own rows'
);
select tests.as_user('finance@test.local');
select throws_ok(
  format($$ select * from crm.export_campaign_recipients(%L) $$, :'campaign_id'),
  '42501', null, 'finance cannot export'
);
select tests.as_user('other-owner@test.local');
select throws_ok(
  format($$ select * from crm.export_campaign_recipients(%L) $$, :'campaign_id'),
  '42501', null, 'another organization''s owner cannot export'
);

select tests.as_user('manager@test.local');
select is(
  (select count(*) from crm.export_campaign_recipients(:'campaign_id')), 9::bigint,
  'sales_manager (contacts.export) exports every recipient'
);
select tests.as_user('marketing@test.local');
select is(
  (select count(*) from crm.export_campaign_recipients(:'campaign_id', 'failed')), 3::bigint,
  'an export can be narrowed to one bucket'
);

select tests.as_postgres();
select is(
  (
    select jsonb_agg(a.details order by a.id)
    from crm.audit_log a
    where a.organization_id = :'org' and a.action = 'campaign.recipients_exported'
      and a.target_type = 'campaign' and a.target_id = :'campaign_id'
  ),
  '[{"bucket": "all", "count": 9}, {"bucket": "failed", "count": 3}]'::jsonb,
  'each export is audited with its bucket and row count, and nothing personal'
);
select is(
  (select array_agg(a.actor_agent_id order by a.id) from crm.audit_log a
   where a.organization_id = :'org' and a.action = 'campaign.recipients_exported'),
  array[:'manager_agent'::uuid, :'marketing_agent'::uuid],
  'the audit names who exported'
);

-- The campaign picker ------------------------------------------------------------------------------
select tests.as_user('marketing@test.local');
select is(
  (select array_agg(name order by name) from crm.list_campaigns_for_results(:'org')),
  array['Analytics Test', 'Empty Launch'], 'scope all: every launched campaign, drafts left out'
);
select is(
  (select distinct scope from crm.list_campaigns_for_results(:'org')), 'all', 'and says the scope'
);
select tests.as_user('finance@test.local');
select is(
  (select count(*) from crm.list_campaigns_for_results(:'org')), 2::bigint,
  'finance can pick campaigns (counts are open to them)'
);
select tests.as_user('rep-a@test.local');
select is(
  (select array_agg(name) from crm.list_campaigns_for_results(:'org')),
  array['Analytics Test'], 'a rep sees only campaigns that reached their own leads'
);
select is(
  (select distinct scope from crm.list_campaigns_for_results(:'org')), 'own', 'with the own scope'
);
select tests.as_user('teacher@test.local');
select throws_ok(
  format($$ select * from crm.list_campaigns_for_results(%L) $$, :'org'),
  '42501', null, 'a teacher cannot list campaign results'
);
select tests.as_user('other-owner@test.local');
select throws_ok(
  format($$ select * from crm.list_campaigns_for_results(%L) $$, :'org'),
  '42501', null, 'another organization''s owner cannot list this org''s campaigns'
);

-- Internal helpers stay internal ------------------------------------------------------------------
select tests.as_user('owner@test.local');
select throws_ok(
  format($$ select * from crm._campaign_bucket_rows(%L, null, 'all', null, null) $$, :'campaign_id'),
  '42501', null, 'the bucket-rows helper is internal (it skips the access check)'
);

-- Speed: a page out of 5,000+ recipients ----------------------------------------------------------
select tests.as_postgres();
do $$
declare
  v_org uuid := current_setting('t.org')::uuid;
  v_campaign uuid := current_setting('t.campaign')::uuid;
  v_t timestamptz := now() - interval '3 days';
begin
  insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
  select v_org, '910000000045', 'whatsapp', '9180000' || lpad(g::text, 5, '0'), jsonb_build_object('name', 'Bulk ' || g)
  from generate_series(1, 5000) g;

  insert into public.conversations (organization_id, organization_address, address, service, name)
  select v_org, '910000000045', '9180000' || lpad(g::text, 5, '0'), 'whatsapp', 'Bulk ' || g
  from generate_series(1, 5000) g;

  with m as (
    insert into public.messages (
      organization_id, conversation_id, service, organization_address, conversation_address, content, status, timestamp
    )
    select v_org, c.id, 'whatsapp', '910000000045', c.address,
      '{"version":"1","type":"data","kind":"template","data":{}}'::jsonb,
      jsonb_build_object('sent', v_t, 'delivered', v_t,
        'pricing', '{"pricing_model":"PMP","category":"marketing","type":"regular"}'::jsonb),
      v_t
    from public.conversations c
    where c.organization_id = v_org and c.address like '9180000%'
    returning id, conversation_address
  )
  insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status, message_id)
  select v_campaign, v_org, ca.contact_id, 'attempted', m.id
  from m
  join crm.contact_addresses ca on ca.organization_id = v_org and ca.address = m.conversation_address;
end;
$$;

select tests.as_user('manager@test.local');
select set_config('t.started', clock_timestamp()::text, true);
select is(
  (select count(*) from crm.list_campaign_recipients(:'campaign_id', 'delivered_not_read', null, 50)), 50::bigint,
  'a full page out of 5,009 recipients'
);
select cmp_ok(
  clock_timestamp() - current_setting('t.started')::timestamptz,
  '<',
  interval '1500 milliseconds',
  'one page over 5,009 recipients answers in under 1.5s (CI headroom)'
);

select * from finish();
rollback;
