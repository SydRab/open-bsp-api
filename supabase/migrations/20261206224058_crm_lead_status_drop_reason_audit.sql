set check_function_bodies = off;

CREATE OR REPLACE FUNCTION crm.set_lead_status(p_lead_id uuid, p_status text, p_drop_reason_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_lead crm.leads;
begin
  select * into v_lead from crm.leads where id = p_lead_id;

  if not found then
    raise exception 'lead not found' using errcode = '22023';
  end if;

  perform crm.require_permission(v_lead.organization_id, 'deals.edit');

  if v_lead.status = 'converted' and p_status <> 'converted' then
    raise exception 'a converted lead cannot change status' using errcode = '22023';
  end if;

  if p_status = 'dropped' then
    if p_drop_reason_id is null then
      raise exception 'a drop reason is required' using errcode = '22023';
    end if;
    if not exists (
      select 1 from crm.lead_drop_reasons
      where id = p_drop_reason_id and organization_id = v_lead.organization_id
    ) then
      raise exception 'drop reason not found' using errcode = '22023';
    end if;
  end if;

  update crm.leads
  set
    status = p_status,
    drop_reason_id = case when p_status = 'dropped' then p_drop_reason_id else null end
  where id = p_lead_id;

  perform crm.write_audit(
    v_lead.organization_id, 'lead.status_changed', 'lead', p_lead_id::text,
    jsonb_build_object(
      'from_status', v_lead.status, 'to_status', p_status,
      -- [crm] so the lead history timeline (crm.get_lead_history) can show
      -- which reason was picked, not just that the lead was dropped.
      'drop_reason_id', case when p_status = 'dropped' then p_drop_reason_id else null end
    )
  );
end;
$function$
;


