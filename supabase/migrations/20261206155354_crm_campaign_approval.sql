alter table "crm"."campaigns" add column "approval_status" text not null default 'draft'::text;

alter table "crm"."campaigns" add column "approved_at" timestamp with time zone;

alter table "crm"."campaigns" add column "approved_by" uuid;

alter table "crm"."campaigns" add column "rejection_reason" text;

alter table "crm"."campaigns" add constraint "campaigns_approval_status_check" CHECK ((approval_status = ANY (ARRAY['draft'::text, 'pending'::text, 'approved'::text, 'rejected'::text]))) not valid;

alter table "crm"."campaigns" validate constraint "campaigns_approval_status_check";

alter table "crm"."campaigns" add constraint "campaigns_approved_by_fkey" FOREIGN KEY (approved_by) REFERENCES public.agents(id) not valid;

alter table "crm"."campaigns" validate constraint "campaigns_approved_by_fkey";

set check_function_bodies = off;

CREATE OR REPLACE FUNCTION crm.approve_campaign(p_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign crm.campaigns;
  v_user_id uuid := auth.uid();
  v_agent_id uuid;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_campaign.organization_id, 'broadcasts.approve');

  if v_campaign.approval_status <> 'pending' then
    raise exception 'only a campaign pending approval can be approved' using errcode = '22023';
  end if;

  select a.id into v_agent_id from public.agents a
  where a.organization_id = v_campaign.organization_id and a.user_id = v_user_id;

  update crm.campaigns
  set approval_status = 'approved', approved_by = v_agent_id, approved_at = now(), rejection_reason = null
  where id = p_campaign_id;

  perform crm.write_audit(
    v_campaign.organization_id, 'campaign.approved', 'campaign', p_campaign_id::text, '{}'::jsonb
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.reject_campaign(p_campaign_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign crm.campaigns;
  v_user_id uuid := auth.uid();
  v_agent_id uuid;
begin
  select * into v_campaign from crm.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_campaign.organization_id, 'broadcasts.approve');

  if v_campaign.approval_status <> 'pending' then
    raise exception 'only a campaign pending approval can be rejected' using errcode = '22023';
  end if;

  if length(trim(coalesce(p_reason, ''))) = 0 then
    raise exception 'a reason is required to reject a campaign' using errcode = '22023';
  end if;

  select a.id into v_agent_id from public.agents a
  where a.organization_id = v_campaign.organization_id and a.user_id = v_user_id;

  update crm.campaigns
  set approval_status = 'rejected', approved_by = v_agent_id, approved_at = now(),
    rejection_reason = trim(p_reason)
  where id = p_campaign_id;

  perform crm.write_audit(
    v_campaign.organization_id, 'campaign.rejected', 'campaign', p_campaign_id::text,
    jsonb_build_object('reason', trim(p_reason))
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.submit_campaign_for_approval(p_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_organization_id uuid;
begin
  select organization_id into v_organization_id from crm.campaigns where id = p_campaign_id;
  if v_organization_id is null then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_organization_id, 'broadcasts.create');

  update crm.campaigns
  set approval_status = 'pending', approved_by = null, approved_at = null, rejection_reason = null
  where id = p_campaign_id;

  perform crm.write_audit(
    v_organization_id, 'campaign.submitted_for_approval', 'campaign', p_campaign_id::text, '{}'::jsonb
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION crm.schedule_campaign(p_campaign_id uuid, p_local_date date, p_local_time text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_organization_id uuid;
  v_tz text;
  v_scheduled_at timestamp with time zone;
begin
  select organization_id into v_organization_id from crm.campaigns where id = p_campaign_id;
  if v_organization_id is null then
    raise exception 'campaign not found' using errcode = 'P0002';
  end if;

  perform crm.require_permission(v_organization_id, 'broadcasts.create');

  -- [crm] P4-05: scheduling is the last step before a real send could ever
  -- fire (once P4-06 exists) -- never allowed on unreviewed content.
  if (select approval_status from crm.campaigns where id = p_campaign_id) <> 'approved' then
    raise exception 'a campaign must be approved before it can be scheduled' using errcode = '22023';
  end if;

  select coalesce(timezone, 'Asia/Kolkata') into v_tz
  from crm.organization_profiles where organization_id = v_organization_id;

  v_scheduled_at := (p_local_date::text || ' ' || p_local_time)::timestamp at time zone v_tz;

  if v_scheduled_at <= now() then
    raise exception 'scheduled time must be in the future' using errcode = '22023';
  end if;

  update crm.campaigns
  set status = 'scheduled', scheduled_at = v_scheduled_at
  where id = p_campaign_id;

  perform crm.write_audit(
    v_organization_id, 'campaign.scheduled', 'campaign', p_campaign_id::text,
    jsonb_build_object('scheduled_at', v_scheduled_at)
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

-- db diff doesn't derive privilege changes for a brand-new function --
-- same known gap as every prior migration this project has added one in
-- (most recently crm.campaigns' own migration, P4-04).
revoke execute on function crm.submit_campaign_for_approval(uuid) from public;
grant execute on function crm.submit_campaign_for_approval(uuid) to authenticated;

revoke execute on function crm.approve_campaign(uuid) from public;
grant execute on function crm.approve_campaign(uuid) to authenticated;

revoke execute on function crm.reject_campaign(uuid, text) from public;
grant execute on function crm.reject_campaign(uuid, text) to authenticated;
