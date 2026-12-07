alter table "crm"."notifications" drop constraint "notifications_kind_check";

alter table "crm"."notifications" add constraint "notifications_kind_check" CHECK ((kind = ANY (ARRAY['lead_sla_breached'::text, 'lead_escalated_to_manager'::text, 'lead_auto_reassigned'::text, 'task_due'::text, 'trial_booked'::text, 'lead_assigned'::text, 'template_category_flagged'::text, 'number_health_degraded'::text]))) not valid;

alter table "crm"."notifications" validate constraint "notifications_kind_check";

set check_function_bodies = off;

CREATE OR REPLACE FUNCTION crm.alert_number_health_degraded(p_organization_id uuid, p_address text, p_issue text, p_current text, p_previous text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
