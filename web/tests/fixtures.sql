-- Données de test : Alice crée un défi et trois liens (valide, révoqué, avec titre piégé).
insert into auth.users (id, email, raw_user_meta_data) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'alice@test.local', '{"username":"alice"}');
select set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-0000-0000-000000000001', false);
set role authenticated;
select public.create_competition('Réveil de champions', 'same_mission', 7, 15, array[2,3,4,5,6],
  '{"kind":"pushups","target":20}'::jsonb, 'Europe/Paris', array[]::uuid[], '{}'::jsonb) as comp \gset
select code as good from public.create_invitation(:'comp', 72, 10) \gset
select code as revoked from public.create_invitation(:'comp', 72, 10) \gset
select public.revoke_invitation(:'revoked');
select public.create_competition('<img src=x onerror="window.__xss=1">', 'first_wins', 6, 0, array[]::int[],
  '{"kind":"math"}'::jsonb, 'Europe/Paris', array[]::uuid[], '{}'::jsonb) as comp2 \gset
select code as evil from public.create_invitation(:'comp2', 72, 10) \gset
reset role;
\pset tuples_only on
\pset format unaligned
\o :outfile
select json_build_object('good', :'good', 'revoked', :'revoked', 'evil', :'evil');
\o
