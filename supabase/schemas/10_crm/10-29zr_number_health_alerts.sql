-- [crm] P2-10 follow-up (found 2026-12-07, during the SYSTEM_BLUEPRINT_AND_
-- GUIDE.md "number health" doc pass): "alerts to owners" was never actually
-- built. whatsapp-management/number_health.ts (quality-rating poller) and
-- _shared/whatsapp_webhook_processing.ts (phone_number_quality_update's
-- messaging-limit branch) both detect a real degradation but only wrote a
-- `public.logs` warning row -- nothing reads that table to notify anyone, so
-- an owner only ever learns of it by happening to open the connection page
-- and seeing the passive RED/YELLOW banner. CLAUDE.md's WhatsApp-first rule
-- applies here same as it did to P3-06/P3-12, and P4-07 already generalized
-- the exact shape this needs (alert_template_category_flagged's "every
-- owner/admin, in-app + WhatsApp" loop) -- this mirrors it rather than
-- reusing it directly, since the message content is specific to a number,
-- not a template.
alter table crm.notifications drop constraint notifications_kind_check;
alter table crm.notifications
add constraint notifications_kind_check
check (kind in (
  'lead_sla_breached', 'lead_escalated_to_manager', 'lead_auto_reassigned',
  'task_due',
  'trial_booked',
  'lead_assigned',
  'template_category_flagged',
  -- [crm] P2-10 follow-up
  'number_health_degraded'
));

-- p_issue is 'quality_rating' or 'messaging_limit' -- the two signals
-- number_health.ts/isQualityDegraded and whatsapp_webhook_processing.ts/
-- isLimitDowngraded already detect; p_previous/p_current are the raw
-- Meta values (e.g. 'GREEN'/'YELLOW', 'TIER_2K'/'TIER_250'), already
-- human-readable enough without a lookup table.
create function crm.alert_number_health_degraded(
  p_organization_id uuid,
  p_address text,
  p_issue text,
  p_current text,
  p_previous text default null
) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_owner_id uuid;
  v_owners_notified int := 0;
  v_owners_via_whatsapp int := 0;
  v_message_id uuid;
  v_body text;
begin
  v_body := case p_issue
    when 'quality_rating' then format(
      'WhatsApp number %s quality dropped from %s to %s. Meta may limit or restrict sending if it doesn''t improve.',
      p_address, coalesce(p_previous, 'unknown'), p_current
    )
    when 'messaging_limit' then format(
      'WhatsApp number %s messaging limit was downgraded from %s to %s.',
      p_address, coalesce(p_previous, 'unknown'), p_current
    )
    else format('WhatsApp number %s health changed: %s -> %s.', p_address, p_previous, p_current)
  end;

  for v_owner_id in
    select id from public.agents
    where organization_id = p_organization_id and role in ('owner', 'admin')
  loop
    perform crm._create_notification(
      p_organization_id, v_owner_id, 'number_health_degraded',
      'WhatsApp number health alert', v_body
    );

    v_message_id := crm._send_internal_whatsapp_alert(
      p_organization_id, v_owner_id, 'internal_lead_alert', v_body
    );

    v_owners_notified := v_owners_notified + 1;
    if v_message_id is not null then
      v_owners_via_whatsapp := v_owners_via_whatsapp + 1;
    end if;
  end loop;

  perform crm.write_audit(
    p_organization_id, 'number.health_degraded', 'organization_address', p_address,
    jsonb_build_object(
      'issue', p_issue, 'previous', p_previous, 'current', p_current,
      'owners_notified', v_owners_notified, 'owners_notified_via_whatsapp', v_owners_via_whatsapp
    )
  );
end;
$$;
