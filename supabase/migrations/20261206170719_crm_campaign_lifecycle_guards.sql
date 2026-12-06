set check_function_bodies = off;

CREATE OR REPLACE FUNCTION crm.delete_campaign(p_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_organization_id uuid;
  v_status text;
begin
  select organization_id, status into v_organization_id, v_status
  from crm.campaigns where id = p_campaign_id;
  if v_organization_id is null then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_organization_id, 'broadcasts.create');

  -- [crm] P4-06: a sending/paused campaign already has real messages in
  -- flight -- cancel_campaign first (it withdraws what it still can and
  -- leaves an audit trail); deleting outright would just make its
  -- remaining queued recipients vanish with no record of why.
  if v_status in ('sending', 'paused') then
    raise exception 'cancel a % campaign before deleting it', v_status using errcode = '22023';
  end if;

  delete from crm.campaigns where id = p_campaign_id;

  perform crm.write_audit(
    v_organization_id, 'campaign.deleted', 'campaign', p_campaign_id::text, '{}'::jsonb
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.update_campaign(p_campaign_id uuid, p_name text, p_segment_id uuid, p_variable_mapping jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign crm.campaigns;
  v_components jsonb;
  v_segment_org uuid;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_campaign.organization_id, 'broadcasts.create');

  -- [crm] P4-06: once the send engine has snapshotted a campaign's
  -- audience (status moved past 'scheduled'), its content is locked in --
  -- there is no sensible "edit" left once recipients may already have
  -- been attempted. Edit the un-launched copy, or build a new campaign.
  if v_campaign.status not in ('draft', 'scheduled') then
    raise exception 'a % campaign cannot be edited', v_campaign.status using errcode = '22023';
  end if;

  select organization_id into v_segment_org from crm.segments where id = p_segment_id;
  if v_segment_org is distinct from v_campaign.organization_id then
    raise exception 'segment not found' using errcode = 'P0002';
  end if;

  select components into v_components
  from crm.templates
  where organization_id = v_campaign.organization_id
    and organization_address = v_campaign.organization_address
    and name = v_campaign.template_name
    and language = v_campaign.template_language;

  perform crm._validate_campaign_variable_mapping(v_campaign.organization_id, v_components, p_variable_mapping);

  -- [crm] P4-05: an edit invalidates whatever review state the campaign
  -- was in -- a reviewer should never approve/reject content that then
  -- silently changes underneath them. Un-schedules too (scheduling itself
  -- requires 'approved', so losing approval must also drop the schedule).
  update crm.campaigns
  set name = trim(p_name), segment_id = p_segment_id, variable_mapping = p_variable_mapping,
    approval_status = 'draft', approved_by = null, approved_at = null, rejection_reason = null,
    status = 'draft', scheduled_at = null
  where id = p_campaign_id;

  perform crm.write_audit(
    v_campaign.organization_id, 'campaign.updated', 'campaign', p_campaign_id::text,
    jsonb_build_object('name', trim(p_name))
  );
end;
$function$
;


