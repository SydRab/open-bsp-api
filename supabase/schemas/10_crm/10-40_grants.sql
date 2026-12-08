-- Privileges. Last but one in 10_crm because `on all … in schema` only
-- covers objects that already exist.
--
-- Tables: API roles read (rows narrowed by 10-30) and update only the
-- columns a plain policy can safely govern. All other writes go through the
-- SECURITY DEFINER functions.
grant select on all tables in schema crm to anon, authenticated;
grant all on all tables in schema crm to service_role;

-- Profile (P1-01) and business details (P1-07).
grant update (
  slug, timezone, locale,
  legal_name, address, support_email, support_phone, website, registrations
) on crm.organization_profiles to authenticated;
grant update (value) on crm.organization_pack_items to authenticated;

-- Functions: Postgres grants EXECUTE to PUBLIC by default, which would put
-- every function behind /rest/v1/rpc for anyone (see 06-40 for the same
-- reasoning on billing). Revoke, then grant back what each caller needs.
revoke execute on all functions in schema crm from public;
grant execute on all functions in schema crm to service_role;

-- Used inside RLS policies and by the UI.
grant execute on function crm.get_permitted_orgs(text) to anon, authenticated;
grant execute on function crm.has_permission(uuid, text) to anon, authenticated;
grant execute on function crm.needs_mfa_step_up(uuid) to authenticated;
grant execute on function crm.get_hidden_addresses() to anon, authenticated;
grant execute on function crm.tier_rank(public.role) to anon, authenticated;
grant execute on function crm.my_permissions(uuid) to authenticated;
grant execute on function crm.get_my_organization_statuses() to authenticated;
-- [crm] P3-07a: crm.leads' own lead_scope RLS policy (10-30) calls both of
-- these directly, not from inside another SECURITY DEFINER function --
-- RLS evaluates `using` as the querying role itself, so the role actually
-- running the query needs its own EXECUTE grant on anything the policy
-- calls, same reasoning as get_permitted_orgs/has_permission above.
grant execute on function crm.resolve_lead_scope(uuid) to anon, authenticated;
grant execute on function crm.caller_agent(uuid) to anon, authenticated;

-- Member actions. Each checks its own permission.
grant execute on function crm.request_organization_deletion(uuid) to authenticated;
grant execute on function crm.cancel_organization_deletion(uuid) to authenticated;
grant execute on function crm.set_require_mfa_for_admins(uuid, boolean) to authenticated;
grant execute on function crm.invite_member(uuid, text, text) to authenticated;
grant execute on function crm.revoke_invitation(uuid) to authenticated;
grant execute on function crm.get_my_invitation_roles() to authenticated;
grant execute on function crm.set_member_role(uuid, text) to authenticated;
grant execute on function crm.deactivate_member(uuid) to authenticated;
grant execute on function crm.set_member_lead_scope(uuid, text) to authenticated;
grant execute on function crm.set_member_permission_override(uuid, text, boolean) to authenticated;
grant execute on function crm.set_member_address_access(uuid, public.service, text, boolean) to authenticated;
grant execute on function crm.set_role_permission(uuid, text, boolean) to authenticated;
grant execute on function crm.reset_role_permissions(uuid) to authenticated;
grant execute on function crm.upgrade_organization_pack(uuid, int) to authenticated;
grant execute on function crm.reset_pack_item(uuid) to authenticated;

-- Platform only (service_role): suspend_organization, reactivate_organization,
-- purge_organizations, apply_pack, create_preset_roles, generate_slug.

-- Audit log (P1-08): read-only for every API role, and only signed-in members
-- (through the policy in 10-30) and the platform. Nobody writes but
-- crm.write_audit, which runs as the owner.
revoke all on crm.audit_log from anon, authenticated, service_role;
grant select on crm.audit_log to authenticated, service_role;

grant execute on function crm.get_audit_log(uuid, bigint, int, text, uuid, timestamp with time zone, timestamp with time zone) to authenticated;
-- crm.write_audit: service_role only (edge functions), via the grant above.

-- Settings and teams (P1-04). Tables are read-only (select, from the grant
-- above); writes go through these functions, each checking its permission.
grant execute on function crm.get_setting(uuid, text, uuid) to anon, authenticated;
grant execute on function crm.get_settings(uuid) to anon, authenticated;
grant execute on function crm.set_setting(uuid, text, jsonb, text, uuid) to authenticated;
grant execute on function crm.reset_setting(uuid, text, text, uuid) to authenticated;
grant execute on function crm.create_team(uuid, text) to authenticated;
grant execute on function crm.rename_team(uuid, text) to authenticated;
grant execute on function crm.delete_team(uuid) to authenticated;
grant execute on function crm.set_team_member(uuid, uuid, boolean) to authenticated;
-- Internal (service_role only): resolve_setting, setting_target,
-- assert_can_read_settings, validate_setting_value.

-- Tags (P2-09b).
grant execute on function crm.create_tag(uuid, text) to authenticated;
grant execute on function crm.rename_tag(uuid, text) to authenticated;
grant execute on function crm.set_tag_color(uuid, text) to authenticated;
grant execute on function crm.delete_tag(uuid) to authenticated;
grant execute on function crm.set_conversation_tag(uuid, uuid, boolean) to authenticated;

-- Assignments (P2-09c).
grant execute on function crm.assign_conversation(uuid, uuid) to authenticated;
grant execute on function crm.unassign_conversation(uuid) to authenticated;

-- Canned replies (P2-09e).
grant execute on function crm.create_canned_reply(uuid, text, text) to authenticated;
grant execute on function crm.update_canned_reply(uuid, text, text) to authenticated;
grant execute on function crm.delete_canned_reply(uuid) to authenticated;

-- Lead model (P3-02). seed_lead_catalogs: platform only (service_role, via
-- the blanket grant above) -- called from the org-creation trigger.
grant execute on function crm.create_lead_stage(uuid, text) to authenticated;
grant execute on function crm.update_lead_stage(uuid, text, int) to authenticated;
grant execute on function crm.delete_lead_stage(uuid) to authenticated;
grant execute on function crm.create_lead_quality(uuid, text) to authenticated;
grant execute on function crm.update_lead_quality(uuid, text, int) to authenticated;
grant execute on function crm.delete_lead_quality(uuid) to authenticated;
grant execute on function crm.create_lead_drop_reason(uuid, text) to authenticated;
grant execute on function crm.update_lead_drop_reason(uuid, text, int) to authenticated;
grant execute on function crm.delete_lead_drop_reason(uuid) to authenticated;
grant execute on function crm.find_or_create_lead(uuid, uuid, text) to authenticated;
grant execute on function crm.set_lead_stage(uuid, uuid) to authenticated;
grant execute on function crm.set_lead_quality(uuid, uuid) to authenticated;
grant execute on function crm.set_lead_deal_value(uuid, numeric) to authenticated;
grant execute on function crm.set_lead_status(uuid, text, uuid) to authenticated;
-- [crm] P3-07b.
grant execute on function crm.set_lead_fields(uuid, jsonb) to authenticated;
grant execute on function crm.set_stage_required_fields(uuid, uuid[]) to authenticated;
grant execute on function crm.bulk_set_lead_stage(uuid[], uuid) to authenticated;
-- [crm] P3-07c.
grant execute on function crm.get_lead_history(uuid) to authenticated;
-- [crm] P3-07d.
grant execute on function crm.create_task(uuid, text, timestamp with time zone, uuid) to authenticated;
grant execute on function crm.update_task(uuid, text, timestamp with time zone, uuid) to authenticated;
grant execute on function crm.complete_task(uuid, boolean) to authenticated;
grant execute on function crm.delete_task(uuid) to authenticated;
grant execute on function crm.set_my_whatsapp_address(uuid, text) to authenticated;
-- Called directly from crm.tasks' own RLS policy (10-30) -- same reasoning
-- as crm.resolve_lead_scope/caller_agent (P3-07a).
grant execute on function crm._lead_visible_to_caller(uuid) to anon, authenticated;
-- [crm] P3-07e.
grant execute on function crm.create_lead_note(uuid, text) to authenticated;
grant execute on function crm.update_lead_note(uuid, text) to authenticated;
grant execute on function crm.delete_lead_note(uuid) to authenticated;
-- [crm] P3-08.
grant execute on function crm.list_upcoming_trial_slots(uuid) to authenticated;
grant execute on function crm.reschedule_trial_booking(uuid, timestamp with time zone) to authenticated;
grant execute on function crm.cancel_trial_booking(uuid) to authenticated;
-- [crm] P3-09.
grant execute on function crm.set_event_mapping(uuid, text, text, text) to authenticated;
grant execute on function crm.delete_event_mapping(uuid) to authenticated;
grant execute on function crm.replay_outbox_event(uuid) to authenticated;
-- [crm] P3-10a.
grant execute on function crm.report_status_funnel(uuid, timestamp with time zone, timestamp with time zone) to authenticated;
grant execute on function crm.report_source_performance(uuid, timestamp with time zone, timestamp with time zone) to authenticated;
-- [crm] P3-10b.
grant execute on function crm.report_response_times(uuid, timestamp with time zone, timestamp with time zone) to authenticated;
grant execute on function crm.report_rep_leaderboard(uuid, timestamp with time zone, timestamp with time zone) to authenticated;
-- [crm] P3-11b.
grant execute on function crm.set_contact_tag(uuid, uuid, boolean) to authenticated;
grant execute on function crm.export_contacts(uuid, timestamp with time zone, timestamp with time zone) to authenticated;

-- Qualification engine (P3-04). The engine itself (crm.z_run_qualification_
-- engine and the internal functions it calls) is trigger/system-only, no
-- grant needed beyond the blanket service_role baseline above. Only the
-- scoring catalog's own CRUD is member-callable.
grant execute on function crm.set_qualification_question_score(uuid, text, text, int) to authenticated;
grant execute on function crm.delete_qualification_question_score(uuid) to authenticated;
grant execute on function crm.set_score_threshold(uuid, int, uuid, text) to authenticated;
grant execute on function crm.delete_score_threshold(uuid) to authenticated;

-- Assignment engine (P3-05). The engine itself (crm.z_assign_on_qualified,
-- crm.sweep_lead_reassignment and the internal functions they call) is
-- trigger/system-only, no grant needed beyond the blanket service_role
-- baseline above. Rule CRUD and manual assign/unassign are member-callable.
grant execute on function crm.set_team_member_weight(uuid, uuid, int) to authenticated;
grant execute on function crm.set_assignment_rule(uuid, uuid, text, text, text, int) to authenticated;
grant execute on function crm.update_assignment_rule(uuid, uuid, text, text, text, int, boolean) to authenticated;
grant execute on function crm.delete_assignment_rule(uuid) to authenticated;
grant execute on function crm.assign_lead(uuid, uuid) to authenticated;
grant execute on function crm.unassign_lead(uuid) to authenticated;

-- P3-05b: team manager/availability are member-callable; crm.
-- _ensure_default_team is internal (called only from crm._ensure_
-- assignment/crm.ensure_default_team), no grant.
grant execute on function crm.set_team_manager(uuid, uuid) to authenticated;
grant execute on function crm.set_team_member_availability(uuid, uuid, boolean) to authenticated;
grant execute on function crm.ensure_default_team(uuid) to authenticated;

-- Speed-to-lead (P3-06). The engine itself (crm.z_set_response_deadline,
-- crm.z_record_first_response, crm.sweep_speed_to_lead_escalation and the
-- internal functions they call) is trigger/system-only, no grant needed
-- beyond the blanket service_role baseline above. Only marking a
-- notification read is member-callable.
grant execute on function crm.mark_notification_read(uuid) to authenticated;
grant execute on function crm.mark_all_notifications_read(uuid) to authenticated;

-- Internal WhatsApp alerts (P3-12, 10-29zk) -- crm._send_internal_whatsapp_alert
-- and crm.z_notify_on_assignment are trigger/sweep-only callers, same
-- "no grant needed beyond the blanket service_role baseline" shape as the
-- speed-to-lead engine above.

-- Template category rules (P4-07, 10-29zp) -- crm.alert_template_category_flagged
-- is called directly by edge functions (whatsapp-management, the webhook
-- processor), always as service_role, never a member action -- same "no
-- grant needed beyond the blanket service_role baseline" shape as
-- crm.record_consent_event/crm.try_consume_send_token above, which are
-- edge-function-only callers too despite not being `_`-prefixed.

-- Link tracker (P4-10, 10-29zq). crm.record_link_click is edge-function-only
-- (crm-link-redirect, service_role, no user session) -- same "no grant
-- needed beyond the blanket service_role baseline" shape as
-- alert_template_category_flagged above. _generate_short_token/
-- _create_tracked_link/_link_tracker_url are only ever reached from inside
-- an already-SECURITY DEFINER caller (sweep_campaign_fan_out,
-- send_test_campaign_message), same "no grant needed, inherits the
-- definer's privilege" shape as every other `_`-prefixed helper in 10-29zo.
-- get_link_click_stats is the one member-callable read.
grant execute on function crm.get_link_click_stats(uuid) to authenticated;

-- Number health alerts (P2-10 follow-up, 10-29zr).
-- crm.alert_number_health_degraded is called directly by edge functions
-- (whatsapp-management's quality poller, the webhook processor's
-- messaging-limit branch), always as service_role, never a member action --
-- same "no grant needed beyond the blanket service_role baseline" shape as
-- alert_template_category_flagged above.

-- Disclaimers (P1-07). render_with_disclaimer is what senders call (edge
-- functions as service_role; also members and keys, for previews).
grant execute on function crm.get_disclaimers(uuid) to anon, authenticated;
grant execute on function crm.set_disclaimer(uuid, text, text, text) to authenticated;
grant execute on function crm.render_with_disclaimer(uuid, text, text, text) to anon, authenticated;
-- Internal: current_disclaimer, disclaimer_text_error.

-- Contacts and custom fields (P1-06).
grant update (custom_fields) on crm.contacts to authenticated;
grant execute on function crm.create_custom_field(uuid, text, text, text, jsonb, jsonb, boolean) to authenticated;
grant execute on function crm.update_custom_field(uuid, jsonb, jsonb, boolean) to authenticated;
grant execute on function crm.archive_custom_field(uuid, boolean) to authenticated;
grant execute on function crm.set_contact_fields(uuid, jsonb) to authenticated;
grant execute on function crm.filter_contacts(uuid, jsonb, int, int) to anon, authenticated;
-- [crm] P3-11c: the member-facing consent wrapper (10-29zi). The functions
-- it calls internally (record_consent_event, 10-29d) stay service_role-only
-- by the blanket grant above -- unchanged.
grant execute on function crm.set_contact_consent(uuid, text, public.service, text, text, text, text) to authenticated;
-- [crm] P4-01: durable record of the CSV import wizard's attestation.
grant execute on function crm.record_import_attestation(uuid, int, int) to authenticated;
-- [crm] P3-11d: contact merge (10-29zj).
grant execute on function crm.merge_contacts(uuid, uuid) to authenticated;
-- [crm] P4-03: segments (10-29zm). crm._filter_contact_rows is the
-- internal, uncapped core every one of these calls -- unchecked (no grant
-- needed, each caller performs its own require_permission first).
grant execute on function crm.create_segment(uuid, text, text, jsonb) to authenticated;
grant execute on function crm.update_segment(uuid, text, jsonb) to authenticated;
grant execute on function crm.delete_segment(uuid) to authenticated;
grant execute on function crm.refresh_segment(uuid) to authenticated;
grant execute on function crm.preview_segment_count(uuid, jsonb) to authenticated;
grant execute on function crm.get_segment_contacts(uuid, int, int) to authenticated;
-- [crm] P4-04: campaigns (10-29zn). crm._validate_campaign_variable_mapping/
-- _template_placeholder_count/_render_campaign_component_params are
-- internal, called only from the functions below -- no grant needed.
grant execute on function crm.create_campaign(uuid, text, text, text, text, uuid, jsonb) to authenticated;
grant execute on function crm.update_campaign(uuid, text, uuid, jsonb) to authenticated;
grant execute on function crm.delete_campaign(uuid) to authenticated;
grant execute on function crm.schedule_campaign(uuid, date, text) to authenticated;
grant execute on function crm.unschedule_campaign(uuid) to authenticated;
grant execute on function crm.estimate_campaign_cost(uuid) to authenticated;
grant execute on function crm.send_test_campaign_message(uuid) to authenticated;
-- [crm] P4-05: approval workflow (same file, 10-29zn).
grant execute on function crm.submit_campaign_for_approval(uuid) to authenticated;
grant execute on function crm.approve_campaign(uuid) to authenticated;
grant execute on function crm.reject_campaign(uuid, text) to authenticated;
-- [crm] P4-06: the send engine (10-29zo). crm.sweep_campaign_fan_out and
-- everything it calls (_resolve_contact_whatsapp_address/
-- _render_campaign_recipient_params/_attempt_campaign_recipient/
-- _campaign_hitting_marketing_limit/_fan_out_campaign_batch) is cron-only,
-- same "no grant needed beyond the blanket service_role baseline" shape as
-- every other sweep function. Pause/resume/cancel and the two read
-- functions are member-callable.
grant execute on function crm.pause_campaign(uuid) to authenticated;
grant execute on function crm.resume_campaign(uuid) to authenticated;
grant execute on function crm.cancel_campaign(uuid) to authenticated;
grant execute on function crm.get_campaign_progress(uuid) to authenticated;
grant execute on function crm.estimate_campaign_tier_headroom(uuid) to authenticated;
grant execute on function crm.list_campaign_dead_letters(uuid) to authenticated;
-- [crm] P4-09: campaign analytics (10-29zs). Only the public entry point is
-- member-callable; the _-prefixed helpers stay internal (no grant beyond the
-- blanket service_role baseline), and run inside it as the definer.
grant execute on function crm.get_campaign_analytics(uuid) to authenticated;
-- P4-09 part 2: per-recipient lists, CSV export, the campaign picker.
grant execute on function crm.list_campaign_recipients(uuid, text, uuid, int) to authenticated;
grant execute on function crm.export_campaign_recipients(uuid, text) to authenticated;
grant execute on function crm.list_campaigns_for_results(uuid) to authenticated;
-- P4-09 part 3: follow-up groups. crm._segment_audience_counts is internal
-- (called by the two campaign estimates), no grant.
grant execute on function crm.create_followup_segment(uuid, text, text) to authenticated;
grant execute on function crm.format_custom_field(uuid, text, text, jsonb, text) to anon, authenticated;
-- Used by the functions above, which run as the caller.
grant execute on function crm.clean_custom_fields(jsonb) to anon, authenticated;
grant execute on function crm.custom_field_matches(jsonb, jsonb) to anon, authenticated;

-- Feature flags and plan entitlements (P1-09). Tables are read-only via the
-- blanket select grant above (10-30 RLS narrows rows); writes go through
-- these functions. set_organization_feature, clear_organization_feature and
-- set_feature_kill_switch are platform only (service_role, by the blanket
-- grant above) and check auth.role() themselves too.
grant execute on function crm.has_feature(uuid, text) to anon, authenticated;
grant execute on function crm.require_feature(uuid, text) to anon, authenticated;
grant execute on function crm.get_features(uuid) to anon, authenticated;

-- Super-admin console (P1-10). Every function here is reachable only by
-- service_role (the crm-admin edge function) via the blanket grant above,
-- except is_platform_admin, which the UI also calls directly to decide
-- whether to show the console at all (self-check only; see its own guard).
grant execute on function crm.is_platform_admin(uuid) to anon, authenticated;

-- Pre-pilot hardening (10-29zt). crm.handle_whatsapp_credentials_missing
-- and crm._whatsapp_address_has_token are service-role only (the
-- dispatcher, token health, the campaign sweep): no grant beyond the
-- blanket service_role baseline above.

-- Pre-pilot hardening (10-29zu). crm.block_disabled_channel_addresses and
-- crm.fail_disabled_channel_messages are trigger functions: no grant.

-- Pre-pilot hardening (10-29zv). crm._feature_enabled runs inside RLS
-- policies, triggers and service-role edge functions, so every role that
-- can reach those needs it.
grant execute on function crm._feature_enabled(uuid, text) to anon, authenticated;
