-- =====================================================================
-- Debout — schéma initial Supabase
-- Principe : les tables sont en lecture seule pour les clients (RLS),
-- toutes les écritures passent par des fonctions RPC `security definer`
-- qui valident les règles du jeu et utilisent l'horloge du serveur.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- Profils
-- ---------------------------------------------------------------------
create table public.profiles (
  id           uuid primary key references auth.users (id) on delete cascade,
  username     text not null check (username ~ '^[A-Za-z0-9_.]{3,20}$'),
  friend_code  text not null unique check (friend_code ~ '^[A-HJKMNP-Z2-9]{8}$'),
  avatar       jsonb not null default '{}'::jsonb,
  room         jsonb not null default '{}'::jsonb,
  xp           integer not null default 0 check (xp >= 0),
  created_at   timestamptz not null default now()
);
create unique index profiles_username_lower_idx on public.profiles (lower(username));

create or replace function public.generate_friend_code()
returns text language plpgsql volatile set search_path = public as $$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  code text;
begin
  loop
    code := '';
    for i in 1..8 loop
      code := code || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
    end loop;
    exit when not exists (select 1 from public.profiles p where p.friend_code = code);
  end loop;
  return code;
end $$;

alter table public.profiles alter column friend_code set default public.generate_friend_code();

-- Création automatique du profil à l'inscription.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  wanted text := coalesce(new.raw_user_meta_data ->> 'username', '');
  final_name text;
begin
  if wanted !~ '^[A-Za-z0-9_.]{3,20}$'
     or exists (select 1 from public.profiles where lower(username) = lower(wanted)) then
    final_name := 'joueur_' || substr(replace(new.id::text, '-', ''), 1, 8);
  else
    final_name := wanted;
  end if;
  insert into public.profiles (id, username) values (new.id, final_name);
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------
-- Amitiés
-- ---------------------------------------------------------------------
create table public.friendships (
  id            uuid primary key default gen_random_uuid(),
  requester_id  uuid not null references public.profiles (id) on delete cascade,
  addressee_id  uuid not null references public.profiles (id) on delete cascade,
  status        text not null default 'pending' check (status in ('pending', 'accepted', 'declined')),
  created_at    timestamptz not null default now(),
  responded_at  timestamptz,
  check (requester_id <> addressee_id)
);
create unique index friendships_pair_idx
  on public.friendships (least(requester_id, addressee_id), greatest(requester_id, addressee_id));

-- ---------------------------------------------------------------------
-- Compétitions
-- ---------------------------------------------------------------------
create table public.competitions (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null references public.profiles (id) on delete cascade,
  title       text not null check (char_length(title) between 1 and 40),
  mode        text not null check (mode in ('first_wins', 'same_mission', 'custom')),
  hour        smallint not null check (hour between 0 and 23),
  minute      smallint not null check (minute between 0 and 59),
  weekdays    smallint[] not null default '{}' check (weekdays <@ array[1,2,3,4,5,6,7]::smallint[]),
  mission     jsonb not null,
  timezone    text not null default 'Europe/Paris',
  is_active   boolean not null default true,
  created_at  timestamptz not null default now()
);

create table public.competition_members (
  competition_id    uuid not null references public.competitions (id) on delete cascade,
  user_id           uuid not null references public.profiles (id) on delete cascade,
  status            text not null default 'invited' check (status in ('invited', 'accepted', 'declined')),
  assigned_mission  jsonb,
  invited_by        uuid references public.profiles (id) on delete set null,
  invited_at        timestamptz not null default now(),
  responded_at      timestamptz,
  primary key (competition_id, user_id)
);
create index competition_members_user_idx on public.competition_members (user_id);

-- Une manche = une sonnerie d'une compétition, un jour donné.
create table public.rounds (
  id              uuid primary key default gen_random_uuid(),
  competition_id  uuid not null references public.competitions (id) on delete cascade,
  round_day       date not null,
  alarm_at        timestamptz not null,
  winner_id       uuid references public.profiles (id) on delete set null,
  closed_at       timestamptz,
  created_at      timestamptz not null default now(),
  unique (competition_id, round_day)
);

create table public.round_results (
  round_id      uuid not null references public.rounds (id) on delete cascade,
  user_id       uuid not null references public.profiles (id) on delete cascade,
  status        text not null default 'sleeping'
                check (status in ('sleeping', 'awake', 'in_progress', 'completed', 'failed')),
  woke_at       timestamptz,
  progress      real not null default 0 check (progress between 0 and 1),
  mission       jsonb,
  completed_at  timestamptz,
  rank          integer,
  xp_awarded    integer not null default 0,
  updated_at    timestamptz not null default now(),
  primary key (round_id, user_id)
);
create index round_results_user_idx on public.round_results (user_id);

-- ---------------------------------------------------------------------
-- Fonctions d'aide (security definer pour éviter la récursion RLS)
-- ---------------------------------------------------------------------
create or replace function public.are_friends(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.friendships f
    where f.status = 'accepted'
      and least(f.requester_id, f.addressee_id) = least(a, b)
      and greatest(f.requester_id, f.addressee_id) = greatest(a, b)
  );
$$;

-- Lien d'amitié accepté OU demande en attente (pour voir qui nous invite).
create or replace function public.has_friend_link(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.friendships f
    where f.status in ('accepted', 'pending')
      and least(f.requester_id, f.addressee_id) = least(a, b)
      and greatest(f.requester_id, f.addressee_id) = greatest(a, b)
  );
$$;

create or replace function public.is_member(p_competition uuid, p_user uuid, p_accepted_only boolean default false)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.competition_members m
    where m.competition_id = p_competition and m.user_id = p_user
      and (m.status = 'accepted' or (not p_accepted_only and m.status = 'invited'))
  );
$$;

create or replace function public.shares_competition(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.competition_members m1
    join public.competition_members m2 on m2.competition_id = m1.competition_id
    where m1.user_id = a and m2.user_id = b and m1.status <> 'declined' and m2.status <> 'declined'
  );
$$;

-- ---------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------
alter table public.profiles            enable row level security;
alter table public.friendships         enable row level security;
alter table public.competitions        enable row level security;
alter table public.competition_members enable row level security;
alter table public.rounds              enable row level security;
alter table public.round_results       enable row level security;

create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.has_friend_link(id, auth.uid()) or public.shares_competition(id, auth.uid()));
create policy profiles_update_self on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create policy friendships_select on public.friendships for select to authenticated
  using (auth.uid() in (requester_id, addressee_id));

create policy competitions_select on public.competitions for select to authenticated
  using (owner_id = auth.uid() or public.is_member(id, auth.uid()));

create policy members_select on public.competition_members for select to authenticated
  using (public.is_member(competition_id, auth.uid()));

create policy rounds_select on public.rounds for select to authenticated
  using (public.is_member(competition_id, auth.uid(), true));

create policy results_select on public.round_results for select to authenticated
  using (exists (select 1 from public.rounds r where r.id = round_id and public.is_member(r.competition_id, auth.uid(), true)));

-- Les clients ne modifient directement que leur pseudo, avatar et chambre.
revoke insert, update, delete on all tables in schema public from anon, authenticated;
revoke all on all tables in schema public from anon;
grant select on all tables in schema public to authenticated;
grant update (username, avatar, room) on public.profiles to authenticated;

-- ---------------------------------------------------------------------
-- RPC : amis
-- ---------------------------------------------------------------------
create or replace function public.add_friend_by_code(p_code text)
returns public.friendships language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  code text := upper(regexp_replace(coalesce(p_code, ''), '[\s-]', '', 'g'));
  target uuid;
  f public.friendships;
begin
  if me is null then raise exception 'not_authenticated'; end if;
  select id into target from public.profiles where friend_code = code;
  if target is null then raise exception 'friend_code_not_found'; end if;
  if target = me then raise exception 'cannot_add_self'; end if;

  select * into f from public.friendships
   where least(requester_id, addressee_id) = least(me, target)
     and greatest(requester_id, addressee_id) = greatest(me, target)
   for update;

  if f.id is null then
    insert into public.friendships (requester_id, addressee_id) values (me, target) returning * into f;
  elsif f.status = 'pending' and f.addressee_id = me then
    -- L'autre m'avait déjà invité : on accepte directement.
    update public.friendships set status = 'accepted', responded_at = now() where id = f.id returning * into f;
  elsif f.status = 'declined' then
    update public.friendships
       set requester_id = me, addressee_id = target, status = 'pending', created_at = now(), responded_at = null
     where id = f.id returning * into f;
  end if;
  return f;
end $$;

create or replace function public.respond_friend_request(p_request uuid, p_accept boolean)
returns public.friendships language plpgsql security definer set search_path = public as $$
declare f public.friendships;
begin
  update public.friendships
     set status = case when p_accept then 'accepted' else 'declined' end, responded_at = now()
   where id = p_request and addressee_id = auth.uid() and status = 'pending'
  returning * into f;
  if f.id is null then raise exception 'request_not_found'; end if;
  return f;
end $$;

create or replace function public.remove_friend(p_friend uuid)
returns void language sql security definer set search_path = public as $$
  delete from public.friendships
   where least(requester_id, addressee_id) = least(auth.uid(), p_friend)
     and greatest(requester_id, addressee_id) = greatest(auth.uid(), p_friend);
$$;

-- ---------------------------------------------------------------------
-- RPC : compétitions
-- ---------------------------------------------------------------------
create or replace function public.create_competition(
  p_title text, p_mode text, p_hour int, p_minute int, p_weekdays int[], p_mission jsonb,
  p_timezone text, p_invitees uuid[], p_assigned jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  comp uuid;
  invitee uuid;
begin
  if me is null then raise exception 'not_authenticated'; end if;
  if p_mission is null or p_mission ->> 'kind' is null then raise exception 'invalid_mission'; end if;
  if not exists (select 1 from pg_timezone_names where name = p_timezone) then raise exception 'invalid_timezone'; end if;

  insert into public.competitions (owner_id, title, mode, hour, minute, weekdays, mission, timezone)
  values (me, trim(p_title), p_mode, p_hour, p_minute, coalesce(p_weekdays, '{}')::smallint[], p_mission, p_timezone)
  returning id into comp;

  insert into public.competition_members (competition_id, user_id, status, invited_by, responded_at, assigned_mission)
  values (comp, me, 'accepted', me, now(), p_assigned -> me::text);

  foreach invitee in array coalesce(p_invitees, '{}') loop
    if invitee = me then continue; end if;
    if not public.are_friends(me, invitee) then raise exception 'not_friends:%', invitee; end if;
    insert into public.competition_members (competition_id, user_id, status, invited_by, assigned_mission)
    values (comp, invitee, 'invited', me, p_assigned -> invitee::text)
    on conflict do nothing;
  end loop;
  return comp;
end $$;

create or replace function public.invite_to_competition(p_competition uuid, p_user uuid, p_mission jsonb default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_member(p_competition, auth.uid(), true) then raise exception 'not_member'; end if;
  if not public.are_friends(auth.uid(), p_user) then raise exception 'not_friends'; end if;
  insert into public.competition_members (competition_id, user_id, status, invited_by, assigned_mission)
  values (p_competition, p_user, 'invited', auth.uid(), p_mission)
  on conflict (competition_id, user_id) do update
    set status = 'invited', invited_by = excluded.invited_by, invited_at = now(), responded_at = null
    where public.competition_members.status = 'declined';
end $$;

create or replace function public.respond_competition_invite(p_competition uuid, p_accept boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.competition_members
     set status = case when p_accept then 'accepted' else 'declined' end, responded_at = now()
   where competition_id = p_competition and user_id = auth.uid() and status = 'invited';
  if not found then raise exception 'invite_not_found'; end if;
end $$;

create or replace function public.leave_competition(p_competition uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.competitions where id = p_competition and owner_id = auth.uid()) then
    update public.competitions set is_active = false where id = p_competition;
  end if;
  update public.competition_members set status = 'declined', responded_at = now()
   where competition_id = p_competition and user_id = auth.uid();
end $$;

-- ---------------------------------------------------------------------
-- RPC : manches en direct
-- ---------------------------------------------------------------------

-- Ouvre (ou rejoint) la manche du jour et marque l'appelant comme réveillé.
create or replace function public.start_round(p_competition uuid, p_alarm_at timestamptz)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  comp public.competitions;
  rid uuid;
begin
  if not public.is_member(p_competition, me, true) then raise exception 'not_member'; end if;
  select * into comp from public.competitions where id = p_competition and is_active;
  if comp.id is null then raise exception 'competition_inactive'; end if;
  if p_alarm_at > now() + interval '5 minutes' then raise exception 'round_not_started'; end if;
  if p_alarm_at < now() - interval '3 hours' then raise exception 'round_too_old'; end if;

  insert into public.rounds (competition_id, round_day, alarm_at)
  values (p_competition, (p_alarm_at at time zone comp.timezone)::date, p_alarm_at)
  on conflict (competition_id, round_day) do update set competition_id = excluded.competition_id
  returning id into rid;

  insert into public.round_results (round_id, user_id, mission)
  select rid, m.user_id, m.assigned_mission
    from public.competition_members m
   where m.competition_id = p_competition and m.status = 'accepted'
  on conflict do nothing;

  update public.round_results
     set status = 'awake', woke_at = now(), updated_at = now()
   where round_id = rid and user_id = me and status = 'sleeping';
  return rid;
end $$;

create or replace function public.report_progress(p_round uuid, p_progress real, p_mission jsonb default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.round_results rr
     set status = 'in_progress',
         progress = greatest(rr.progress, least(0.99, greatest(0, p_progress))),
         mission = coalesce(p_mission, rr.mission),
         woke_at = coalesce(rr.woke_at, now()),
         updated_at = now()
   where rr.round_id = p_round and rr.user_id = auth.uid()
     and rr.status in ('sleeping', 'awake', 'in_progress')
     and exists (select 1 from public.rounds r where r.id = p_round and r.closed_at is null);
end $$;

-- Termine la mission de l'appelant. Le rang est attribué atomiquement
-- (verrou sur la manche) avec l'heure du serveur. Retourne le rang.
create or replace function public.complete_mission(p_round uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  r public.rounds;
  res public.round_results;
  new_rank int;
  v_xp int;
begin
  select * into r from public.rounds where id = p_round for update;
  if r.id is null then raise exception 'round_not_found'; end if;
  if r.closed_at is not null then raise exception 'round_closed'; end if;
  if now() < r.alarm_at then raise exception 'round_not_started'; end if;

  select * into res from public.round_results where round_id = p_round and user_id = me;
  if res.user_id is null then raise exception 'not_participant'; end if;
  if res.status = 'completed' then return res.rank; end if;
  if res.status = 'failed' then raise exception 'already_failed'; end if;

  select count(*) + 1 into new_rank from public.round_results where round_id = p_round and status = 'completed';

  v_xp := 20 + case when new_rank = 1 then 50 else 0 end
           + case when now() - r.alarm_at <= interval '5 minutes' then 15 else 0 end;

  update public.round_results
     set status = 'completed', progress = 1, completed_at = now(), rank = new_rank,
         woke_at = coalesce(woke_at, now()), xp_awarded = v_xp, updated_at = now()
   where round_id = p_round and user_id = me;

  if new_rank = 1 then
    update public.rounds set winner_id = me where id = p_round;
  end if;
  update public.profiles set xp = profiles.xp + v_xp where id = me;

  -- Tout le monde a terminé : clôture immédiate.
  if not exists (select 1 from public.round_results where round_id = p_round and status not in ('completed', 'failed')) then
    update public.rounds set closed_at = now() where id = p_round;
  end if;
  return new_rank;
end $$;

-- Clôt une manche dont la fenêtre (2 h) est écoulée : les retardataires échouent.
create or replace function public.close_round(p_round uuid)
returns boolean language plpgsql security definer set search_path = public as $$
declare r public.rounds;
begin
  select * into r from public.rounds where id = p_round for update;
  if r.id is null or not public.is_member(r.competition_id, auth.uid(), true) then raise exception 'round_not_found'; end if;
  if r.closed_at is not null then return true; end if;
  if now() < r.alarm_at + interval '2 hours'
     and exists (select 1 from public.round_results where round_id = p_round and status not in ('completed', 'failed')) then
    return false;
  end if;
  update public.round_results set status = 'failed', updated_at = now()
   where round_id = p_round and status not in ('completed', 'failed');
  update public.rounds set closed_at = now() where id = p_round;
  return true;
end $$;

-- ---------------------------------------------------------------------
-- RPC : statistiques et classement entre amis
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
         count(rr.*) filter (where rr.status in ('completed', 'failed')),
         count(rr.*) filter (where rr.rank = 1),
         count(rr.*) filter (where rr.status = 'completed')
    from people
    join public.profiles p on p.id = people.id
    left join public.round_results rr on rr.user_id = p.id
   group by p.id, p.username, p.avatar, p.xp;
$$;

revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;

-- ---------------------------------------------------------------------
-- Temps réel
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.round_results, public.rounds,
      public.friendships, public.competition_members;
  end if;
end $$;
