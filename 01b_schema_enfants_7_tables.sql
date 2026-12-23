-- =============================================================================
-- DAARA — MODULE ENFANTS : schéma des 7 tables utilisées par l'application
--   daaras · memberships · levels · guardians · children · child_guardians · child_level_history
-- Supabase / PostgreSQL 15 ou plus — à coller en une seule fois dans le SQL Editor.
-- =============================================================================
--
-- ✅ DÉJÀ FAIT — À NE PAS RÉPÉTER
--    Ces 7 tables (et 10 autres) sont déjà définies dans « 01_schema_daara.sql », livré plus tôt.
--    • Si vous avez déjà exécuté 01_schema_daara.sql avec succès : N'EXÉCUTEZ PAS ce fichier.
--    • Ce fichier sert quand on veut ne créer QUE ce dont l'application a besoin aujourd'hui.
--      (Le script s'arrête avec un message clair si les tables existent déjà.)
--    • N'exécutez jamais les deux sur le même projet. Pour changer de script sur un projet de TEST :
--      lancez d'abord « 99_reset_TEST_UNIQUEMENT.sql ».
--
-- ⚠️ ÉCARTS ASSUMÉS PAR RAPPORT À 01_schema_daara.sql (ce qui ne correspond pas encore au projet)
--    1. Pas de table « teachers » (le module Enseignants reste dans le stockage local) :
--       memberships.teacher_id est conservée (l'application la lit) mais SANS clé étrangère pour l'instant.
--    2. Pas de table « import_batches » ni de colonnes « import_batch_id » : l'application migre les enfants
--       locaux avec des identifiants déterministes (UUID v5), sans lot d'import.
--    3. Pas de tables séances / passages / fautes / validations / catégories / Coran : modules encore locaux.
--       Le déclencheur « enfants » vérifie les séances seulement si la table existe (voir section 5).
--    4. « 02_tests_securite.sql » ne s'applique PAS à ce schéma réduit (il utilise teachers, séances, etc.).
--    5. Privilèges : seules ces 7 tables sont touchées (pas de « revoke » général sur le schéma public).
--
-- Décisions de droits (identiques à 01) :
--    • Administrateur : tous les droits sur son Daara.
--    • Enseignant     : consultation seulement (enfants, parents, niveaux, historique).
--    • Personne ne peut s'attribuer le rôle administrateur (voir section 6.3 et le déclencheur 5.5).
--
-- Sommaire
--   0. Garde-fou        4. Fonctions utilitaires     7. Privilèges
--   1. Schéma interne   5. Déclencheurs              8. Amorçage et ajout de membres
--   2. (réservé)        6. RLS et politiques         9. Vérifications finales
--   3. Tables
-- =============================================================================

begin;

-- =============================================================================
-- 0. GARDE-FOU : refuse de s'exécuter si le schéma existe déjà
-- =============================================================================
do $$
begin
  if to_regclass('public.children') is not null or to_regclass('public.daaras') is not null then
    raise exception 'Les tables Daara existent déjà (01_schema_daara.sql déjà exécuté ?). Rien à faire : n''exécutez pas ce script.';
  end if;
end $$;

-- =============================================================================
-- 1. SCHÉMA INTERNE "app" : fonctions non exposées par l'API (seul "public" l'est)
-- =============================================================================
create schema if not exists app;

-- =============================================================================
-- 3. TABLES
-- Convention multi-Daara : chaque table métier porte daara_id et une contrainte unique (id, daara_id).
-- Les clés étrangères sont COMPOSITES (xxx_id, daara_id) : relier deux Daaras différents est impossible.
-- =============================================================================

-- ---- 3.1 Daaras
create table public.daaras (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (btrim(name) <> ''),
  address     text,
  phone       text,
  logo_url    text,
  timezone    text not null default 'Africa/Dakar',                 -- définit « aujourd'hui » pour les contrôles de dates
  review_days smallint not null default 30 check (review_days between 1 and 365),  -- délai « À réviser » (modules suivants)
  alert_days  smallint not null default 7  check (alert_days  between 1 and 365),  -- seuil « sans récitation » (modules suivants)
  created_by  uuid references auth.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- ---- 3.2 Niveaux (Ijji, Boolé, Avancé au départ ; configurables)
create table public.levels (
  id         uuid primary key default gen_random_uuid(),
  daara_id   uuid not null references public.daaras(id) on delete cascade,
  name       text not null check (btrim(name) <> ''),
  sort_order integer not null default 0,                -- ordre d'affichage
  active     boolean not null default true,             -- désactivé = plus proposé, historique conservé
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, daara_id)
);
create unique index levels_name_uq on public.levels (daara_id, lower(btrim(name)));

-- ---- 3.3 Utilisateurs et rôles (un compte peut appartenir à plusieurs Daaras)
create table public.memberships (
  id         uuid primary key default gen_random_uuid(),
  daara_id   uuid not null references public.daaras(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  role       text not null check (role in ('admin','teacher')),
  teacher_id uuid,          -- fiche enseignant liée (facultatif). Lue par l'application.
                            -- Clé étrangère à ajouter avec la table « teachers » (étape Enseignants) :
                            --   alter table public.memberships add foreign key (teacher_id, daara_id)
                            --     references public.teachers (id, daara_id);
  active     boolean not null default true,
  created_at timestamptz not null default now(),
  unique (daara_id, user_id)
);
create index memberships_user_idx on public.memberships (user_id) where active;

-- ---- 3.4 Parents / tuteurs (une personne peut être liée à plusieurs enfants : fratries)
create table public.guardians (
  id          uuid primary key default gen_random_uuid(),
  daara_id    uuid not null references public.daaras(id) on delete cascade,
  full_name   text not null check (btrim(full_name) <> ''),
  phone       text,
  archived_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (id, daara_id)
);

-- ---- 3.5 Enfants
create table public.children (
  id               uuid primary key default gen_random_uuid(),
  daara_id         uuid not null references public.daaras(id) on delete cascade,
  last_name        text not null check (btrim(last_name) <> ''),
  first_name       text not null check (btrim(first_name) <> ''),
  birth_date       date not null,
  address          text,
  enrolled_on      date not null,                         -- date d'inscription
  status           text not null default 'active' check (status in ('active','inactive','left')), -- Actif / Inactif / Sorti
  entry_level_id   uuid not null,                         -- niveau à l'entrée (non modifiable)
  current_level_id uuid not null,                         -- MAINTENU PAR LA BASE depuis l'historique
  archived_at      timestamptz,                           -- archivage (aucune suppression physique)
  circumcised      boolean,                               -- circoncis : true = oui, false = non, NULL = non renseigné
  origin_school    text check (origin_school is null or char_length(btrim(origin_school)) between 1 and 120), -- établissement d'origine (facultatif)
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  check (enrolled_on >= birth_date),
  unique (id, daara_id),
  foreign key (entry_level_id,   daara_id) references public.levels(id, daara_id),
  foreign key (current_level_id, daara_id) references public.levels(id, daara_id)
);
create index children_list_idx  on public.children (daara_id, archived_at, status);
create index children_name_idx  on public.children (daara_id, lower(last_name), lower(first_name));
create index children_level_idx on public.children (daara_id, current_level_id);

-- ---- 3.6 Liens enfant ↔ parent/tuteur (père, mère, tuteur, personne à contacter)
create table public.child_guardians (
  child_id           uuid not null,
  guardian_id        uuid not null,
  daara_id           uuid not null references public.daaras(id) on delete cascade,
  relation           text not null check (relation in ('father','mother','guardian','emergency')),
  is_primary_contact boolean not null default false,      -- porte le numéro de téléphone principal
  primary key (child_id, guardian_id, relation),          -- cible de « on_conflict » côté application
  foreign key (child_id,    daara_id) references public.children(id, daara_id)  on delete cascade,
  foreign key (guardian_id, daara_id) references public.guardians(id, daara_id)
);
-- Au plus un père, une mère, un tuteur par enfant ; un seul contact principal.
create unique index child_guardians_rel_uq     on public.child_guardians (child_id, relation)
  where relation in ('father','mother','guardian');
create unique index child_guardians_primary_uq on public.child_guardians (child_id) where is_primary_contact;
create index child_guardians_guardian_idx      on public.child_guardians (guardian_id);

-- ---- 3.7 Historique des niveaux (jamais modifié ni supprimé par l'application)
create table public.child_level_history (
  id            uuid primary key default gen_random_uuid(),
  seq           bigint generated always as identity,       -- ordre d'insertion (départage les dates égales)
  daara_id      uuid not null references public.daaras(id) on delete cascade,
  child_id      uuid not null,
  from_level_id uuid,                                      -- NULL = niveau d'entrée
  to_level_id   uuid not null,
  changed_on    date not null,
  note          text,                                      -- observation / décision de l'enseignant
  changed_by    uuid references auth.users(id) on delete set null default auth.uid(),
  created_at    timestamptz not null default now(),
  check (from_level_id is null or from_level_id <> to_level_id),
  foreign key (child_id,      daara_id) references public.children(id, daara_id) on delete cascade,
  foreign key (from_level_id, daara_id) references public.levels(id, daara_id),
  foreign key (to_level_id,   daara_id) references public.levels(id, daara_id)
);
create unique index child_level_entry_uq   on public.child_level_history (child_id) where from_level_id is null;
create index child_level_history_idx       on public.child_level_history (child_id, changed_on desc, seq desc);

-- =============================================================================
-- 4. FONCTIONS UTILITAIRES (schéma interne "app")
-- SECURITY DEFINER + search_path vide : elles lisent les tables sans être bloquées par la RLS
-- (donc sans récursion dans les politiques) et ne peuvent pas être détournées.
-- =============================================================================

-- Daaras dont l'utilisateur connecté est membre actif
create function app.my_daaras() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select m.daara_id from public.memberships m where m.user_id = auth.uid() and m.active
$$;

-- Daaras dont l'utilisateur connecté est administrateur actif
create function app.my_admin_daaras() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select m.daara_id from public.memberships m
  where m.user_id = auth.uid() and m.active and m.role = 'admin'
$$;

-- « Aujourd'hui » dans le fuseau du Daara
create function app.today(p_daara uuid) returns date
language sql stable security definer set search_path = '' as $$
  select (now() at time zone d.timezone)::date from public.daaras d where d.id = p_daara
$$;

-- Qui peut inscrire / modifier / archiver les enfants et leurs parents ? Par défaut : les administrateurs.
-- Pour ouvrir aux enseignants, remplacer le corps par :  select p_daara in (select app.my_daaras())
create function app.can_manage_children(p_daara uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_daara in (select app.my_admin_daaras())
$$;

-- =============================================================================
-- 5. DÉCLENCHEURS (intégrité et cohérence des dates, appliqués à tous les accès)
-- =============================================================================

-- 5.1 updated_at automatique
create function app.touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;

-- 5.2 Une ligne ne change jamais de Daara
create function app.forbid_daara_change() returns trigger language plpgsql as $$
begin raise exception 'Le Daara d''une ligne ne peut pas être modifié' using errcode = '23514'; end $$;

do $$
declare t text;
begin
  foreach t in array array['daaras','levels','guardians','children'] loop
    execute format('create trigger %I before update on public.%I for each row execute function app.touch_updated_at()',
                   t || '_touch', t);
  end loop;
  foreach t in array array['memberships','levels','guardians','child_guardians','children','child_level_history'] loop
    execute format('create trigger %I before update on public.%I for each row when (old.daara_id is distinct from new.daara_id) execute function app.forbid_daara_change()',
                   t || '_no_daara_change', t);
  end loop;
end $$;

-- 5.3 Enfants : dates cohérentes, niveau d'entrée figé, niveau actuel initialisé
create function app.children_before_write() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_today date := app.today(new.daara_id); v_first_session date; v_first_change date;
begin
  if tg_op = 'INSERT' then
    new.current_level_id := new.entry_level_id;
  elsif new.entry_level_id is distinct from old.entry_level_id then
    raise exception 'Le niveau d''entrée ne peut pas être modifié' using errcode = '23514';
  end if;
  if new.birth_date > v_today then
    raise exception 'La date de naissance ne peut pas être dans le futur' using errcode = '23514';
  end if;
  if new.enrolled_on > v_today then
    raise exception 'La date d''inscription ne peut pas être dans le futur' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' then
    if new.enrolled_on is distinct from old.enrolled_on then
      -- Les séances n'existent pas encore dans ce schéma réduit : contrôle actif seulement si la table existe.
      if to_regclass('public.recitation_sessions') is not null then
        execute 'select min(session_date) from public.recitation_sessions where child_id = $1'
          into v_first_session using new.id;
        if v_first_session is not null and new.enrolled_on > v_first_session then
          raise exception 'L''inscription ne peut pas être postérieure à la première récitation (%)', v_first_session
            using errcode = '23514';
        end if;
      end if;
      select min(h.changed_on) into v_first_change
        from public.child_level_history h where h.child_id = new.id and h.from_level_id is not null;
      if v_first_change is not null and new.enrolled_on > v_first_change then
        raise exception 'L''inscription ne peut pas être postérieure au premier changement de niveau (%)', v_first_change
          using errcode = '23514';
      end if;
    end if;
  end if;
  return new;
end $$;
create trigger children_check before insert or update on public.children
  for each row execute function app.children_before_write();

-- Création automatique de la ligne « niveau d'entrée » dans l'historique
create function app.children_after_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.child_level_history (daara_id, child_id, from_level_id, to_level_id, changed_on, note)
  values (new.daara_id, new.id, null, new.entry_level_id, new.enrolled_on, 'Niveau à l''entrée');
  return null;
end $$;
create trigger children_entry_history after insert on public.children
  for each row execute function app.children_after_insert();

-- Si la date d'inscription change, la ligne d'entrée de l'historique suit
create function app.children_after_update() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.enrolled_on is distinct from old.enrolled_on then
    update public.child_level_history set changed_on = new.enrolled_on
     where child_id = new.id and from_level_id is null;
  end if;
  return null;
end $$;
create trigger children_sync_entry_date after update on public.children
  for each row execute function app.children_after_update();

-- 5.4 Historique des niveaux : chaîne cohérente (ancien niveau = niveau actuel, dates ordonnées)
create function app.history_before_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_enrolled date; v_last public.child_level_history%rowtype; v_has boolean;
begin
  select c.enrolled_on into v_enrolled from public.children c where c.id = new.child_id;
  select * into v_last from public.child_level_history h
   where h.child_id = new.child_id order by h.changed_on desc, h.seq desc limit 1;
  v_has := found;
  if new.changed_on > app.today(new.daara_id) then
    raise exception 'La date du changement ne peut pas être dans le futur' using errcode = '23514';
  end if;
  if v_enrolled is not null and new.changed_on < v_enrolled then
    raise exception 'Le changement ne peut pas précéder l''inscription (%)', v_enrolled using errcode = '23514';
  end if;
  if new.from_level_id is null then
    if v_has then raise exception 'Le niveau d''entrée existe déjà' using errcode = '23514'; end if;
  else
    if not v_has then raise exception 'Niveau d''entrée manquant' using errcode = '23514'; end if;
    if new.from_level_id <> v_last.to_level_id then
      raise exception 'L''ancien niveau doit être le niveau actuel de l''enfant' using errcode = '23514';
    end if;
    if new.changed_on < v_last.changed_on then
      raise exception 'La date ne peut pas précéder le dernier changement (%)', v_last.changed_on
        using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
create trigger history_check before insert on public.child_level_history
  for each row execute function app.history_before_insert();

-- Le niveau actuel de l'enfant est TOUJOURS le dernier niveau de l'historique
create function app.history_sync_current() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_child uuid := coalesce(new.child_id, old.child_id);
begin
  update public.children c
     set current_level_id = (select h.to_level_id from public.child_level_history h
                              where h.child_id = v_child order by h.changed_on desc, h.seq desc limit 1)
   where c.id = v_child;
  return null;
end $$;
create trigger history_sync after insert or update or delete on public.child_level_history
  for each row execute function app.history_sync_current();

-- 5.5 Appartenances : protections contre l'élévation de droits et la perte du dernier administrateur
create function app.memberships_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_leaving boolean;
begin
  if tg_op = 'UPDATE' then
    -- Le compte rattaché à une appartenance ne change jamais.
    if new.user_id is distinct from old.user_id then
      raise exception 'Le compte d''une appartenance ne peut pas être modifié' using errcode = '42501';
    end if;
    -- Défense en profondeur : personne ne s'attribue lui-même le rôle administrateur
    -- (auth.uid() est nul dans le SQL Editor : l'amorçage et la maintenance restent possibles).
    if auth.uid() is not null and new.user_id = auth.uid() and new.role = 'admin' and old.role <> 'admin' then
      raise exception 'Vous ne pouvez pas vous attribuer vous-même le rôle administrateur' using errcode = '42501';
    end if;
    v_leaving := (new.role <> 'admin' or not new.active);
  else
    v_leaving := true;                                   -- suppression
  end if;
  -- Un Daara conserve toujours au moins un administrateur actif.
  if old.role = 'admin' and old.active and v_leaving
     and exists (select 1 from public.daaras d where d.id = old.daara_id)
     and not exists (select 1 from public.memberships m
                      where m.daara_id = old.daara_id and m.id <> old.id and m.role = 'admin' and m.active) then
    raise exception 'Un Daara doit toujours conserver au moins un administrateur actif' using errcode = '23514';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
create trigger memberships_guard before update or delete on public.memberships
  for each row execute function app.memberships_guard();

-- =============================================================================
-- 6. SÉCURITÉ : ROW LEVEL SECURITY (RLS)
-- Principe : tout est refusé par défaut ; chaque politique ouvre un droit précis.
-- Le rôle "anon" (visiteur non connecté) n'a aucun accès.
-- =============================================================================
alter table public.daaras              enable row level security;
alter table public.memberships         enable row level security;
alter table public.levels              enable row level security;
alter table public.guardians           enable row level security;
alter table public.children            enable row level security;
alter table public.child_guardians     enable row level security;
alter table public.child_level_history enable row level security;

-- 6.1 Daaras : tout membre lit ; l'administrateur modifie. Aucune politique d'insertion ni de suppression :
--     un Daara se crée uniquement par app.bootstrap_daara (SQL Editor).
create policy daaras_select on public.daaras for select to authenticated
  using (id in (select app.my_daaras()));
create policy daaras_update on public.daaras for update to authenticated
  using (id in (select app.my_admin_daaras()))
  with check (id in (select app.my_admin_daaras()));

-- 6.2 Niveaux : lecture par les membres, écriture par l'administrateur
create policy levels_select on public.levels for select to authenticated
  using (daara_id in (select app.my_daaras()));
create policy levels_insert on public.levels for insert to authenticated
  with check (daara_id in (select app.my_admin_daaras()));
create policy levels_update on public.levels for update to authenticated
  using (daara_id in (select app.my_admin_daaras()))
  with check (daara_id in (select app.my_admin_daaras()));

-- 6.3 Appartenances (CŒUR DE LA SÉCURITÉ DES RÔLES)
--     • Chacun voit SA propre appartenance ; l'administrateur voit celles de son Daara.
--     • AUCUNE politique d'insertion : un utilisateur ne peut jamais se créer une appartenance (donc aucun
--       droit) ; l'ajout passe uniquement par public.add_member (réservé aux administrateurs) ou par
--       app.bootstrap_daara (SQL Editor).
--     • Seul un administrateur modifie ou retire une appartenance de son Daara : un enseignant ne peut
--       donc pas se promouvoir. Le déclencheur 5.5 interdit en plus l'auto-promotion et protège le dernier
--       administrateur.
create policy memberships_select on public.memberships for select to authenticated
  using (user_id = (select auth.uid()) or daara_id in (select app.my_admin_daaras()));
create policy memberships_update on public.memberships for update to authenticated
  using (daara_id in (select app.my_admin_daaras()))
  with check (daara_id in (select app.my_admin_daaras()));
create policy memberships_delete on public.memberships for delete to authenticated
  using (daara_id in (select app.my_admin_daaras()));

-- 6.4 Enfants, parents, liens : lecture par les membres ; écriture selon app.can_manage_children()
do $$
declare t text;
begin
  foreach t in array array['children','guardians','child_guardians'] loop
    execute format('create policy %I on public.%I for select to authenticated using (daara_id in (select app.my_daaras()))', t||'_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (app.can_manage_children(daara_id))', t||'_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (app.can_manage_children(daara_id)) with check (app.can_manage_children(daara_id))', t||'_update', t);
  end loop;
end $$;
create policy child_guardians_delete on public.child_guardians for delete to authenticated
  using (app.can_manage_children(daara_id));

-- 6.5 Historique des niveaux : lecture par les membres ; ajout par l'administrateur ; jamais modifié ni supprimé
create policy child_level_history_select on public.child_level_history for select to authenticated
  using (daara_id in (select app.my_daaras()));
create policy child_level_history_insert on public.child_level_history for insert to authenticated
  with check (daara_id in (select app.my_admin_daaras()));

-- =============================================================================
-- 7. PRIVILÈGES (second verrou, en plus de la RLS) — limités à ces 7 tables
-- On retire tout, puis on accorde le strict nécessaire, colonne par colonne quand c'est important.
-- =============================================================================
revoke all on public.daaras, public.memberships, public.levels, public.guardians,
              public.children, public.child_guardians, public.child_level_history
  from public, anon, authenticated;

grant usage on schema public to authenticated;
grant usage on schema app    to authenticated;
grant select on public.daaras, public.memberships, public.levels, public.guardians,
                public.children, public.child_guardians, public.child_level_history
  to authenticated;

-- Daaras : l'administrateur modifie les informations (jamais l'identifiant)
grant update (name, address, phone, logo_url, timezone, review_days, alert_days) on public.daaras to authenticated;
-- Appartenances : rôle, activation, fiche enseignant liée (jamais user_id ni daara_id) ; retrait d'un membre
grant update (role, active, teacher_id) on public.memberships to authenticated;
grant delete on public.memberships to authenticated;
-- Niveaux
grant insert on public.levels to authenticated;
grant update (name, sort_order, active) on public.levels to authenticated;
-- Parents et liens
grant insert on public.guardians to authenticated;
grant update (full_name, phone, archived_at) on public.guardians to authenticated;
grant insert, delete on public.child_guardians to authenticated;
grant update (is_primary_contact) on public.child_guardians to authenticated;
-- Enfants : le niveau actuel et le niveau d'entrée ne sont jamais écrits à la main
grant insert (id, daara_id, last_name, first_name, birth_date, address, enrolled_on, status, entry_level_id, circumcised, origin_school)
  on public.children to authenticated;
grant update (last_name, first_name, birth_date, address, enrolled_on, status, archived_at, circumcised, origin_school)
  on public.children to authenticated;
-- Historique : ajout seulement
grant insert (id, daara_id, child_id, from_level_id, to_level_id, changed_on, note, changed_by)
  on public.child_level_history to authenticated;

-- Fonctions appelées par les politiques
revoke all on function app.my_daaras(), app.my_admin_daaras(), app.today(uuid), app.can_manage_children(uuid)
  from public, anon;
grant execute on function app.my_daaras(), app.my_admin_daaras(), app.today(uuid), app.can_manage_children(uuid)
  to authenticated;

-- =============================================================================
-- 8. AMORÇAGE ET AJOUT DE MEMBRES
-- =============================================================================

-- 8.1 Ajouter (ou mettre à jour) un membre d'un Daara — réservé aux administrateurs de ce Daara.
--     La personne doit d'abord exister : Authentication > Users > Invite user.
--     (p_teacher : fiche enseignant liée ; non vérifiée tant que la table « teachers » n'existe pas.)
create function public.add_member(p_daara uuid, p_email text, p_role text, p_teacher uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_user uuid; v_id uuid;
begin
  if not exists (select 1 from public.memberships m
                  where m.daara_id = p_daara and m.user_id = auth.uid() and m.active and m.role = 'admin') then
    raise exception 'Réservé aux administrateurs de ce Daara' using errcode = '42501';
  end if;
  if p_role not in ('admin','teacher') then
    raise exception 'Rôle invalide (admin ou teacher)' using errcode = '22023';
  end if;
  select u.id into v_user from auth.users u where lower(u.email) = lower(p_email);
  if v_user is null then
    raise exception 'Aucun compte pour % : invitez-le d''abord (Authentication > Users > Invite user)', p_email;
  end if;
  insert into public.memberships (daara_id, user_id, role, teacher_id)
  values (p_daara, v_user, p_role, p_teacher)
  on conflict (daara_id, user_id)
  do update set role = excluded.role, teacher_id = excluded.teacher_id, active = true
  returning id into v_id;
  return v_id;
end $$;
revoke all on function public.add_member(uuid, text, text, uuid) from public, anon;
grant execute on function public.add_member(uuid, text, text, uuid) to authenticated;

-- 8.2 Amorçage d'un Daara — À LANCER DEPUIS LE SQL EDITOR UNIQUEMENT (jamais depuis l'application).
--     Crée le Daara, son premier administrateur et les niveaux de départ Ijji, Boolé, Avancé.
create function app.bootstrap_daara(p_admin_email text, p_daara_name text, p_with_defaults boolean default true)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_user uuid; v_daara uuid;
begin
  select u.id into v_user from auth.users u where lower(u.email) = lower(p_admin_email);
  if v_user is null then
    raise exception 'Aucun compte pour % : invitez-le d''abord (Authentication > Users > Invite user)', p_admin_email;
  end if;
  insert into public.daaras (name, created_by) values (p_daara_name, v_user) returning id into v_daara;
  insert into public.memberships (daara_id, user_id, role) values (v_daara, v_user, 'admin');
  if p_with_defaults then
    insert into public.levels (daara_id, name, sort_order)
      values (v_daara, 'Ijji', 1), (v_daara, 'Boolé', 2), (v_daara, 'Avancé', 3);
  end if;
  return v_daara;
end $$;
revoke all on function app.bootstrap_daara(text, text, boolean) from public, anon, authenticated;

-- =============================================================================
-- 9. VÉRIFICATIONS FINALES (la transaction est annulée si l'une échoue)
-- =============================================================================
do $$
declare t text;
begin
  foreach t in array array['daaras','memberships','levels','guardians','children','child_guardians','child_level_history'] loop
    if not (select c.relrowsecurity from pg_class c where c.oid = ('public.' || t)::regclass) then
      raise exception 'RLS non activée sur %', t;
    end if;
    if has_table_privilege('anon', 'public.' || t, 'select') then
      raise exception 'Le rôle anon a accès à %', t;
    end if;
    if not exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = t) then
      raise exception 'Aucune politique RLS sur %', t;
    end if;
  end loop;
  -- Personne ne peut créer sa propre appartenance : aucune politique d'insertion sur memberships.
  if exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = 'memberships' and p.cmd in ('INSERT','ALL')) then
    raise exception 'Une politique d''insertion existe sur memberships : élévation de droits possible';
  end if;
end $$;

commit;

-- Résultat attendu : « Success. No rows returned ».
-- Étapes suivantes (une fois, depuis le SQL Editor) :
--   1) Authentication > Users > Invite user  (e-mail du premier administrateur)
--   2) select app.bootstrap_daara('email-admin@exemple.com', 'Nom du Daara');
