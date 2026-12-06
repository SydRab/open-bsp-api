-- [crm] P4-07: alerting half of the template category rules (the
-- pre-submission heuristic block itself lives in
-- _shared/template_category_rules.ts, called from whatsapp-management's
-- createTemplate/editTemplate before Meta ever sees the request). This
-- function is the one alert path shared by every trigger that can surface
-- a miscategorized template AFTER the fact, when nobody is looking at the
-- editor screen to see an inline error:
--   - Meta assigned a different category than the tenant submitted, even
--     at creation time (allow_category_change) -- p_reason =
--     'meta_reclassified'.
--   - Meta reclassifies an already-approved template later (the
--     message_template_status_update webhook's own message_template_category
--     field, compared against what we had stored) -- same p_reason.
--   - crm.list_campaign_dead_letters' sibling idea applied here: a routine
--     sync run re-scans an already-synced template (one that predates this
--     check, or was created outside our own editor) and the heuristic
--     itself flags it -- p_reason = 'heuristic_match'.
-- Every case alerts every owner/admin, same multi-recipient shape
-- crm.sweep_speed_to_lead_escalation's own manager-notification loop
-- already established, over the same WhatsApp-first path (CLAUDE.md
-- non-negotiable) -- reusing the existing generic 'internal_lead_alert'
-- template (P3-12, "generic enough to cover all four notification kinds")
-- rather than seeding a new one for a 5th.
alter table crm.notifications drop constraint notifications_kind_check;
alter table crm.notifications
add constraint notifications_kind_check
check (kind in (
  'lead_sla_breached', 'lead_escalated_to_manager', 'lead_auto_reassigned',
  'task_due',
  'trial_booked',
  'lead_assigned',
  -- [crm] P4-07
  'template_category_flagged'
));

create function crm.alert_template_category_flagged(
  p_organization_id uuid,
  p_template_name text,
  p_language text,
  p_reason text,
  p_details jsonb default '{}'::jsonb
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
  v_body := case p_reason
    when 'meta_reclassified' then format(
      'WhatsApp template "%s" (%s) was recategorized by Meta: %s -> %s. Review it under Settings > Templates.',
      p_template_name, p_language,
      p_details->>'declared_category', p_details->>'assigned_category'
    )
    when 'heuristic_match' then format(
      'WhatsApp template "%s" (%s) is declared %s but reads as marketing (matched "%s"). Review it under Settings > Templates.',
      p_template_name, p_language,
      p_details->>'declared_category', p_details->>'matched_phrase'
    )
    else format('WhatsApp template "%s" (%s) was flagged for its category.', p_template_name, p_language)
  end;

  for v_owner_id in
    select id from public.agents
    where organization_id = p_organization_id and role in ('owner', 'admin')
  loop
    perform crm._create_notification(
      p_organization_id, v_owner_id, 'template_category_flagged',
      'Template category flagged', v_body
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
    p_organization_id, 'template.category_flagged', 'template', p_template_name,
    p_details || jsonb_build_object(
      'reason', p_reason, 'language', p_language,
      'owners_notified', v_owners_notified, 'owners_notified_via_whatsapp', v_owners_via_whatsapp
    )
  );
end;
$$;
