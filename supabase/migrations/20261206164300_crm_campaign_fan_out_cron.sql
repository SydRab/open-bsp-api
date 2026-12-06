-- Hand-written: pg_cron schedules are imperative, db diff cannot model
-- them. P4-06: every minute, one batch per due/sending campaign --
-- crm.sweep_campaign_fan_out itself decides per campaign whether that
-- means launching it (snapshotting its audience), attempting up to 50
-- queued recipients, or doing nothing (draft/approved-not-yet-due/paused/
-- completed/canceled). Every compliance check (opt-in, quiet hours,
-- frequency cap, pacing) still applies per message through the normal
-- send path -- this sweep only decides WHICH recipients get attempted and
-- WHEN, never whether a given attempt is allowed to actually go out.
select cron.schedule(
  'crm-sweep-campaign-fan-out',
  '* * * * *',
  $$ select crm.sweep_campaign_fan_out(); $$
);
