-- =============================================================================
-- DAARA — Fichier 99 : REMISE À ZÉRO (PROJET DE TEST UNIQUEMENT)
-- ⚠️  SUPPRIME TOUTES LES TABLES DU SCHÉMA DAARA ET TOUTES LEURS DONNÉES.
-- Ne jamais l'exécuter sur un projet contenant de vraies données.
-- Utile pour rejouer 01_schema_daara.sql après une correction.
-- Les comptes utilisateurs (Authentication) ne sont pas supprimés.
-- =============================================================================
begin;
drop view     if exists public.integrity_issues;
drop function if exists public.add_member(uuid, text, text, uuid);
drop function if exists public.child_progress_summary(uuid);
drop function if exists public.child_verse_states(uuid);
drop table if exists
  public.recitation_mistakes, public.session_passages, public.session_listeners,
  public.recitation_sessions, public.memorization_validations, public.child_guardians,
  public.child_level_history, public.guardians, public.children, public.memberships,
  public.mistake_categories, public.teachers, public.levels, public.import_batches,
  public.daaras, public.quran_juz_starts, public.quran_surahs
  cascade;
drop schema if exists app cascade;
commit;
