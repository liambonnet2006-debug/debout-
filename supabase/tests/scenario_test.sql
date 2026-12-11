-- Scénario de bout en bout : 3 joueurs, amis, compétition, manche, classement.
-- Lancer avec : supabase/tests/run.sh
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

-- Utilisateurs (le trigger crée les profils)
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'a@test', '{"username":"alice"}'),
  ('00000000-0000-0000-0000-00000000000b', 'b@test', '{"username":"bob"}'),
  ('00000000-0000-0000-0000-00000000000c', 'c@test', '{"username":"ALICE"}'),  -- pseudo pris (insensible à la casse)
  ('00000000-0000-0000-0000-00000000000d', 'd@test', '{"username":"dan"}');

do $$ begin
  assert (select count(*) from public.profiles) = 4, 'profils créés';
  assert (select username from public.profiles where id = '00000000-0000-0000-0000-00000000000c') like 'joueur\_%', 'pseudo dupliqué remplacé';
  assert (select bool_and(friend_code ~ '^[A-HJKMNP-Z2-9]{8}$') from public.profiles), 'codes amis valides';
end $$;

-- Helper : agir en tant qu'utilisateur
create function pg_temp.act_as(u text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', u, false);
$$;
grant execute on function pg_temp.act_as(text) to authenticated;

-- Codes amis accessibles au test
create temp table codes as select id, friend_code from public.profiles;
grant select on codes to authenticated;

set role authenticated;

-- ===== Amis =====
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
-- Alice ne voit que son propre profil
do $$ begin assert (select count(*) from public.profiles) = 1, 'RLS profils: seulement soi'; end $$;
-- Alice ne peut pas modifier son XP directement
do $$ begin
  begin update public.profiles set xp = 9999; assert false, 'update xp aurait dû échouer';
  exception when insufficient_privilege then null; end;
end $$;
-- Mais peut modifier son avatar
update public.profiles set avatar = '{"outfit":"#FF7A45"}' where id = auth.uid();

-- Ajout de bob et chloé (c) par code ; code formaté avec tiret et minuscules
select status from public.add_friend_by_code((select lower(substr(friend_code,1,4) || '-' || substr(friend_code,5,4)) from codes where id = '00000000-0000-0000-0000-00000000000b'));
select status from public.add_friend_by_code((select friend_code from codes where id = '00000000-0000-0000-0000-00000000000c'));
do $$ begin
  begin perform public.add_friend_by_code((select friend_code from codes where id = auth.uid())); assert false;
  exception when raise_exception then assert sqlerrm = 'cannot_add_self'; end;
  begin perform public.add_friend_by_code('ZZZZZZZZ'); assert false;
  exception when raise_exception then assert sqlerrm = 'friend_code_not_found'; end;
end $$;

-- Bob accepte ; chloé accepte en ajoutant Alice à son tour (acceptation implicite)
select pg_temp.act_as('00000000-0000-0000-0000-00000000000b');
do $$ begin assert (select count(*) from public.profiles) = 2, 'bob voit qui l''invite'; end $$;
select status from public.respond_friend_request((select id from public.friendships where addressee_id = auth.uid()), true);
select pg_temp.act_as('00000000-0000-0000-0000-00000000000c');
do $$ begin
  assert (public.add_friend_by_code((select friend_code from codes where id = '00000000-0000-0000-0000-00000000000a'))).status = 'accepted',
    'invitation croisée = acceptation';
end $$;

-- Dan n'est pas ami : il ne voit personne
select pg_temp.act_as('00000000-0000-0000-0000-00000000000d');
do $$ begin assert (select count(*) from public.profiles) = 1; assert (select count(*) from public.friendships) = 0; end $$;

-- ===== Compétition =====
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
do $$ begin assert (select count(*) from public.profiles) = 3, 'Alice voit ses 2 amis'; end $$;

-- Inviter Dan (non ami) est refusé
do $$ begin
  begin
    perform public.create_competition('Test', 'first_wins', 7, 0, array[1,2,3,4,5,6,7], '{"kind":"math","target":3}',
      'Europe/Paris', array['00000000-0000-0000-0000-00000000000d']::uuid[]);
    assert false;
  exception when raise_exception then assert sqlerrm like 'not_friends%'; end;
end $$;

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
-- Réveil programmé « maintenant » (heure de Paris) pour pouvoir jouer la manche pendant le test.
insert into ids select 'comp', public.create_competition('Les lève-tôt', 'custom',
  extract(hour from now() at time zone 'Europe/Paris')::int, extract(minute from now() at time zone 'Europe/Paris')::int,
  array[1,2,3,4,5,6,7], '{"kind":"math","target":3}',
  'Europe/Paris', array['00000000-0000-0000-0000-00000000000b','00000000-0000-0000-0000-00000000000c']::uuid[],
  '{"00000000-0000-0000-0000-00000000000b": {"kind":"pushups","target":20}}');

-- Bob accepte, Chloé refuse
select pg_temp.act_as('00000000-0000-0000-0000-00000000000b');
do $$ begin assert (select count(*) from public.competitions) = 1, 'invité voit la compétition'; end $$;
select public.respond_competition_invite((select v from ids where k = 'comp'), true);
select pg_temp.act_as('00000000-0000-0000-0000-00000000000c');
select public.respond_competition_invite((select v from ids where k = 'comp'), false);
do $$ begin assert (select count(*) from public.competitions) = 0, 'refus = plus d''accès'; end $$;

-- ===== Manche =====
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
-- L'heure envoyée par le client est ignorée : le serveur calcule la sonnerie.
insert into ids select 'round', public.start_round((select v from ids where k = 'comp'), now() - interval '1 minute');

select pg_temp.act_as('00000000-0000-0000-0000-00000000000b');
do $$ begin
  assert public.start_round((select v from ids where k = 'comp'), now() - interval '1 minute') = (select v from ids where k = 'round'),
    'même manche pour les deux joueurs';
  assert (select count(*) from public.round_results where round_id = (select v from ids where k = 'round')) = 2, '2 participants (chloé exclue)';
  assert (select mission ->> 'kind' from public.round_results where user_id = auth.uid()) = 'pushups', 'mission assignée';
end $$;
select public.report_progress((select v from ids where k = 'round'), 0.5);
select public.report_progress((select v from ids where k = 'round'), 0.2);  -- ne régresse pas
do $$ begin
  assert (select progress from public.round_results where user_id = auth.uid()) = 0.5;
  assert (select status from public.round_results where user_id = auth.uid()) = 'in_progress';
end $$;

-- Bob a commencé sa mission il y a 5 min (simulé) ; Alice tente de tricher.
reset role;
update public.round_results set mission_started_at = now() - interval '5 minutes'
 where user_id = '00000000-0000-0000-0000-00000000000b';
set role authenticated;
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
select public.start_mission((select v from ids where k = 'round'), '{"kind":"pushups","target":30}');
do $$ begin
  begin perform public.complete_mission((select v from ids where k = 'round')); assert false, '30 pompes en 0 s refusées';
  exception when raise_exception then assert sqlerrm = 'implausible_completion'; end;
  assert (select status from public.round_results where user_id = auth.uid()) = 'in_progress';
end $$;
reset role;
update public.round_results set mission_started_at = now() - interval '2 minutes'
 where user_id = '00000000-0000-0000-0000-00000000000a';
set role authenticated;
select pg_temp.act_as('00000000-0000-0000-0000-00000000000b');

-- Bob termine premier
do $$ begin assert public.complete_mission((select v from ids where k = 'round')) = 1, 'bob rang 1'; end $$;
do $$ begin assert public.complete_mission((select v from ids where k = 'round')) = 1, 'idempotent'; end $$;

select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
do $$ begin
  assert (select status from public.round_results where user_id = '00000000-0000-0000-0000-00000000000b') = 'completed', 'alice voit bob en temps réel';
  assert public.complete_mission((select v from ids where k = 'round')) = 2, 'alice rang 2';
  assert (select winner_id from public.rounds) = '00000000-0000-0000-0000-00000000000b', 'vainqueur';
  assert (select closed_at is not null from public.rounds), 'clôture auto quand tous ont fini';
end $$;

-- Classement
do $$
declare b record;
begin
  select * into b from public.friends_leaderboard() where username = 'bob';
  assert b.wins = 1 and b.rounds = 1 and b.completions = 1, 'stats bob';
  assert b.xp = 85, 'xp bob = 20 + 50 + 15';
  assert (select xp from public.friends_leaderboard() where username = 'alice') = 35, 'xp alice = 20 + 15';
  assert (select count(*) from public.friends_leaderboard()) = 3, 'alice + 2 amis';
end $$;

-- Dan ne voit pas la manche
select pg_temp.act_as('00000000-0000-0000-0000-00000000000d');
do $$ begin assert (select count(*) from public.rounds) = 0 and (select count(*) from public.round_results) = 0; end $$;

-- ===== Clôture par expiration =====
reset role;
with r as (
  insert into public.rounds (competition_id, round_day, alarm_at)
  values ((select v from ids where k = 'comp'), current_date - 1, now() - interval '3 hours') returning id)
insert into ids select 'round2', id from r;
insert into public.round_results (round_id, user_id, status)
select (select v from ids where k = 'round2'), u, 'awake'
  from unnest(array['00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-00000000000b']::uuid[]) u;
set role authenticated;
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
do $$ begin
  assert public.close_round((select v from ids where k = 'round2')), 'clôture après 2 h';
  assert (select count(*) from public.round_results where round_id = (select v from ids where k = 'round2') and status = 'failed') = 2;
  begin perform public.complete_mission((select v from ids where k = 'round2')); assert false;
  exception when raise_exception then assert sqlerrm = 'round_closed'; end;
end $$;

-- Anonyme : aucun accès
reset role;
set role anon;
do $$ begin
  begin perform count(*) from public.profiles; assert false;
  exception when insufficient_privilege then null; end;
  begin perform public.add_friend_by_code('AAAAAAAA'); assert false;
  exception when insufficient_privilege then null; end;
end $$;
reset role;

\echo 'TOUS LES TESTS SQL SONT PASSÉS'
