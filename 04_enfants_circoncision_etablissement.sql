-- =====================================================================
-- 04 — Enfants : circoncision et établissement d'origine
-- À exécuter UNE FOIS dans Supabase (SQL Editor) sur une base déjà installée.
-- Sans danger si relancé : aucune donnée existante n'est modifiée ni supprimée.
-- (Les nouvelles installations n'en ont pas besoin : 01_schema_daara.sql et
--  01b_schema_enfants_7_tables.sql contiennent déjà ces deux colonnes.)
--
--   circumcised   : true = oui, false = non, NULL = non renseigné
--   origin_school : établissement d'où vient l'enfant (texte libre, facultatif)
--
-- Droits : lecture pour tous les membres du Daara ; écriture réservée aux
-- administrateurs, par les politiques RLS existantes de la table children
-- (app.can_manage_children). Un enseignant ne peut ni les créer ni les modifier.
-- =====================================================================

alter table public.children
  add column if not exists circumcised   boolean,
  add column if not exists origin_school text;

-- Contrainte de longueur (ajoutée seulement si absente)
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.children'::regclass and conname = 'children_origin_school_len'
  ) then
    alter table public.children
      add constraint children_origin_school_len
      check (origin_school is null or char_length(btrim(origin_school)) between 1 and 120);
  end if;
end $$;

-- Écriture par colonne (le schéma n'accorde que des droits colonne par colonne)
grant insert (circumcised, origin_school) on public.children to authenticated;
grant update (circumcised, origin_school) on public.children to authenticated;

-- Contrôle : les deux colonnes doivent apparaître (2 lignes attendues)
select column_name, data_type
from information_schema.columns
where table_schema = 'public' and table_name = 'children'
  and column_name in ('circumcised', 'origin_school')
order by column_name;
