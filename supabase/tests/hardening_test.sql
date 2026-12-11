-- Les fonctions internes ne sont plus appelables par les rôles clients.
\set ON_ERROR_STOP on
do $$
declare f text; r text; ok boolean;
begin
  foreach r in array array['anon', 'authenticated'] loop
    foreach f in array array['public.rank_at(uuid,timestamptz)', 'public.scheduled_occurrence(uuid,timestamptz)',
                             'public.generate_invite_code()', 'public.generate_friend_code()',
                             'public.min_mission_seconds(jsonb)', 'public.are_friends(uuid,uuid)',
                             'public.log_round_event(uuid,uuid,text,jsonb)'] loop
      assert not has_function_privilege(r, f, 'execute'), format('%s peut exécuter %s', r, f);
    end loop;
  end loop;
  -- Les RPC publiques restent accessibles.
  assert has_function_privilege('authenticated', 'public.redeem_invitation(text)', 'execute');
  assert has_function_privilege('authenticated', 'public.complete_mission_v2(uuid,jsonb)', 'execute');
  assert has_function_privilege('anon', 'public.get_invite_preview(text)', 'execute');
  assert not has_function_privilege('anon', 'public.redeem_invitation(text)', 'execute');
  -- Aucune table modifiable directement par un client (sauf pseudo/avatar/chambre du profil).
  select bool_and(not has_table_privilege('authenticated', c.oid, 'INSERT')
              and not has_table_privilege('authenticated', c.oid, 'DELETE')
              and not has_table_privilege('anon', c.oid, 'SELECT') or c.relname = 'app_config')
    into ok from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind = 'r' and c.relname <> 'ids';
  assert ok, 'une table est modifiable ou lisible par un client';
  assert not has_column_privilege('authenticated', 'public.profiles', 'xp', 'UPDATE'), 'xp modifiable';
  assert has_column_privilege('authenticated', 'public.profiles', 'username', 'UPDATE');
  -- RLS activée partout.
  assert not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                      where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity and c.relname <> 'ids'),
         'table sans RLS';
  -- Une fonction créée plus tard n'est pas exécutable par anon.
  create function public.tmp_probe() returns int language sql as 'select 1';
  assert not has_function_privilege('anon', 'public.tmp_probe()', 'execute'), 'privilèges par défaut trop larges';
  drop function public.tmp_probe();
  raise notice 'TESTS DE DURCISSEMENT PASSÉS';
end $$;
