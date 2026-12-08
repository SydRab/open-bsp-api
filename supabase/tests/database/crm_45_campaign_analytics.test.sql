-- P4-09: campaign analytics. Nine hand-built recipients, one per outcome,
-- so every count is checked against a known answer:
--   c1 delivered+read, replied at +71h, lead stage moved 6 days later   (rep A)
--   c2 delivered, reply at +73h (outside the 72h window)                (rep B)
--   c3 delivered, inbound only BEFORE sending, opted out at +10h, free  (rep A)
--   c4 sent then failed, webhook error 131049                          (rep B)
--   c5 failed synchronously, Graph error 131026, no lead               (none)
--   c6 blocked by our own marketing frequency cap                      (rep A)
--   c7 skipped (no WhatsApp address), no lead                          (none)
--   c8 sent only, human click at +1h, stage moved 8 days after click   (rep A)
--   c9 still pending                                                   (rep B)
-- Plus access: sales_manager/finance/viewer see all counts, each rep sees only
-- their own assigned recipients (counts too), another org's
-- owner and a teacher are refused.
begin;
\ir _helpers.psql

select plan(36);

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

-- Full view (marketing: broadcasts.create) ------------------------------------------------------
select tests.as_user('marketing@test.local');
create temp table a as select * from crm.get_campaign_analytics(:'campaign_id');

select is((select scope from a), 'all', 'marketing sees the whole campaign');
select is((select audience from a), 9::bigint, 'audience counts every recipient, skipped included');
select is((select skipped from a), 1::bigint, 'one recipient was skipped (no WhatsApp address)');
select is((select pending from a), 1::bigint, 'one recipient is still pending');
select is((select sent from a), 4::bigint, 'sent excludes failures, even one Meta first marked sent');
select is((select delivered from a), 3::bigint, 'delivered counts delivered or read');
select is((select read from a), 1::bigint, 'read counts only receipts actually seen');
select is((select failed from a), 3::bigint, 'webhook, synchronous and policy failures all count as failed');
select is((select replied from a), 1::bigint, 'a reply at 71h counts; 73h and before-send do not');
select is((select clicked from a), 1::bigint, 'a human click counts; the preview bot alone would not');
select is((select opted_out from a), 1::bigint, 'an opt-out within 72h of sending counts');
select is((select stage_moved from a), 1::bigint, 'a stage move 6 days after the reply counts; 8 days after a click does not');
select is((select pricing_known from a), 4::bigint, 'every sent recipient carried Meta pricing');
select is((select billable from a), 3::bigint, 'free_customer_service is not billable');
select is((select billable_by_category from a), '{"marketing": 3}'::jsonb, 'billable recipients by Meta category');
select is((select actual_cost from a), 2.59::numeric, 'actual cost = 3 billable x the marketing/in rate');
select is((select estimated_cost from a), 6.90::numeric, 'estimate = 8 non-skipped x the template category rate');
select is(
  (select jsonb_agg(f ->> 'group' order by f ->> 'group') from a, jsonb_array_elements(a.failures) f),
  '["marketing_cap", "not_on_whatsapp", "own_frequency_cap", "skipped"]'::jsonb,
  'each failure lands in its plain-language group (131049, 131026, our own cap, skipped)'
);
select is(
  (select (f ->> 'code')::int from a, jsonb_array_elements(a.failures) f where f ->> 'group' = 'marketing_cap'),
  131049,
  'the failure list keeps Meta''s own code'
);
drop table a;

-- sales_manager (reports.view, lead_scope all) and finance: whole campaign, cost included -----
select tests.as_user('manager@test.local');
select is(
  (select row(scope, audience, failed) from crm.get_campaign_analytics(:'campaign_id'))::text,
  row('all', 9::bigint, 3::bigint)::text,
  'sales_manager sees the whole campaign without broadcasts.create'
);
select isnt(
  (select actual_cost from crm.get_campaign_analytics(:'campaign_id')), null,
  'sales_manager sees cost'
);

select tests.as_user('finance@test.local');
select is(
  (select audience from crm.get_campaign_analytics(:'campaign_id')), 9::bigint,
  'finance (reports.view, scope all) sees campaign counts'
);

-- Reps: only their own assigned recipients, in the counts too ------------------------------------
select tests.as_user('rep-a@test.local');
create temp table ra as select * from crm.get_campaign_analytics(:'campaign_id');
select is((select scope from ra), 'own', 'a rep gets the own scope');
select is((select audience from ra), 4::bigint, 'rep A counts only c1, c3, c6, c8');
select is((select sent from ra), 3::bigint, 'rep A: three of their recipients were sent');
select is((select failed from ra), 1::bigint, 'rep A: one failure (the frequency cap)');
select is((select replied from ra), 1::bigint, 'rep A: the one reply is theirs');
select is((select actual_cost from ra), null::numeric, 'a rep is not shown cost');
drop table ra;

select tests.as_user('rep-b@test.local');
select is(
  (select row(audience, replied, failed) from crm.get_campaign_analytics(:'campaign_id'))::text,
  row(3::bigint, 0::bigint, 1::bigint)::text,
  'rep B counts only c2, c4, c9, and none of rep A''s outcomes'
);

-- Refusals -----------------------------------------------------------------------------------------
select tests.as_user('viewer@test.local');
select is(
  (select audience from crm.get_campaign_analytics(:'campaign_id')), 9::bigint,
  'a viewer (reports.view, scope all) sees counts, like every other report'
);

select tests.as_user('teacher@test.local');
select throws_ok(
  format($$ select * from crm.get_campaign_analytics(%L) $$, :'campaign_id'),
  '42501', null, 'a teacher (no reports.view, no pipeline.view) is refused'
);

select tests.as_user('other-owner@test.local');
select throws_ok(
  format($$ select * from crm.get_campaign_analytics(%L) $$, :'campaign_id'),
  '42501', null, 'another organization''s owner cannot read this campaign'
);

select throws_ok(
  $$ select * from crm.get_campaign_analytics('00000000-0000-0000-0000-000000000000') $$,
  'P0002', null, 'an unknown campaign is not found'
);

-- The internal helpers are not callable by members ---------------------------------------------------
select tests.as_user('owner@test.local');
select throws_ok(
  format($$ select * from crm._campaign_recipient_outcomes(%L, null) $$, :'campaign_id'),
  '42501', null, 'the per-recipient outcome helper is internal (it skips the access check)'
);

-- Speed: 5,000 recipients stay well inside an interactive budget -----------------------------------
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
  (select audience from crm.get_campaign_analytics(:'campaign_id')), 5009::bigint,
  'the 5,000 extra recipients are counted'
);
select cmp_ok(
  clock_timestamp() - current_setting('t.started')::timestamptz,
  '<',
  interval '1500 milliseconds',
  'analytics over 5,009 recipients answers in under 1.5s (target 300ms; CI headroom)'
);

select * from finish();
rollback;
