-- Tests v2 : invitations par lien, abandons, égalités, annulation, heure d'été,
-- suppression de compte, configuration distante. S'exécute après scenario_test.sql.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

create function pg_temp.act_as(u text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', u, false);
$$;
grant execute on function pg_temp.act_as(text) to authenticated;
create temp table ids (k text primary key, v text);
grant all on ids to authenticated, anon;

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000e1', 'e@test', '{"username":"emma"}'),
  ('00000000-0000-0000-0000-0000000000f1', 'f@test', '{"username":"fred"}');

-- ===== Configuration distante lisible sans compte =====
set role anon;
do $$ begin
  assert (select min_supported_version from public.app_config) = '1.0.0';
  begin update public.app_config set latest_version = '9.9.9'; assert false;
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- ===== Heure d'été : la sonnerie suit l'heure locale de la compétition =====
insert into public.competitions (id, owner_id, title, mode, hour, minute, weekdays, mission, timezone)
values ('00000000-0000-0000-0000-0000000000c9', '00000000-0000-0000-0000-00000000000a', 'DST', 'first_wins', 7, 0,
        '{1,2,3,4,5,6,7}', '{"kind":"math"}', 'Europe/Paris');
do $$ begin
  -- Hiver (UTC+1) : 07:00 Paris = 06:00 UTC
  assert public.scheduled_occurrence('00000000-0000-0000-0000-0000000000c9', '2026-03-28 06:30+00') = '2026-03-28 06:00+00', 'hiver';
  -- Lendemain du passage à l'heure d'été (UTC+2) : 07:00 Paris = 05:00 UTC
  assert public.scheduled_occurrence('00000000-0000-0000-0000-0000000000c9', '2026-03-29 05:30+00') = '2026-03-29 05:00+00', 'été';
  -- Avant la sonnerie du jour : c'est celle de la veille
  assert public.scheduled_occurrence('00000000-0000-0000-0000-0000000000c9', '2026-03-29 04:00+00') = '2026-03-28 06:00+00', 'veille';
end $$;
-- Jours de semaine : lundi seulement (2) ; le dimanche 29/03/2026 renvoie le lundi précédent
update public.competitions set weekdays = '{2}' where id = '00000000-0000-0000-0000-0000000000c9';
do $$ begin
  assert public.scheduled_occurrence('00000000-0000-0000-0000-0000000000c9', '2026-03-29 12:00+00') = '2026-03-23 06:00+00', 'lundi';
end $$;

-- ===== Invitations par lien =====
set role authenticated;
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
-- Compétition « en cours » (heure actuelle), sans invité direct
insert into ids select 'comp', public.create_competition('Lien', 'same_mission',
  extract(hour from now() at time zone 'Europe/Paris')::int, extract(minute from now() at time zone 'Europe/Paris')::int,
  array[1,2,3,4,5,6,7], '{"kind":"math","target":3}', 'Europe/Paris', array[]::uuid[])::text;
insert into ids select 'inv', (public.create_invitation((select v::uuid from ids where k = 'comp'), 48, 2)).code;
do $$ begin
  assert (select v from ids where k = 'inv') ~ '^[A-HJKMNP-Z2-9]{10}$', 'format du code';
  assert (select max_uses from public.invitations) = 2;
end $$;

-- Dan (non membre) ne peut pas créer d'invitation
select pg_temp.act_as('00000000-0000-0000-0000-00000000000d');
do $$ begin
  begin perform public.create_invitation((select v::uuid from ids where k = 'comp')); assert false;
  exception when raise_exception then assert sqlerrm = 'not_member'; end;
  assert (select count(*) from public.invitations) = 0, 'invitations invisibles aux autres';
end $$;

-- Aperçu public (page web), sans compte
reset role;
set role anon;
do $$
declare p jsonb := public.get_invite_preview(lower((select v from ids where k = 'inv')));
begin
  assert (p ->> 'valid')::boolean, 'aperçu valide (code insensible à la casse)';
  assert p ->> 'inviter' = 'alice';
  assert p -> 'competition' ->> 'title' = 'Lien';
  assert (p -> 'competition' ->> 'players')::int = 1;
  assert p::text not like '%@%', 'aucun e-mail exposé';
  assert (public.get_invite_preview('AAAAAAAAAA') ->> 'reason') = 'not_found';
  begin perform public.redeem_invitation((select v from ids where k = 'inv')); assert false;
  exception when insufficient_privilege then null; end;
end $$;
reset role;
set role authenticated;

-- Emma utilise le lien : membre + amie d'Alice ; deuxième clic idempotent
select pg_temp.act_as('00000000-0000-0000-0000-0000000000e1');
do $$ begin
  assert public.redeem_invitation((select v from ids where k = 'inv')) = (select v::uuid from ids where k = 'comp');
  assert public.redeem_invitation((select v from ids where k = 'inv')) = (select v::uuid from ids where k = 'comp'), 'idempotent';
  assert exists (select 1 from public.friendships f where f.status = 'accepted'
                  and '00000000-0000-0000-0000-00000000000a' in (f.requester_id, f.addressee_id)
                  and auth.uid() in (f.requester_id, f.addressee_id)), 'amitié créée';
  assert (select count(*) from public.competitions where id = (select v::uuid from ids where k = 'comp')) = 1, 'emma voit le défi';
end $$;
reset role;
do $$ begin assert (select use_count from public.invitations) = 1, 'une seule utilisation consommée'; end $$;
set role authenticated;

-- Emma quitte puis réessaie : refusé (un usage par personne)
select pg_temp.act_as('00000000-0000-0000-0000-0000000000e1');
select public.leave_competition((select v::uuid from ids where k = 'comp'));
do $$ begin
  begin perform public.redeem_invitation((select v from ids where k = 'inv')); assert false;
  exception when raise_exception then assert sqlerrm = 'invite_already_used'; end;
end $$;
-- Fred utilise le 2e et dernier usage, Dan est refusé (plafond atteint)
select pg_temp.act_as('00000000-0000-0000-0000-0000000000f1');
select public.redeem_invitation((select v from ids where k = 'inv'));
select pg_temp.act_as('00000000-0000-0000-0000-00000000000d');
do $$ begin
  begin perform public.redeem_invitation((select v from ids where k = 'inv')); assert false;
  exception when raise_exception then assert sqlerrm = 'invite_exhausted'; end;
end $$;

-- Révocation et expiration
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
insert into ids select 'inv2', (public.create_invitation((select v::uuid from ids where k = 'comp'), 1, 5)).code;
select public.revoke_invitation((select v from ids where k = 'inv2'));
select pg_temp.act_as('00000000-0000-0000-0000-00000000000d');
do $$ begin
  begin perform public.redeem_invitation((select v from ids where k = 'inv2')); assert false;
  exception when raise_exception then assert sqlerrm = 'invite_revoked'; end;
  begin perform public.revoke_invitation((select v from ids where k = 'inv')); assert false, 'seul le créateur révoque';
  exception when raise_exception then assert sqlerrm = 'invite_not_found'; end;
end $$;
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
insert into ids select 'inv3', (public.create_invitation((select v::uuid from ids where k = 'comp'), 1, 5)).code;
reset role;
update public.invitations set expires_at = now() - interval '1 minute' where code = (select v from ids where k = 'inv3');
set role authenticated;
select pg_temp.act_as('00000000-0000-0000-0000-00000000000d');
do $$ begin
  assert (public.get_invite_preview((select v from ids where k = 'inv3')) ->> 'reason') = 'expired';
  begin perform public.redeem_invitation((select v from ids where k = 'inv3')); assert false;
  exception when raise_exception then assert sqlerrm = 'invite_expired'; end;
end $$;

-- ===== Manche : abandon, égalité, journal =====
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
insert into ids select 'round', public.start_round((select v::uuid from ids where k = 'comp'))::text;
select pg_temp.act_as('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  assert public.start_round((select v::uuid from ids where k = 'comp'), '2001-01-01') = (select v::uuid from ids where k = 'round'),
    'heure client ignorée';
end $$;
select public.abandon_round((select v::uuid from ids where k = 'round'));
do $$ begin
  assert (select status from public.round_results where user_id = auth.uid() and round_id = (select v::uuid from ids where k = 'round')) = 'abandoned';
  begin perform public.complete_mission((select v::uuid from ids where k = 'round')); assert false;
  exception when raise_exception then assert sqlerrm = 'already_failed'; end;
end $$;

-- Égalité parfaite : même horodatage = même rang
reset role;
insert into auth.users (id, email, raw_user_meta_data) values ('00000000-0000-0000-0000-0000000000a2', 'x@test', '{"username":"xavier"}');
insert into public.round_results (round_id, user_id, status, completed_at, rank)
values ((select v::uuid from ids where k = 'round'), '00000000-0000-0000-0000-0000000000a2', 'completed', '2030-01-01 07:00:00+00', 1);
do $$ begin
  assert public.rank_at((select v::uuid from ids where k = 'round'), '2030-01-01 07:00:00+00') = 1, 'ex aequo';
  assert public.rank_at((select v::uuid from ids where k = 'round'), '2030-01-01 07:00:00.000001+00') = 2, 'juste après';
end $$;
delete from public.round_results where user_id = '00000000-0000-0000-0000-0000000000a2';
update public.round_results set mission_started_at = now() - interval '3 minutes'
 where round_id = (select v::uuid from ids where k = 'round');
set role authenticated;

select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
do $$ begin
  assert public.complete_mission_v2((select v::uuid from ids where k = 'round'), '{"validator":"arithmetic"}') = 1;
  assert (select status from public.rounds where id = (select v::uuid from ids where k = 'round')) = 'closed', 'clôturée (abandon + fini)';
  assert (select count(*) from public.round_events where round_id = (select v::uuid from ids where k = 'round')
           and kind in ('joined', 'abandoned', 'completed', 'closed')) >= 4, 'journal détaillé';
end $$;
-- Fred, abandon : visible dans le classement comme manche jouée, pas comme victoire
do $$ begin
  assert (select rounds from public.friends_leaderboard() where username = 'fred') = 1;
  assert (select wins from public.friends_leaderboard() where username = 'fred') = 0;
end $$;

-- ===== Annulation =====
select pg_temp.act_as('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  begin perform public.cancel_competition((select v::uuid from ids where k = 'comp')); assert false;
  exception when raise_exception then assert sqlerrm = 'not_owner'; end;
end $$;
select pg_temp.act_as('00000000-0000-0000-0000-00000000000a');
insert into ids select 'inv4', (public.create_invitation((select v::uuid from ids where k = 'comp'))).code;
select public.cancel_competition((select v::uuid from ids where k = 'comp'));
do $$ begin
  assert (select status from public.competitions where id = (select v::uuid from ids where k = 'comp')) = 'cancelled';
  assert (select revoked_at is not null from public.invitations where code = (select v from ids where k = 'inv4')), 'liens révoqués';
  begin perform public.start_round((select v::uuid from ids where k = 'comp')); assert false;
  exception when raise_exception then assert sqlerrm = 'competition_inactive'; end;
end $$;

-- ===== Suppression de compte =====
select pg_temp.act_as('00000000-0000-0000-0000-0000000000e1');
select public.delete_my_account();
reset role;
do $$ begin
  assert not exists (select 1 from auth.users where id = '00000000-0000-0000-0000-0000000000e1');
  assert not exists (select 1 from public.profiles where id = '00000000-0000-0000-0000-0000000000e1');
  assert not exists (select 1 from public.friendships where '00000000-0000-0000-0000-0000000000e1' in (requester_id, addressee_id));
end $$;

-- ===== Fonctions internes non appelables =====
set role authenticated;
do $$ begin
  begin perform public.log_round_event(null, null, 'joined'); assert false;
  exception when insufficient_privilege then null; end;
end $$;
reset role;

\echo 'TESTS SQL V2 PASSÉS'
