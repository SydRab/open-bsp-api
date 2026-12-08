-- P4-09 part 3: one-click follow-up groups, the 24h "try again" lock, the
-- 131049 cooldown skip at launch, and the auto-pause fix.
-- Campaign A ("Followup Test") has seven hand-built recipients:
--   c1 delivered, not read                       -> delivered_not_read
--   c2 read, no reply                            -> read_not_replied
--   c3 read, replied within 72h                  -> (none)
--   c4 sent, human click, no reply               -> clicked_not_replied
--   c5 failed, webhook 131049 one hour ago       -> marketing_capped
--   c6 skipped by the 24h cooldown 3h ago        -> marketing_capped
--   c7 failed, 131026                            -> (none)
-- c8 is not in campaign A: its own marketing message failed with 131049
-- 25h ago, so the 24h cooldown no longer applies to it.
begin;
\ir _helpers.psql

select plan(40);

select tests.create_user('owner@test.local') as owner_user \gset
select tests.create_user('marketing@test.local') as marketing_user \gset
select tests.create_user('manager@test.local') as manager_user \gset
select tests.create_user('rep@test.local') as rep_user \gset
select tests.create_org('owner@test.local', 'Followup Academy') as org \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'marketing@test.local', 'marketing') as marketing_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'manager@test.local', 'sales_manager') as manager_agent \gset
select tests.as_user('owner@test.local');
select tests.add_member(:'org', 'rep@test.local', 'sales_rep') as rep_agent \gset

select tests.create_user('other-owner@test.local') as other_owner_user \gset
select tests.create_org('other-owner@test.local', 'Other Academy') as other_org \gset

select tests.as_postgres();
insert into public.organizations_addresses (organization_id, service, address, status)
values (:'org', 'whatsapp', '910000000047', 'connected');
-- Pre-pilot hardening: the campaign sweep pauses a number with no stored token.
select crm.set_whatsapp_access_token(:'org', '910000000047', 'test-token');

select tests.as_service();
insert into crm.templates (
  organization_id, organization_address, meta_id, name, category, language, status, components
)
values
  (:'org', '910000000047', 'meta-tpl-fu-m', 'fu_offer', 'MARKETING', 'en', 'APPROVED',
    '[{"type":"BODY","text":"Hi {{1}}","example":{"body_text":[["Friend"]]}}]'::jsonb),
  (:'org', '910000000047', 'meta-tpl-fu-u', 'fu_update', 'UTILITY', 'en', 'APPROVED',
    '[{"type":"BODY","text":"Your class is at {{1}}","example":{"body_text":[["10am"]]}}]'::jsonb);

select tests.as_user('marketing@test.local');
select crm.create_segment(:'org', 'Everyone', 'dynamic', '[]'::jsonb) as seg \gset
select crm.create_campaign(
  :'org', 'Followup Test', '910000000047', 'fu_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"fixed","value":"x"}]'::jsonb
) as campaign_id \gset
select crm.create_campaign(
  :'org', 'Nobody Reached', '910000000047', 'fu_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"fixed","value":"x"}]'::jsonb
) as empty_campaign_id \gset

select tests.as_postgres();
select set_config('t.org', :'org', true);
select set_config('t.campaign', :'campaign_id', true);

do $$
declare
  v_org uuid := current_setting('t.org')::uuid;
  v_campaign uuid := current_setting('t.campaign')::uuid;
  v_t timestamptz := now() - interval '2 hours';
  v_tpl jsonb := '{"version":"1","type":"data","kind":"template","data":{}}'::jsonb;
  v_txt jsonb := '{"version":"1","type":"text","kind":"text","text":"hi"}'::jsonb;
  r record;
  v_contact uuid;
  v_conv uuid;
  v_msg uuid;
  v_recipient uuid;
  v_link uuid;
begin
  for r in
    select * from (values
      (1, '919000004701', jsonb_build_object('sent', v_t, 'delivered', v_t + interval '1 minute')),
      (2, '919000004702', jsonb_build_object('sent', v_t, 'delivered', v_t + interval '1 minute',
        'read', v_t + interval '2 minutes')),
      (3, '919000004703', jsonb_build_object('sent', v_t, 'delivered', v_t + interval '1 minute',
        'read', v_t + interval '2 minutes')),
      (4, '919000004704', jsonb_build_object('sent', v_t)),
      (5, '919000004705', jsonb_build_object('sent', v_t, 'failed', now() - interval '1 hour',
        'errors', '[{"code":131049,"title":"healthy ecosystem","message":"x","error_data":{"details":""}}]'::jsonb)),
      (6, '919000004706', null::jsonb),
      (7, '919000004707', jsonb_build_object('sent', v_t, 'failed', v_t + interval '1 minute',
        'errors', '[{"code":131026,"title":"undeliverable"}]'::jsonb)),
      (8, '919000004708', jsonb_build_object('sent', now() - interval '26 hours', 'failed', now() - interval '25 hours',
        'errors', '[{"code":131049,"title":"healthy ecosystem"}]'::jsonb))
    ) as t(n, phone, status)
  loop
    insert into public.contacts_addresses (organization_id, organization_address, service, address, extra)
    values (v_org, '910000000047', 'whatsapp', r.phone, jsonb_build_object('name', 'F' || r.n));
    select ca.contact_id into v_contact from crm.contact_addresses ca
    where ca.organization_id = v_org and ca.address = r.phone;

    if r.n = 6 then
      insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status, skip_reason, updated_at)
      values (v_campaign, v_org, v_contact, 'skipped', 'marketing_cap_cooldown', now() - interval '3 hours');
      continue;
    end if;

    insert into public.conversations (organization_id, organization_address, address, service, name)
    values (v_org, '910000000047', r.phone, 'whatsapp', 'F' || r.n)
    returning id into v_conv;

    insert into public.messages (
      organization_id, conversation_id, service, organization_address, conversation_address, content, status, timestamp
    ) values (
      v_org, v_conv, 'whatsapp', '910000000047', r.phone, v_tpl, r.status,
      case when r.n = 8 then now() - interval '26 hours' else v_t end
    )
    returning id into v_msg;

    if r.n = 8 then
      continue;  -- c8's capped message is from some other send, not campaign A
    end if;

    insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status, message_id)
    values (v_campaign, v_org, v_contact, 'attempted', v_msg)
    returning id into v_recipient;

    if r.n = 3 then
      insert into public.messages (organization_id, conversation_id, service, organization_address,
        conversation_address, sender_address, content, status, timestamp)
      values (v_org, v_conv, 'whatsapp', '910000000047', r.phone, r.phone, v_txt, '{}'::jsonb, v_t + interval '5 minutes');
    elsif r.n = 4 then
      insert into crm.tracked_links (organization_id, campaign_id, campaign_recipient_id, token, destination_url)
      values (v_org, v_campaign, v_recipient, 'tok470004', 'https://example.com')
      returning id into v_link;
      insert into crm.link_clicks (organization_id, tracked_link_id, user_agent, ip_hash, is_bot, created_at)
      values (v_org, v_link, 'Mozilla/5.0', 'human-hash', false, v_t + interval '10 minutes');
    end if;
  end loop;
end;
$$;

update crm.campaigns set status = 'completed' where id = :'campaign_id';
update crm.campaigns set status = 'completed' where id = :'empty_campaign_id';

select id as c5 from crm.contacts where organization_id = :'org' and display_name = 'F5' \gset
select id as c6 from crm.contacts where organization_id = :'org' and display_name = 'F6' \gset
select id as c7 from crm.contacts where organization_id = :'org' and display_name = 'F7' \gset
select id as c8 from crm.contacts where organization_id = :'org' and display_name = 'F8' \gset

-- Who may create follow-up groups -------------------------------------------------------------
select tests.as_user('rep@test.local');
select throws_ok(
  format($$ select crm.create_followup_segment(%L, 'read_not_replied') $$, :'campaign_id'),
  '42501', null, 'a sales_rep cannot create a follow-up group'
);
select tests.as_user('manager@test.local');
select throws_ok(
  format($$ select crm.create_followup_segment(%L, 'read_not_replied') $$, :'campaign_id'),
  '42501', null, 'a sales_manager (results access, no broadcasts.create) cannot create a follow-up group'
);
select tests.as_user('other-owner@test.local');
select throws_ok(
  format($$ select crm.create_followup_segment(%L, 'read_not_replied') $$, :'campaign_id'),
  '42501', null, 'another organization''s owner cannot create a group from this campaign'
);
select throws_ok(
  $$ select crm.create_followup_segment('00000000-0000-0000-0000-000000000000', 'read_not_replied') $$,
  'P0002', null, 'an unknown campaign is P0002'
);

select tests.as_user('marketing@test.local');
select throws_ok(
  format($$ select crm.create_followup_segment(%L, 'replied') $$, :'campaign_id'),
  '22023', null, 'only the four follow-up buckets are accepted'
);
select throws_ok(
  format($$ select crm.create_followup_segment(%L, 'read_not_replied') $$, :'empty_campaign_id'),
  '22023', null, 'an empty group is refused rather than saved'
);
select is(
  (select count(*)::int from crm.segments where organization_id = :'org'),
  1,
  'the refused empty group left no segment behind'
);

-- Bucket membership ---------------------------------------------------------------------------
select crm.create_followup_segment(:'campaign_id', 'delivered_not_read') as seg_dnr \gset
select crm.create_followup_segment(:'campaign_id', 'read_not_replied', 'Nudge readers') as seg_rnr \gset
select crm.create_followup_segment(:'campaign_id', 'clicked_not_replied') as seg_cnr \gset
select crm.create_followup_segment(:'campaign_id', 'marketing_capped') as seg_cap \gset

select results_eq(
  format($$ select c.display_name from crm.segment_members sm join crm.contacts c on c.id = sm.contact_id
            where sm.segment_id = %L order by 1 $$, :'seg_dnr'),
  $$ values ('F1'::text) $$,
  'delivered_not_read = delivered and not read'
);
select results_eq(
  format($$ select c.display_name from crm.segment_members sm join crm.contacts c on c.id = sm.contact_id
            where sm.segment_id = %L order by 1 $$, :'seg_rnr'),
  $$ values ('F2'::text) $$,
  'read_not_replied = read, no reply within 72h (F3 replied)'
);
select results_eq(
  format($$ select c.display_name from crm.segment_members sm join crm.contacts c on c.id = sm.contact_id
            where sm.segment_id = %L order by 1 $$, :'seg_cnr'),
  $$ values ('F4'::text) $$,
  'clicked_not_replied = a human click and no reply'
);
select results_eq(
  format($$ select c.display_name from crm.segment_members sm join crm.contacts c on c.id = sm.contact_id
            where sm.segment_id = %L order by 1 $$, :'seg_cap'),
  $$ values ('F5'::text), ('F6'::text) $$,
  'marketing_capped = Meta 131049 failures plus cooldown skips (F7''s 131026 is not included)'
);

select results_eq(
  format($$ select name, type, source_bucket, source_campaign_id, criteria from crm.segments where id = %L $$, :'seg_cap'),
  format($$ values ('Try again after 24h – Followup Test'::text, 'static'::text, 'marketing_capped'::text, %L::uuid, '[]'::jsonb) $$, :'campaign_id'),
  'the capped group is a static, criteria-less segment with the "Try again after 24h" default name'
);
select is(
  (select available_after from crm.segments where id = :'seg_cap'),
  now() - interval '1 hour' + interval '24 hours',
  'available_after = the latest cap in the group (F5, 1h ago; F6''s skip was 3h ago) + 24h'
);
select is(
  (select name from crm.segments where id = :'seg_rnr'),
  'Nudge readers',
  'a given name is used'
);
select ok(
  (select available_after is null from crm.segments where id = :'seg_rnr'),
  'only the capped group is locked'
);
select tests.as_postgres();
select ok(
  exists(
    select 1 from crm.audit_log
    where organization_id = :'org' and action = 'segment.followup_created'
      and target_id = :'seg_cap' and (details->>'count')::int = 2
      and details->>'bucket' = 'marketing_capped'
  ),
  'creating a follow-up group is audited with bucket and count, no personal data'
);

-- The marketing_capped list bucket matches the group ----
select tests.as_user('marketing@test.local');
-- --------------------------------------------
select is(
  (select count(*)::int from crm.list_campaign_recipients(:'campaign_id', 'marketing_capped', null, 50)),
  2,
  'the marketing_capped list bucket shows the same two people'
);

-- Isolation: another org can't see the group ----------------------------------------------------
select tests.as_user('other-owner@test.local');
select is(
  (select count(*)::int from crm.segments where id = :'seg_cap'),
  0,
  'another organization cannot read this org''s follow-up group (RLS)'
);
select is(
  (select count(*)::int from crm.segment_members where segment_id = :'seg_cap'),
  0,
  'another organization cannot read its members (RLS)'
);

-- No refresh, no re-filter; renaming is fine ---------------------------------------------------
select tests.as_user('marketing@test.local');
select throws_ok(
  format($$ select crm.refresh_segment(%L) $$, :'seg_cap'),
  '22023', null, 'a follow-up group cannot be refreshed (its empty criteria would match everyone)'
);
select throws_ok(
  format($$ select crm.update_segment(%L, 'x', '[{"field":"display_name","op":"contains","value":"F"}]'::jsonb) $$, :'seg_cap'),
  '22023', null, 'a follow-up group''s conditions cannot be changed'
);
select lives_ok(
  format($$ select crm.update_segment(%L, 'Capped people', '[]'::jsonb) $$, :'seg_cap'),
  'a follow-up group can be renamed'
);
select results_eq(
  format($$ select (select name from crm.segments where id = %1$L),
                   (select count(*)::int from crm.segment_members where segment_id = %1$L) $$, :'seg_cap'),
  $$ values ('Capped people'::text, 2) $$,
  'renaming kept the frozen members'
);

-- Estimates count the frozen members, not everyone ---------------------------------------------
select crm.create_campaign(
  :'org', 'Retry Capped', '910000000047', 'fu_offer', 'en', :'seg_cap',
  '[{"component":"body","index":1,"type":"fixed","value":"x"}]'::jsonb
) as retry_id \gset
select is(
  (select audience_count::int from crm.estimate_campaign_cost(:'retry_id')),
  2,
  'the cost estimate counts the group''s 2 members, not all 8 contacts'
);
select is(
  (select audience_count::int from crm.estimate_campaign_tier_headroom(:'retry_id')),
  2,
  'the tier headroom estimate counts the group''s 2 members too'
);

-- The 24h lock on scheduling --------------------------------------------------------------------
select crm.submit_campaign_for_approval(:'retry_id');
select tests.as_user('owner@test.local');
select crm.approve_campaign(:'retry_id');
select tests.as_user('marketing@test.local');

select coalesce(
  (select timezone from crm.organization_profiles where organization_id = :'org'), 'Asia/Kolkata'
) as tz \gset
select
  to_char((now() + interval '2 hours') at time zone :'tz', 'YYYY-MM-DD') as early_date,
  to_char((now() + interval '2 hours') at time zone :'tz', 'HH24:MI') as early_time,
  to_char((now() + interval '25 hours') at time zone :'tz', 'YYYY-MM-DD') as late_date,
  to_char((now() + interval '25 hours') at time zone :'tz', 'HH24:MI') as late_time
\gset

select throws_ok(
  format($$ select crm.schedule_campaign(%L, %L::date, %L) $$, :'retry_id', :'early_date', :'early_time'),
  '22023', null, 'scheduling a capped follow-up group before it unlocks is refused'
);
select lives_ok(
  format($$ select crm.schedule_campaign(%L, %L::date, %L) $$, :'retry_id', :'late_date', :'late_time'),
  'scheduling after it unlocks is allowed'
);

-- The launch backstop: due but still locked -> stays scheduled ---------------------------------
select tests.as_postgres();
update crm.campaigns set scheduled_at = now() - interval '1 minute' where id = :'retry_id';
select crm.sweep_campaign_fan_out();
select is(
  (select status from crm.campaigns where id = :'retry_id'),
  'scheduled',
  'a due campaign whose group is still locked is not launched'
);
select is(
  (select count(*)::int from crm.campaign_recipients where campaign_id = :'retry_id'),
  0,
  'and no audience snapshot was taken'
);

-- Unlocked: launches, and the 24h cooldown still skips F5 ---------------------------------------
update crm.segments set available_after = now() - interval '1 minute' where id = :'seg_cap';
select crm.sweep_campaign_fan_out();
select isnt(
  (select status from crm.campaigns where id = :'retry_id'),
  'scheduled',
  'once unlocked, the campaign launches'
);
select results_eq(
  format($$ select status, skip_reason from crm.campaign_recipients
            where campaign_id = %L and contact_id = %L $$, :'retry_id', :'c5'),
  $$ values ('skipped'::text, 'marketing_cap_cooldown'::text) $$,
  'F5 (131049 one hour ago) is skipped with reason marketing_cap_cooldown'
);
select is(
  (select status from crm.campaign_recipients where campaign_id = :'retry_id' and contact_id = :'c6'),
  'attempted',
  'F6 (no 131049 of its own in the last 24h) is sent'
);

-- The cooldown in other campaigns: marketing vs utility, 25h vs 1h -----------------------------
select tests.as_user('marketing@test.local');
select crm.create_campaign(
  :'org', 'Everyone Marketing', '910000000047', 'fu_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"fixed","value":"x"}]'::jsonb
) as mkt_id \gset
select crm.create_campaign(
  :'org', 'Everyone Utility', '910000000047', 'fu_update', 'en', :'seg',
  '[{"component":"body","index":1,"type":"fixed","value":"x"}]'::jsonb
) as util_id \gset
select crm.submit_campaign_for_approval(:'mkt_id');
select crm.submit_campaign_for_approval(:'util_id');
select tests.as_user('owner@test.local');
select crm.approve_campaign(:'mkt_id');
select crm.approve_campaign(:'util_id');
select tests.as_user('marketing@test.local');
select crm.schedule_campaign(:'mkt_id', (current_date + 365), '10:00');
select crm.schedule_campaign(:'util_id', (current_date + 365), '10:00');

select tests.as_postgres();
update crm.campaigns set scheduled_at = now() - interval '1 minute' where id in (:'mkt_id', :'util_id');
select crm.sweep_campaign_fan_out();

select is(
  (select skip_reason from crm.campaign_recipients where campaign_id = :'mkt_id' and contact_id = :'c5'),
  'marketing_cap_cooldown',
  'any marketing campaign skips F5, not only follow-up groups'
);
select is(
  (select status from crm.campaign_recipients where campaign_id = :'mkt_id' and contact_id = :'c8'),
  'attempted',
  'F8''s 131049 was 25h ago -- the cooldown is over, so it is sent'
);
select is(
  (select status from crm.campaign_recipients where campaign_id = :'mkt_id' and contact_id = :'c7'),
  'attempted',
  'F7''s 131026 failure is not a marketing cap -- not skipped'
);
select is(
  (select status from crm.campaign_recipients where campaign_id = :'util_id' and contact_id = :'c5'),
  'attempted',
  'a UTILITY campaign still reaches F5 (131049 only limits marketing messages)'
);
select is(
  (select count(*)::int from crm.campaign_recipients
   where campaign_id = :'util_id' and skip_reason = 'marketing_cap_cooldown'),
  0,
  'a UTILITY campaign never skips for the cooldown'
);

-- Auto-pause fix: the status-webhook error shape now trips the breaker -------------------------
select tests.as_user('marketing@test.local');
select crm.create_campaign(
  :'org', 'Webhook Limit', '910000000047', 'fu_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"fixed","value":"x"}]'::jsonb
) as wh_id \gset
select crm.create_campaign(
  :'org', 'Other Failures', '910000000047', 'fu_offer', 'en', :'seg',
  '[{"component":"body","index":1,"type":"fixed","value":"x"}]'::jsonb
) as other_id \gset

select tests.as_postgres();
update crm.campaigns set status = 'sending' where id in (:'wh_id', :'other_id');
select set_config('t.wh', :'wh_id', true);
select set_config('t.other', :'other_id', true);

do $$
declare
  v_org uuid := current_setting('t.org')::uuid;
  r record;
  v_msg uuid;
begin
  -- Five recipients each, one message per recipient in its own conversation.
  for r in
    select c.id as contact_id, conv.id as conv_id, conv.address, row_number() over (order by c.display_name) as n
    from crm.contacts c
    join crm.contact_addresses ca on ca.contact_id = c.id and ca.organization_id = c.organization_id
    join public.conversations conv
      on conv.organization_id = c.organization_id and conv.address = ca.address
    where c.organization_id = v_org and c.display_name in ('F1', 'F2', 'F3', 'F4', 'F7')
  loop
    insert into public.messages (organization_id, conversation_id, service, organization_address,
      conversation_address, content, status)
    values (v_org, r.conv_id, 'whatsapp', '910000000047', r.address,
      '{"version":"1","type":"data","kind":"template","data":{}}'::jsonb,
      jsonb_build_object('failed', now(), 'errors',
        '[{"code":131049,"title":"healthy ecosystem","message":"x","error_data":{"details":""}}]'::jsonb))
    returning id into v_msg;
    insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status, message_id)
    values (current_setting('t.wh')::uuid, v_org, r.contact_id, 'attempted', v_msg);

    insert into public.messages (organization_id, conversation_id, service, organization_address,
      conversation_address, content, status)
    values (v_org, r.conv_id, 'whatsapp', '910000000047', r.address,
      '{"version":"1","type":"data","kind":"template","data":{}}'::jsonb,
      jsonb_build_object('failed', now(), 'errors', '[{"code":131026,"title":"undeliverable"}]'::jsonb))
    returning id into v_msg;
    insert into crm.campaign_recipients (campaign_id, organization_id, contact_id, status, message_id)
    values (current_setting('t.other')::uuid, v_org, r.contact_id, 'attempted', v_msg);
  end loop;
end;
$$;

select crm.sweep_campaign_fan_out();
select is(
  (select status from crm.campaigns where id = :'wh_id'),
  'paused',
  '5 webhook-shaped 131049 failures ({code} only, no category) now auto-pause the campaign'
);
select ok(
  exists(
    select 1 from crm.audit_log
    where organization_id = :'org' and action = 'campaign.auto_paused'
      and target_id = :'wh_id' and details->>'reason' = 'marketing_limit'
  ),
  'the auto-pause is audited with reason marketing_limit'
);
select isnt(
  (select status from crm.campaigns where id = :'other_id'),
  'paused',
  '5 failures with an unrelated code (131026) do not pause'
);

select * from finish();
rollback;
