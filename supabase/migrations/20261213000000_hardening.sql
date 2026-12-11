-- =====================================================================
-- Durcissement (audit de sécurité v2)
-- Les fonctions internes ne doivent pas être appelables directement via l'API
-- (PostgREST expose toute fonction du schéma public exécutable par le rôle).
-- Elles restent utilisables par les fonctions RPC `security definer` (propriétaire).
-- Exception : is_member, has_friend_link, shares_competition, utilisées par les
-- politiques RLS (évaluées avec les droits de l'appelant) — elles ne renvoient
-- qu'un booléen pour des UUID impossibles à deviner.
-- =====================================================================

revoke execute on function public.rank_at(uuid, timestamptz)              from public, anon, authenticated;
revoke execute on function public.scheduled_occurrence(uuid, timestamptz) from public, anon, authenticated;
revoke execute on function public.generate_invite_code()                  from public, anon, authenticated;
revoke execute on function public.generate_friend_code()                  from public, anon, authenticated;
revoke execute on function public.handle_new_user()                       from public, anon, authenticated;
revoke execute on function public.min_mission_seconds(jsonb)              from public, anon, authenticated;
revoke execute on function public.are_friends(uuid, uuid)                 from public, anon, authenticated;

-- Sur Supabase, les nouvelles fonctions sont exécutables par anon par défaut :
-- les futures migrations n'ouvrent donc rien sans le vouloir.
-- (PUBLIC ne peut être retiré que globalement ; anon l'est au niveau du schéma, comme Supabase le configure.)
alter default privileges revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from anon;

-- Compatibilité : version d'API annoncée aux apps (voir RemoteAppConfig / UpdatePolicy).
update public.app_config set api_version = 2 where api_version < 2;
