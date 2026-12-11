-- =====================================================================
-- Debout v2 — distribution, invitations par lien, compétitions fiables
--
-- Règles de migration (compatibilité ascendante) :
--  * on AJOUTE des colonnes/fonctions, on ne supprime ni ne renomme rien ;
--  * les signatures RPC existantes restent valides (anciennes versions de l'app) ;
--  * chaque migration est idempotente autant que possible et testée par
--    supabase/tests/run.sh avant d'être poussée en production.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Configuration distante (versions minimales, drapeaux de fonctionnalités)
-- ---------------------------------------------------------------------
create table if not exists public.app_config (
  id                     boolean primary key default true check (id),
  api_version            integer not null default 2,
  min_supported_version  text not null default '1.0.0',
  latest_version         text not null default '1.0.0',
  app_store_url          text,
  maintenance_message    text,
  features               jsonb not null default '{}'::jsonb,
  updated_at             timestamptz not null default now()
);
insert into public.app_config (id) values (true) on conflict do nothing;
alter table public.app_config enable row level security;
create policy app_config_read on public.app_config for select to anon, authenticated using (true);
grant select on public.app_config to anon, authenticated;

-- ---------------------------------------------------------------------
-- Compétitions : annulation explicite
-- ---------------------------------------------------------------------
alter table public.competitions
  add column if not exists status text not null default 'active' check (status in ('active', 'cancelled')),
  add column if not exists cancelled_at timestamptz;

-- ---------------------------------------------------------------------
-- Manches : statut, résultats enrichis, journal d'événements
-- ---------------------------------------------------------------------
alter table public.rounds
  add column if not exists status text not null default 'open' check (status in ('open', 'closed', 'cancelled'));
update public.rounds set status = 'closed' where closed_at is not null and status = 'open';

alter table public.round_results drop constraint if exists round_results_status_check;
alter table public.round_results add constraint round_results_status_check
  check (status in ('sleeping', 'awake', 'in_progress', 'completed', 'failed', 'abandoned'));
alter table public.round_results
  add column if not exists mission_started_at timestamptz,
  add column if not exists last_seen_at timestamptz,
  add column if not exists proof jsonb;

create table if not exists public.round_events (
  id        bigserial primary key,
  round_id  uuid not null references public.rounds (id) on delete cascade,
  user_id   uuid references public.profiles (id) on delete set null,
  kind      text not null check (kind in ('joined', 'mission_started', 'progress', 'completed', 'abandoned',
                                            'failed', 'closed', 'cancelled', 'rejected')),
  at        timestamptz not null default clock_timestamp(),
  data      jsonb not null default '{}'::jsonb
);
create index if not exists round_events_round_idx on public.round_events (round_id, at);
alter table public.round_events enable row level security;
create policy round_events_select on public.round_events for select to authenticated
  using (exists (select 1 from public.rounds r where r.id = round_id and public.is_member(r.competition_id, auth.uid(), true)));
grant select on public.round_events to authenticated;

create or replace function public.log_round_event(p_round uuid, p_user uuid, p_kind text, p_data jsonb default '{}')
returns void language sql security definer set search_path = public as $$
  insert into public.round_events (round_id, user_id, kind, data) values (p_round, p_user, p_kind, coalesce(p_data, '{}'));
$$;
revoke all on function public.log_round_event(uuid, uuid, text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- Heure de sonnerie calculée PAR LE SERVEUR
-- Dernière occurrence prévue de la compétition à l'instant p_at, dans le
-- fuseau de la compétition (gère l'heure d'été : la conversion locale → UTC
-- est faite par PostgreSQL pour chaque jour).
-- weekdays : 1 = dimanche … 7 = samedi (comme Calendar d'Apple).
-- ---------------------------------------------------------------------
create or replace function public.scheduled_occurrence(p_competition uuid, p_at timestamptz)
returns timestamptz language sql stable security definer set search_path = public as $$
  select max(o.at) from (
    select ((d::date + make_time(c.hour, c.minute, 0)) at time zone c.timezone) as at
      from public.competitions c,
           generate_series((p_at at time zone c.timezone)::date - 7, (p_at at time zone c.timezone)::date, interval '1 day') d
     where c.id = p_competition
       and (cardinality(c.weekdays) = 0 or (extract(dow from d)::int + 1) = any (c.weekdays))
  ) o
  where o.at <= p_at + interval '5 minutes';
$$;

-- Durée minimale plausible (secondes) pour réaliser une mission.
-- Un téléphone ne peut pas déclarer « 30 pompes en 4 secondes ».
create or replace function public.min_mission_seconds(p_mission jsonb)
returns numeric language sql immutable as $$
  select case p_mission ->> 'kind'
    when 'pushups'     then 1.0  * coalesce((p_mission ->> 'target')::int, 10)
    when 'squats'      then 1.2  * coalesce((p_mission ->> 'target')::int, 10)
    when 'steps'       then 0.33 * coalesce((p_mission ->> 'target')::int, 500)
    when 'shake'       then 0.12 * coalesce((p_mission ->> 'target')::int, 30)
    when 'math'        then 2.0  * coalesce((p_mission ->> 'target')::int, 3)
    when 'memory'      then 3.0  * coalesce((p_mission ->> 'target')::int, 3)
    when 'qrCode'      then 5
    when 'barcode'     then 5
    when 'bedPhoto'    then 5
    when 'objectPhoto' then 5
    else 3
  end;
$$;

-- Rang à l'instant p_at : égalité parfaite (même microseconde) = même rang.
create or replace function public.rank_at(p_round uuid, p_at timestamptz)
returns integer language sql stable security definer set search_path = public as $$
  select 1 + count(*)::int from public.round_results
   where round_id = p_round and status = 'completed' and completed_at < p_at;
$$;

-- ---------------------------------------------------------------------
-- RPC : manche (v2) — remplacent les versions v1 en gardant leurs signatures
-- ---------------------------------------------------------------------

-- p_alarm_at est conservé pour les anciennes versions mais IGNORÉ :
-- l'heure de sonnerie est déduite de la programmation de la compétition.
create or replace function public.start_round(p_competition uuid, p_alarm_at timestamptz default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  comp public.competitions;
  v_alarm timestamptz;
  rid uuid;
  r_status text;
begin
  if not public.is_member(p_competition, me, true) then raise exception 'not_member'; end if;
  select * into comp from public.competitions where id = p_competition;
  if comp.id is null or comp.status <> 'active' or not comp.is_active then raise exception 'competition_inactive'; end if;

  v_alarm := public.scheduled_occurrence(p_competition, now());
  if v_alarm is null or v_alarm > now() + interval '5 minutes' then raise exception 'round_not_started'; end if;
  if now() - v_alarm > interval '2 hours' then raise exception 'round_too_old'; end if;

  insert into public.rounds (competition_id, round_day, alarm_at)
  values (p_competition, (v_alarm at time zone comp.timezone)::date, v_alarm)
  on conflict (competition_id, round_day) do update set competition_id = excluded.competition_id
  returning id, status into rid, r_status;
  if r_status = 'cancelled' then raise exception 'round_cancelled'; end if;

  insert into public.round_results (round_id, user_id, mission)
  select rid, m.user_id, m.assigned_mission
    from public.competition_members m
   where m.competition_id = p_competition and m.status = 'accepted'
  on conflict do nothing;

  update public.round_results
     set status = 'awake', woke_at = now(), last_seen_at = now(), updated_at = now()
   where round_id = rid and user_id = me and status = 'sleeping';
  if found then perform public.log_round_event(rid, me, 'joined'); end if;
  update public.round_results set last_seen_at = now() where round_id = rid and user_id = me;
  return rid;
end $$;

-- Début de mission : horodaté par le serveur, une seule fois.
create or replace function public.start_mission(p_round uuid, p_mission jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_mission is null or p_mission ->> 'kind' is null then raise exception 'invalid_mission'; end if;
  update public.round_results rr
     set status = case when rr.status in ('sleeping', 'awake') then 'in_progress' else rr.status end,
         mission = p_mission,
         mission_started_at = coalesce(rr.mission_started_at, now()),
         woke_at = coalesce(rr.woke_at, now()),
         last_seen_at = now(), updated_at = now()
   where rr.round_id = p_round and rr.user_id = auth.uid()
     and rr.status in ('sleeping', 'awake', 'in_progress')
     and exists (select 1 from public.rounds r where r.id = p_round and r.status = 'open');
  if not found then raise exception 'round_closed'; end if;
  perform public.log_round_event(p_round, auth.uid(), 'mission_started', jsonb_build_object('mission', p_mission));
end $$;

create or replace function public.report_progress(p_round uuid, p_progress real, p_mission jsonb default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.round_results rr
     set status = 'in_progress',
         progress = greatest(rr.progress, least(0.99, greatest(0, p_progress))),
         mission = coalesce(rr.mission, p_mission),
         mission_started_at = coalesce(rr.mission_started_at, now()),
         woke_at = coalesce(rr.woke_at, now()),
         last_seen_at = now(),
         updated_at = now()
   where rr.round_id = p_round and rr.user_id = auth.uid()
     and rr.status in ('sleeping', 'awake', 'in_progress')
     and exists (select 1 from public.rounds r where r.id = p_round and r.status = 'open');
end $$;

-- Battement de cœur (joueur connecté), sans autre effet.
create or replace function public.heartbeat(p_round uuid)
returns void language sql security definer set search_path = public as $$
  update public.round_results set last_seen_at = now()
   where round_id = p_round and user_id = auth.uid();
$$;

-- Fin de mission v2 : rang atomique (verrou), heure serveur, contrôle de plausibilité.
create or replace function public.complete_mission_v2(p_round uuid, p_proof jsonb default '{}'::jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  r public.rounds;
  res public.round_results;
  v_now timestamptz := clock_timestamp();
  v_started timestamptz;
  v_min numeric;
  new_rank int;
  v_xp int;
begin
  select * into r from public.rounds where id = p_round for update;
  if r.id is null or not public.is_member(r.competition_id, me, true) then raise exception 'round_not_found'; end if;
  if r.status = 'cancelled' then raise exception 'round_cancelled'; end if;
  if r.status = 'closed' then raise exception 'round_closed'; end if;
  if v_now < r.alarm_at then raise exception 'round_not_started'; end if;

  select * into res from public.round_results where round_id = p_round and user_id = me;
  if res.user_id is null then raise exception 'not_participant'; end if;
  if res.status = 'completed' then return res.rank; end if;
  if res.status in ('failed', 'abandoned') then raise exception 'already_failed'; end if;

  v_started := coalesce(res.mission_started_at, res.woke_at, r.alarm_at);
  v_min := public.min_mission_seconds(coalesce(res.mission, p_proof -> 'mission', '{}'::jsonb));
  if extract(epoch from v_now - v_started) < v_min then
    perform public.log_round_event(p_round, me, 'rejected',
      jsonb_build_object('reason', 'implausible_completion', 'seconds', extract(epoch from v_now - v_started), 'min', v_min));
    raise exception 'implausible_completion';
  end if;

  new_rank := public.rank_at(p_round, v_now);
  v_xp := 20 + case when new_rank = 1 then 50 else 0 end
             + case when v_now - r.alarm_at <= interval '5 minutes' then 15 else 0 end;

  update public.round_results
     set status = 'completed', progress = 1, completed_at = v_now, rank = new_rank,
         woke_at = coalesce(woke_at, v_now), xp_awarded = v_xp, proof = p_proof,
         last_seen_at = v_now, updated_at = v_now
   where round_id = p_round and user_id = me;

  if new_rank = 1 and r.winner_id is null then
    update public.rounds set winner_id = me where id = p_round;
  end if;
  update public.profiles set xp = profiles.xp + v_xp where id = me;
  perform public.log_round_event(p_round, me, 'completed',
    jsonb_build_object('rank', new_rank, 'seconds', extract(epoch from v_now - r.alarm_at), 'xp', v_xp, 'proof', p_proof));

  if not exists (select 1 from public.round_results
                  where round_id = p_round and status not in ('completed', 'failed', 'abandoned')) then
    update public.rounds set closed_at = v_now, status = 'closed' where id = p_round;
    perform public.log_round_event(p_round, null, 'closed');
  end if;
  return new_rank;
end $$;

-- Compatibilité v1.
create or replace function public.complete_mission(p_round uuid)
returns integer language sql security definer set search_path = public as $$
  select public.complete_mission_v2(p_round, '{}'::jsonb);
$$;

-- Abandon volontaire : classé, mais derrière tous ceux qui ont terminé.
create or replace function public.abandon_round(p_round uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.round_results rr set status = 'abandoned', updated_at = now(), last_seen_at = now()
   where rr.round_id = p_round and rr.user_id = auth.uid() and rr.status in ('sleeping', 'awake', 'in_progress')
     and exists (select 1 from public.rounds r where r.id = p_round and r.status = 'open');
  if found then perform public.log_round_event(p_round, auth.uid(), 'abandoned'); end if;
  if not exists (select 1 from public.round_results
                  where round_id = p_round and status not in ('completed', 'failed', 'abandoned')) then
    update public.rounds set closed_at = now(), status = 'closed' where id = p_round and status = 'open';
  end if;
end $$;

create or replace function public.close_round(p_round uuid)
returns boolean language plpgsql security definer set search_path = public as $$
declare r public.rounds;
begin
  select * into r from public.rounds where id = p_round for update;
  if r.id is null or not public.is_member(r.competition_id, auth.uid(), true) then raise exception 'round_not_found'; end if;
  if r.status <> 'open' then return true; end if;
  if now() < r.alarm_at + interval '2 hours'
     and exists (select 1 from public.round_results where round_id = p_round and status not in ('completed', 'failed', 'abandoned')) then
    return false;
  end if;
  update public.round_results set status = 'failed', updated_at = now()
   where round_id = p_round and status not in ('completed', 'failed', 'abandoned');
  update public.rounds set closed_at = now(), status = 'closed' where id = p_round;
  perform public.log_round_event(p_round, null, 'closed');
  return true;
end $$;

-- Annulation d'une compétition par son créateur : manches ouvertes annulées, aucun XP perdu.
create or replace function public.cancel_competition(p_competition uuid)
returns void language plpgsql security definer set search_path = public as $$
declare rid uuid;
begin
  update public.competitions set status = 'cancelled', is_active = false, cancelled_at = now()
   where id = p_competition and owner_id = auth.uid() and status = 'active';
  if not found then raise exception 'not_owner'; end if;
  for rid in update public.rounds set status = 'cancelled', closed_at = now()
              where competition_id = p_competition and status = 'open' returning id loop
    perform public.log_round_event(rid, auth.uid(), 'cancelled');
  end loop;
  update public.invitations set revoked_at = now() where competition_id = p_competition and revoked_at is null;
end $$;

-- leave_competition v2 : le créateur qui part annule le défi.
create or replace function public.leave_competition(p_competition uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.competitions where id = p_competition and owner_id = auth.uid() and status = 'active') then
    perform public.cancel_competition(p_competition);
  end if;
  update public.competition_members set status = 'declined', responded_at = now()
   where competition_id = p_competition and user_id = auth.uid();
end $$;

-- ---------------------------------------------------------------------
-- Invitations par lien : https://<domaine>/invite/<CODE>
-- ---------------------------------------------------------------------
create table if not exists public.invitations (
  code            text primary key check (code ~ '^[A-HJKMNP-Z2-9]{10}$'),
  competition_id  uuid not null references public.competitions (id) on delete cascade,
  created_by      uuid not null references public.profiles (id) on delete cascade,
  created_at      timestamptz not null default now(),
  expires_at      timestamptz not null,
  max_uses        integer not null default 10 check (max_uses between 1 and 50),
  use_count       integer not null default 0 check (use_count >= 0),
  revoked_at      timestamptz,
  check (use_count <= max_uses)
);
create index if not exists invitations_competition_idx on public.invitations (competition_id);

create table if not exists public.invitation_redemptions (
  code         text not null references public.invitations (code) on delete cascade,
  user_id      uuid not null references public.profiles (id) on delete cascade,
  redeemed_at  timestamptz not null default now(),
  primary key (code, user_id)
);

alter table public.invitations enable row level security;
alter table public.invitation_redemptions enable row level security;
create policy invitations_select on public.invitations for select to authenticated
  using (created_by = auth.uid()
         or exists (select 1 from public.competitions c where c.id = competition_id and c.owner_id = auth.uid()));
create policy redemptions_select on public.invitation_redemptions for select to authenticated
  using (user_id = auth.uid()
         or exists (select 1 from public.invitations i where i.code = invitation_redemptions.code and i.created_by = auth.uid()));
grant select on public.invitations, public.invitation_redemptions to authenticated;

create or replace function public.generate_invite_code()
returns text language plpgsql volatile set search_path = public, extensions as $$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_bytes bytea;
  v_code text;
begin
  loop
    v_bytes := gen_random_bytes(10);   -- aléa cryptographique (31^10 ≈ 8·10^14 codes)
    v_code := '';
    for i in 0..9 loop
      v_code := v_code || substr(alphabet, 1 + (get_byte(v_bytes, i) % 31), 1);
    end loop;
    exit when not exists (select 1 from public.invitations i where i.code = v_code);
  end loop;
  return v_code;
end $$;

create or replace function public.create_invitation(p_competition uuid, p_expires_hours integer default 72, p_max_uses integer default 10)
returns public.invitations language plpgsql security definer set search_path = public as $$
declare inv public.invitations;
begin
  if not public.is_member(p_competition, auth.uid(), true) then raise exception 'not_member'; end if;
  if not exists (select 1 from public.competitions where id = p_competition and status = 'active') then
    raise exception 'competition_inactive';
  end if;
  insert into public.invitations (code, competition_id, created_by, expires_at, max_uses)
  values (public.generate_invite_code(), p_competition, auth.uid(),
          now() + make_interval(hours => least(greatest(coalesce(p_expires_hours, 72), 1), 24 * 30)),
          least(greatest(coalesce(p_max_uses, 10), 1), 50))
  returning * into inv;
  return inv;
end $$;

create or replace function public.revoke_invitation(p_code text)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.invitations i set revoked_at = now()
   where i.code = upper(p_code) and i.revoked_at is null
     and (i.created_by = auth.uid()
          or exists (select 1 from public.competitions c where c.id = i.competition_id and c.owner_id = auth.uid()));
  if not found then raise exception 'invite_not_found'; end if;
end $$;

-- Aperçu PUBLIC d'une invitation (page web et app avant connexion).
-- Ne révèle ni e-mail, ni identifiants, ni liste nominative des membres.
create or replace function public.get_invite_preview(p_code text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  inv public.invitations;
  comp public.competitions;
  inviter text;
  reason text;
begin
  select * into inv from public.invitations where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  if inv.code is null then return jsonb_build_object('valid', false, 'reason', 'not_found'); end if;
  select * into comp from public.competitions where id = inv.competition_id;
  select username into inviter from public.profiles where id = inv.created_by;
  reason := case
    when inv.revoked_at is not null then 'revoked'
    when inv.expires_at <= now() then 'expired'
    when inv.use_count >= inv.max_uses then 'exhausted'
    when comp.status <> 'active' then 'cancelled'
    else null end;
  return jsonb_build_object(
    'valid', reason is null,
    'reason', reason,
    'code', inv.code,
    'inviter', inviter,
    'competition', jsonb_build_object(
      'title', comp.title, 'mode', comp.mode, 'hour', comp.hour, 'minute', comp.minute,
      'weekdays', comp.weekdays, 'timezone', comp.timezone, 'mission', comp.mission,
      'players', (select count(*) from public.competition_members m where m.competition_id = comp.id and m.status = 'accepted')),
    'expires_at', inv.expires_at);
end $$;

-- Utilisation d'une invitation : atomique (verrou), un seul usage par personne,
-- plafond d'utilisations, expiration, révocation. Crée aussi l'amitié avec l'invitant.
create or replace function public.redeem_invitation(p_code text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  inv public.invitations;
  existing text;
begin
  if me is null then raise exception 'not_authenticated'; end if;
  select * into inv from public.invitations
   where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g')) for update;
  if inv.code is null then raise exception 'invite_not_found'; end if;

  select status into existing from public.competition_members where competition_id = inv.competition_id and user_id = me;
  if existing = 'accepted' then return inv.competition_id; end if;   -- idempotent, ne consomme rien

  if inv.revoked_at is not null then raise exception 'invite_revoked'; end if;
  if inv.expires_at <= now() then raise exception 'invite_expired'; end if;
  if not exists (select 1 from public.competitions where id = inv.competition_id and status = 'active') then
    raise exception 'competition_inactive';
  end if;
  if exists (select 1 from public.invitation_redemptions where code = inv.code and user_id = me) then
    raise exception 'invite_already_used';
  end if;
  if inv.use_count >= inv.max_uses then raise exception 'invite_exhausted'; end if;

  insert into public.competition_members (competition_id, user_id, status, invited_by, responded_at)
  values (inv.competition_id, me, 'accepted', inv.created_by, now())
  on conflict (competition_id, user_id) do update set status = 'accepted', responded_at = now();

  insert into public.invitation_redemptions (code, user_id) values (inv.code, me);
  update public.invitations set use_count = use_count + 1 where code = inv.code;

  if inv.created_by <> me and not public.are_friends(me, inv.created_by) then
    insert into public.friendships (requester_id, addressee_id, status, responded_at)
    values (inv.created_by, me, 'accepted', now())
    on conflict ((least(requester_id, addressee_id)), (greatest(requester_id, addressee_id)))
    do update set status = 'accepted', responded_at = now();
  end if;
  return inv.competition_id;
end $$;

-- ---------------------------------------------------------------------
-- Suppression de compte (exigence App Store 5.1.1(v))
-- Supprime l'utilisateur d'auth.users : cascade sur toutes ses données.
-- ---------------------------------------------------------------------
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = public, auth as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'not_authenticated'; end if;
  -- Les compétitions qu'il possède sont annulées pour les autres (puis supprimées en cascade).
  update public.competitions set status = 'cancelled', is_active = false, cancelled_at = now() where owner_id = me;
  delete from auth.users where id = me;
end $$;

-- ---------------------------------------------------------------------
-- Classement : prise en compte des abandons
-- ---------------------------------------------------------------------
create or replace function public.friends_leaderboard()
returns table (user_id uuid, username text, avatar jsonb, xp int, rounds bigint, wins bigint, completions bigint)
language sql stable security definer set search_path = public as $$
  with people as (
    select auth.uid() as id
    union
    select case when f.requester_id = auth.uid() then f.addressee_id else f.requester_id end
      from public.friendships f
     where f.status = 'accepted' and auth.uid() in (f.requester_id, f.addressee_id)
  )
  select p.id, p.username, p.avatar, p.xp,
         count(rr.*) filter (where rr.status in ('completed', 'failed', 'abandoned') and r.status <> 'cancelled'),
         count(rr.*) filter (where rr.rank = 1 and r.status <> 'cancelled'),
         count(rr.*) filter (where rr.status = 'completed' and r.status <> 'cancelled')
    from people
    join public.profiles p on p.id = people.id
    left join public.round_results rr on rr.user_id = p.id
    left join public.rounds r on r.id = rr.round_id
   group by p.id, p.username, p.avatar, p.xp;
$$;

-- ---------------------------------------------------------------------
-- Droits d'exécution
-- ---------------------------------------------------------------------
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
revoke execute on function public.log_round_event(uuid, uuid, text, jsonb) from authenticated;
grant execute on function public.get_invite_preview(text) to anon;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.round_events, public.competitions;
  end if;
end $$;
