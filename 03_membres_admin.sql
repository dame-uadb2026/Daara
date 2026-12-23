-- =============================================================================
-- DAARA — Fichier 03 : liste des membres d'un Daara (page « Utilisateurs et rôles »)
-- À exécuter APRÈS 01b_schema_enfants_7_tables.sql (ou 01_schema_daara.sql). Une seule fois.
-- =============================================================================
-- Pourquoi : les e-mails sont dans auth.users, que l'application ne peut pas lire directement.
-- Cette fonction renvoie la liste des membres d'UN Daara, uniquement à ses administrateurs.
-- Déjà fait (rien à ajouter) : public.add_member (ajout / changement de rôle) existe dans 01b / 01 ;
-- le retrait et l'activation passent par la table memberships, protégée par la RLS.
-- Aucun compte n'est créé ici : les comptes se créent dans Supabase (Authentication > Users > Invite user).
-- =============================================================================
begin;

create or replace function public.list_members(p_daara uuid)
returns table (membership_id uuid, user_id uuid, email text, role text, active boolean,
               teacher_id uuid, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  -- Réservé aux administrateurs actifs de CE Daara (contrôle fait par la base, pas par l'interface).
  if not exists (select 1 from public.memberships m
                  where m.daara_id = p_daara and m.user_id = auth.uid() and m.active and m.role = 'admin') then
    raise exception 'Réservé aux administrateurs de ce Daara' using errcode = '42501';
  end if;
  return query
    select m.id, m.user_id, u.email::text, m.role, m.active, m.teacher_id, m.created_at
      from public.memberships m
      join auth.users u on u.id = m.user_id
     where m.daara_id = p_daara
     order by m.created_at, u.email;
end $$;

revoke all on function public.list_members(uuid) from public, anon;
grant execute on function public.list_members(uuid) to authenticated;

-- Vérification : la fonction existe, n'est pas appelable par "anon", et l'est par "authenticated".
do $$
begin
  if has_function_privilege('anon', 'public.list_members(uuid)', 'execute') then
    raise exception 'anon peut appeler list_members';
  end if;
  if not has_function_privilege('authenticated', 'public.list_members(uuid)', 'execute') then
    raise exception 'authenticated ne peut pas appeler list_members';
  end if;
end $$;

commit;
-- Résultat attendu : « Success. No rows returned ».
