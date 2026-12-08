-- [crm] P4-10: link tracker. A campaign variable-mapping placeholder can
-- now point at a destination URL instead of a literal/contact field; at
-- fan-out time (10-29zo) that resolves to a short, per-recipient redirect
-- link instead of the raw destination, so a click can be attributed back
-- to the exact recipient (and, later, a non-recipient use -- P4-09a's CTA
-- buttons, Phase 5's sequences -- without a schema rework).
--
-- Deliberately generic, not campaign-only: crm.tracked_links.campaign_id
-- and campaign_recipient_id are both nullable. A real send always sets
-- both; crm.send_test_campaign_message (no recipient row exists for a
-- test) sets campaign_id only. Nothing here assumes a campaign at all --
-- a future caller can create a tracked link with neither set.
--
-- The redirect endpoint (crm-link-redirect) is PUBLIC and unauthenticated
-- by design -- that's how a WhatsApp recipient reaches it by tapping a
-- link in a real message, same as crm-invitations' email links. The only
-- "credential" is the token itself, so it must be unguessable: generated
-- from extensions.gen_random_bytes (CSPRNG), never a sequence. Short
-- (base62, 9 chars, ~53 bits) rather than a 36-char UUID purely so the
-- rendered link doesn't look like line noise inside a WhatsApp message.

create table crm.tracked_links (
  id uuid default gen_random_uuid() not null,
  organization_id uuid not null,
  campaign_id uuid,
  campaign_recipient_id uuid,
  token text not null,
  destination_url text not null,
  created_at timestamp with time zone default now() not null
);

alter table only crm.tracked_links add constraint tracked_links_pkey primary key (id);
alter table only crm.tracked_links add constraint tracked_links_token_key unique (token);

alter table only crm.tracked_links
add constraint tracked_links_organization_id_fkey
foreign key (organization_id) references public.organizations(id) on delete cascade;

alter table only crm.tracked_links
add constraint tracked_links_campaign_id_fkey
foreign key (campaign_id) references crm.campaigns(id) on delete cascade;

alter table only crm.tracked_links
add constraint tracked_links_campaign_recipient_id_fkey
foreign key (campaign_recipient_id) references crm.campaign_recipients(id) on delete cascade;

-- Never allow a scheme other than http(s) through a redirect we fully
-- control and that a recipient is asked to trust via our own domain --
-- no javascript:/data:/file: etc, regardless of what a caller passes in.
alter table only crm.tracked_links
add constraint tracked_links_destination_url_scheme_check
check (destination_url ~* '^https?://');

create index tracked_links_campaign_recipient_id_idx
on crm.tracked_links (campaign_recipient_id)
where campaign_recipient_id is not null;

create index tracked_links_campaign_id_idx
on crm.tracked_links (campaign_id)
where campaign_id is not null;

-- One row per click (not deduped) -- a human can tap the same link twice,
-- and distinguishing "two real taps" from "one bot prefetch" is the whole
-- point of recording each hit rather than a running counter. organization_id
-- is denormalized here (as campaign_recipients already does against
-- campaigns) for a direct, single-column RLS check with no join.
create table crm.link_clicks (
  id uuid default gen_random_uuid() not null,
  organization_id uuid not null,
  tracked_link_id uuid not null,
  user_agent text,
  -- SHA-256 hex of the caller's IP, hashed in the edge function before this
  -- ever reaches Postgres -- the raw IP is never stored, same spirit as
  -- CLAUDE.md's "mask PII" rule for phone numbers/chat content.
  ip_hash text,
  is_bot boolean default false not null,
  created_at timestamp with time zone default now() not null
);

alter table only crm.link_clicks add constraint link_clicks_pkey primary key (id);

alter table only crm.link_clicks
add constraint link_clicks_organization_id_fkey
foreign key (organization_id) references public.organizations(id) on delete cascade;

alter table only crm.link_clicks
add constraint link_clicks_tracked_link_id_fkey
foreign key (tracked_link_id) references crm.tracked_links(id) on delete cascade;

create index link_clicks_tracked_link_id_idx on crm.link_clicks (tracked_link_id);

-- Deployment-wide config, not tenant data -- no organization_id, no RLS
-- policy for anon/authenticated (same "no select policy at all" treatment
-- as crm.platform_admins/platform_audit_log in 10-30), since the blanket
-- `grant select on all tables in schema crm to anon, authenticated` in
-- 10-40 would otherwise expose it. A singleton row (id always true),
-- seeded here with the local Supabase function URL as a placeholder --
-- update it with `update crm.link_tracker_config set base_url = ...` once
-- a real branded short-link domain exists for staging/production (see the
-- launch checklist in SYSTEM_BLUEPRINT_AND_GUIDE.md §8). Same "seed an
-- approximate/placeholder value now, correct it per real deployment later"
-- precedent billing.costs already set in P4-04.
create table crm.link_tracker_config (
  id boolean default true not null,
  base_url text not null
);

alter table only crm.link_tracker_config add constraint link_tracker_config_pkey primary key (id);
alter table only crm.link_tracker_config
add constraint link_tracker_config_singleton_check check (id = true);

-- Seed row lives in the migration (hand-written DML, same as
-- billing.costs' own India-rates seed), not here -- db diff/the
-- declarative-sync shadow database never applies a schema file's own
-- DML to the real local database on `db reset`.

-- A short, clean-looking, unguessable token: base62 (0-9A-Za-z), 9 chars by
-- default (62^9 ≈ 1.3e16 possibilities). extensions.gen_random_bytes is
-- pgcrypto's CSPRNG (installed `with schema extensions`, 00_extensions.sql)
-- -- schema-qualified because every function in this file runs with
-- search_path = '', same reasoning as every other crm function.
create function crm._generate_short_token(p_length int default 9) returns text
language sql
volatile
set search_path to ''
as $$
  select string_agg(
    substr(
      '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz',
      (get_byte(extensions.gen_random_bytes(1), 0) % 62) + 1,
      1
    ),
    ''
  )
  from generate_series(1, p_length);
$$;

-- Generates a token and inserts the row, retrying on the (astronomically
-- unlikely) unique-constraint collision rather than letting one bad roll
-- fail an entire fan-out batch.
create function crm._create_tracked_link(
  p_organization_id uuid,
  p_destination_url text,
  p_campaign_id uuid default null,
  p_campaign_recipient_id uuid default null
) returns text
language plpgsql
volatile
set search_path to ''
as $$
declare
  v_token text;
  v_attempt int := 0;
begin
  loop
    v_token := crm._generate_short_token();
    begin
      insert into crm.tracked_links (
        organization_id, campaign_id, campaign_recipient_id, token, destination_url
      )
      values (p_organization_id, p_campaign_id, p_campaign_recipient_id, v_token, p_destination_url);
      return v_token;
    exception when unique_violation then
      v_attempt := v_attempt + 1;
      if v_attempt >= 5 then
        raise exception 'could not generate a unique link token after % attempts', v_attempt;
      end if;
    end;
  end loop;
end;
$$;

-- The full clickable URL for a token, read off the singleton config row.
create function crm._link_tracker_url(p_token text) returns text
language sql
stable
set search_path to ''
as $$
  select base_url || '/' || p_token from crm.link_tracker_config limit 1;
$$;

-- Called by the crm-link-redirect edge function (service_role only, no
-- user session -- same "cron-shaped caller" reasoning as
-- crm.sweep_campaign_fan_out) with whatever it already decided about the
-- request: the hashed IP and bot classification happen in the edge
-- function, which is the layer that actually sees the raw request --
-- Postgres never needs to see a raw IP at all. Returns the destination so
-- the edge function can issue the redirect; raises P0002 for an unknown
-- token (a bad/expired/tampered link) rather than silently redirecting
-- anywhere.
create function crm.record_link_click(
  p_token text,
  p_user_agent text,
  p_ip_hash text,
  p_is_bot boolean
) returns text
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_tracked_link crm.tracked_links;
begin
  select * into v_tracked_link from crm.tracked_links where token = p_token;
  if not found then
    raise exception 'link not found' using errcode = 'P0002';
  end if;

  insert into crm.link_clicks (organization_id, tracked_link_id, user_agent, ip_hash, is_bot)
  values (v_tracked_link.organization_id, v_tracked_link.id, p_user_agent, p_ip_hash, p_is_bot);

  return v_tracked_link.destination_url;
end;
$$;

-- Per-recipient click breakdown for one campaign, gated the same way
-- every other per-campaign reporting function in 10-29zo is
-- (broadcasts.create -- whoever can manage this campaign can see its own
-- results). total_clicks counts every hit (bot or not); unique_human_clicks
-- counts distinct non-bot IP hashes -- the closest proxy to "a real person"
-- available without cookies/sessions on an anonymous redirect. A recipient
-- with no tracked link at all (this campaign's template had no tracked-link
-- placeholder) is simply absent, not a zero row.
create function crm.get_link_click_stats(p_campaign_id uuid)
returns table (
  campaign_recipient_id uuid,
  contact_id uuid,
  total_clicks bigint,
  unique_human_clicks bigint
)
language plpgsql
stable
security definer
set search_path to ''
as $$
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
    cr.id,
    cr.contact_id,
    count(lc.id),
    count(distinct lc.ip_hash) filter (where not lc.is_bot and lc.ip_hash is not null and lc.ip_hash <> '')
  from crm.campaign_recipients cr
  join crm.tracked_links tl on tl.campaign_recipient_id = cr.id
  left join crm.link_clicks lc on lc.tracked_link_id = tl.id
  where cr.campaign_id = p_campaign_id
  group by cr.id, cr.contact_id;
end;
$$;
