set check_function_bodies = off;

CREATE OR REPLACE FUNCTION crm.list_campaign_dead_letters(p_campaign_id uuid)
 RETURNS TABLE(contact_id uuid, display_name text, status text, skip_reason text, error_category text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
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

  return query
  select
    cr.contact_id,
    c.display_name,
    cr.status,
    cr.skip_reason,
    m.status -> 'errors' -> 0 ->> 'category'
  from crm.campaign_recipients cr
  join crm.contacts c on c.id = cr.contact_id
  left join public.messages m on m.id = cr.message_id
  where cr.campaign_id = p_campaign_id
    and (cr.status = 'skipped' or (cr.status = 'attempted' and (m.status ->> 'failed') is not null))
  order by cr.updated_at desc;
end;
$function$
;

-- db diff doesn't derive privilege changes for a brand-new function --
-- same known gap as every prior migration this project has added one in.
revoke execute on function crm.list_campaign_dead_letters(uuid) from public;
grant execute on function crm.list_campaign_dead_letters(uuid) to authenticated;

