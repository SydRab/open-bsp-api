alter table "crm"."notifications" drop constraint "notifications_kind_check";

alter table "crm"."notifications" add constraint "notifications_kind_check" CHECK ((kind = ANY (ARRAY['lead_sla_breached'::text, 'lead_escalated_to_manager'::text, 'lead_auto_reassigned'::text, 'task_due'::text, 'trial_booked'::text, 'lead_assigned'::text, 'template_category_flagged'::text]))) not valid;

alter table "crm"."notifications" validate constraint "notifications_kind_check";

set check_function_bodies = off;

CREATE OR REPLACE FUNCTION crm.alert_template_category_flagged(p_organization_id uuid, p_template_name text, p_language text, p_reason text, p_details jsonb DEFAULT '{}'::jsonb)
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
$function$
;

-- db diff doesn't derive privilege changes for a brand-new function --
-- same known gap as every prior migration this project has added one in.
-- service_role only, deliberately -- called directly by edge functions
-- (whatsapp-management, the webhook processor), never a member action,
-- same "no grant needed beyond the blanket service_role baseline" shape
-- as crm.record_consent_event/crm.try_consume_send_token.
revoke execute on function crm.alert_template_category_flagged(uuid, text, text, text, jsonb) from public;
grant execute on function crm.alert_template_category_flagged(uuid, text, text, text, jsonb) to service_role;

