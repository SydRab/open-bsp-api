-- [crm] P3-05b: a new, narrow permission for the Settings -> Teams &
-- routing page -- not 'members.manage' or 'organization.manage'. Granted
-- to Owner, Admin and the Sales Manager preset role only, so a Sales
-- Manager can run their own team (create/rename/delete teams, add/remove
-- members, set weight/availability/manager, write routing rules, set
-- team working hours) without being able to invite/remove members,
-- change roles, or touch org-wide settings, billing, or WhatsApp number
-- connections.
--
-- Data only (DML, hand-written per api/api/CLAUDE.md -- db diff emits
-- schema DDL only), following the pattern already documented at the top
-- of 20261020180500_crm_permission_catalog.sql.

insert into crm.permissions (key, category, description, min_tier, sort_order) values
  ('teams.manage', 'team', 'Create sales teams, manage membership, weights, availability and routing rules', 'member', 25);

-- Template for orgs created from now on. crm.preset_role_permissions is a
-- static snapshot table, not a live rule -- Admin's original "all
-- permissions except organization.delete/api_keys.manage/webhooks.manage"
-- row was a one-time INSERT ... SELECT at seed time, so it does NOT pick
-- up a permission added later on its own (verified by reading crm.
-- create_preset_roles, 10-11_lifecycle.sql: non-owner roles are copied
-- from this exact table). Admin needs its own explicit row here. Owner is
-- the one role that's genuinely dynamic -- create_preset_roles grants it
-- every row currently in crm.permissions, so it needs no row in this
-- table at all.
insert into crm.preset_role_permissions (role_key, permission) values
  ('admin', 'teams.manage'),
  ('sales_manager', 'teams.manage');

-- Backfill existing orgs: crm.role_permissions rows were materialized at
-- org-creation time from the preset template above and won't pick up a
-- permission added after the fact on their own.
insert into crm.role_permissions (organization_id, role_id, permission)
select organization_id, id, 'teams.manage' from crm.roles where key in ('owner', 'admin', 'sales_manager')
on conflict do nothing;

-- Lets a Sales Manager actually set their team's working hours through
-- crm.set_setting: crm.setting_target checks this same edit_permission
-- column for scope = 'team' as for 'tenant' (10-15_settings.sql). The
-- three tenant-wide assignment settings (auto_assign/capacity_cap/
-- reassign_timeout_hours) are untouched -- those stay organization.manage,
-- deliberately: org-wide defaults are not this feature's job.
update crm.setting_definitions set edit_permission = 'teams.manage'
where key = 'assignment.working_hours';
