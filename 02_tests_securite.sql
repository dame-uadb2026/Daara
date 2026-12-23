-- =============================================================================
-- DAARA — Fichier 02 : tests automatiques de sécurité et d'intégrité
-- À EXÉCUTER UNIQUEMENT SUR UN PROJET DE TEST, APRÈS 01_schema_daara.sql.
-- =============================================================================
-- Le script crée des utilisateurs et des Daaras fictifs, vérifie les règles
-- (isolation entre Daaras, droits administrateur/enseignant, contraintes, progression),
-- puis ANNULE TOUT (ROLLBACK) : aucune donnée ne reste dans la base.
--
-- Résultat : le script s'arrête avec « TEST ÉCHOUÉ — ... » à la première anomalie.
-- Si le message est « Success. No rows returned », tous les tests ont réussi.
-- =============================================================================

begin;

-- ---- Fonctions d'assertion (supprimées par le ROLLBACK final)
create function app._expect_fail(p_sql text, p_label text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    return;                                   -- une erreur était attendue : OK
  end;
  raise exception 'TEST ÉCHOUÉ — une erreur était attendue : %', p_label;
end $$;

create function app._expect_count(p_sql text, p_expected bigint, p_label text) returns void
language plpgsql as $$
declare v bigint;
begin
  execute 'with q as (' || p_sql || ') select count(*) from q' into v;
  if v is distinct from p_expected then
    raise exception 'TEST ÉCHOUÉ — % : attendu %, obtenu %', p_label, p_expected, v;
  end if;
end $$;
grant execute on function app._expect_fail(text, text), app._expect_count(text, bigint, text) to authenticated;
-- (le test « visiteur non connecté » doit pouvoir appeler la fonction d'assertion ; annulé par le ROLLBACK)
grant usage on schema app to anon;
grant execute on function app._expect_fail(text, text) to anon;

-- ---- Préparation (rôle postgres) : 3 comptes, 2 Daaras, 1 fiche enseignant
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin.a@test.local'),
  ('00000000-0000-0000-0000-0000000000b1', 'admin.b@test.local'),
  ('00000000-0000-0000-0000-0000000000a2', 'prof.a@test.local');

select set_config('test.da', app.bootstrap_daara('admin.a@test.local', 'Daara A')::text, true);
select set_config('test.db', app.bootstrap_daara('admin.b@test.local', 'Daara B')::text, true);

insert into public.teachers (daara_id, first_name, last_name, job_title)
values (current_setting('test.da')::uuid, 'Serigne', 'Fall', 'Maître principal');
select set_config('test.ta', (select id::text from public.teachers where last_name = 'Fall'), true);

insert into public.memberships (daara_id, user_id, role, teacher_id)
values (current_setting('test.da')::uuid, '00000000-0000-0000-0000-0000000000a2', 'teacher', current_setting('test.ta')::uuid);

select set_config('test.l1', (select id::text from public.levels where daara_id = current_setting('test.da')::uuid and name = 'Ijji'), true);
select set_config('test.l2', (select id::text from public.levels where daara_id = current_setting('test.da')::uuid and name = 'Boolé'), true);
select set_config('test.lb', (select id::text from public.levels where daara_id = current_setting('test.db')::uuid and name = 'Ijji'), true);
select set_config('test.c1', (select id::text from public.mistake_categories where daara_id = current_setting('test.da')::uuid and name = 'Oubli'), true);
select set_config('test.c4', (select id::text from public.mistake_categories where daara_id = current_setting('test.da')::uuid and name = 'Tajwid'), true);

-- Valeurs d'amorçage
select app._expect_count($q$ select 1 from public.levels where daara_id = current_setting('test.da')::uuid $q$, 3, 'niveaux de départ');
select app._expect_count($q$ select 1 from public.mistake_categories where daara_id = current_setting('test.da')::uuid $q$, 6, 'catégories de fautes de départ');
select app._expect_count($q$ select 1 from public.quran_surahs $q$, 114, 'référentiel : 114 sourates');
select app._expect_count($q$ select 1 from public.quran_juz_starts $q$, 30, 'référentiel : 30 juz');

-- =============================================================================
-- A. ADMINISTRATEUR du Daara A
-- =============================================================================
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;

insert into public.children (id, daara_id, last_name, first_name, birth_date, enrolled_on, entry_level_id)
values ('11111111-1111-1111-1111-111111111111', current_setting('test.da')::uuid, 'Ba', 'Aïssatou',
        '2018-01-01', app.today(current_setting('test.da')::uuid) - 100, current_setting('test.l1')::uuid);

select app._expect_count($q$ select 1 from public.child_level_history
  where child_id = '11111111-1111-1111-1111-111111111111' and from_level_id is null $q$, 1, 'ligne « niveau d''entrée » créée automatiquement');
select app._expect_count($q$ select 1 from public.children
  where id = '11111111-1111-1111-1111-111111111111' and current_level_id = current_setting('test.l1')::uuid $q$, 1, 'niveau actuel = niveau d''entrée');

-- Changement de niveau officiel, puis cohérence de la chaîne
insert into public.child_level_history (daara_id, child_id, from_level_id, to_level_id, changed_on, note)
values (current_setting('test.da')::uuid, '11111111-1111-1111-1111-111111111111',
        current_setting('test.l1')::uuid, current_setting('test.l2')::uuid,
        app.today(current_setting('test.da')::uuid) - 50, 'Bonne maîtrise');
select app._expect_count($q$ select 1 from public.children
  where id = '11111111-1111-1111-1111-111111111111' and current_level_id = current_setting('test.l2')::uuid $q$, 1, 'niveau actuel mis à jour par la base');
select app._expect_fail($q$ insert into public.child_level_history (daara_id, child_id, from_level_id, to_level_id, changed_on)
  values (current_setting('test.da')::uuid, '11111111-1111-1111-1111-111111111111',
          current_setting('test.l1')::uuid, current_setting('test.l2')::uuid, app.today(current_setting('test.da')::uuid)) $q$,
  'ancien niveau différent du niveau actuel');
select app._expect_fail($q$ insert into public.child_level_history (daara_id, child_id, from_level_id, to_level_id, changed_on)
  values (current_setting('test.da')::uuid, '11111111-1111-1111-1111-111111111111',
          current_setting('test.l2')::uuid, current_setting('test.l1')::uuid, app.today(current_setting('test.da')::uuid) - 60) $q$,
  'changement antérieur au précédent');
select app._expect_fail($q$ update public.children set current_level_id = current_setting('test.l1')::uuid
  where id = '11111111-1111-1111-1111-111111111111' $q$, 'modification directe du niveau actuel interdite');
select app._expect_fail($q$ update public.child_level_history set note = 'x' $q$, 'historique non modifiable');
select app._expect_fail($q$ delete from public.child_level_history $q$, 'historique non supprimable');

-- Contrôles de dates et d'unicité
select app._expect_fail($q$ insert into public.children (daara_id, last_name, first_name, birth_date, enrolled_on, entry_level_id)
  values (current_setting('test.da')::uuid, 'X', 'Y', current_date + 5, current_date + 6, current_setting('test.l1')::uuid) $q$, 'naissance / inscription dans le futur');
select app._expect_fail($q$ insert into public.levels (daara_id, name) values (current_setting('test.da')::uuid, ' ijji ') $q$, 'nom de niveau en double');
select app._expect_fail($q$ update public.children set enrolled_on = app.today(current_setting('test.da')::uuid) - 10
  where id = '11111111-1111-1111-1111-111111111111' $q$, 'inscription postérieure au premier changement de niveau');

-- Séance saisie par l'administrateur, volontairement SANS écoutant (pour la vue d'intégrité)
insert into public.recitation_sessions (id, daara_id, child_id, session_date)
values ('44444444-4444-4444-4444-444444444444', current_setting('test.da')::uuid,
        '11111111-1111-1111-1111-111111111111', app.today(current_setting('test.da')::uuid) - 2);
select app._expect_count($q$ select 1 from public.integrity_issues where issue = 'session_sans_ecoutant' $q$, 1, 'vue d''intégrité : séance sans écoutant');
select app._expect_fail($q$ insert into public.recitation_sessions (daara_id, child_id, session_date)
  values (current_setting('test.da')::uuid, '11111111-1111-1111-1111-111111111111', app.today(current_setting('test.da')::uuid) + 1) $q$, 'séance dans le futur');
select app._expect_fail($q$ insert into public.recitation_sessions (daara_id, child_id, session_date)
  values (current_setting('test.da')::uuid, '11111111-1111-1111-1111-111111111111', app.today(current_setting('test.da')::uuid) - 200) $q$, 'séance avant l''inscription');
select app._expect_fail($q$ select public.add_member(current_setting('test.da')::uuid, 'prof.a@test.local', 'superuser') $q$, 'rôle invalide');
select app._expect_count($q$ select public.add_member(current_setting('test.da')::uuid, 'prof.a@test.local', 'teacher', current_setting('test.ta')::uuid) $q$, 1, 'add_member par un administrateur');

-- =============================================================================
-- B. ADMINISTRATEUR du Daara B — isolation entre Daaras
-- =============================================================================
reset role;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
set local role authenticated;

select app._expect_count($q$ select 1 from public.children $q$, 0, 'B ne voit aucun enfant de A');
select app._expect_count($q$ select 1 from public.levels $q$, 3, 'B ne voit que ses propres niveaux');
select app._expect_count($q$ select 1 from public.recitation_sessions $q$, 0, 'B ne voit aucune séance de A');
select app._expect_count($q$ select 1 from public.daaras $q$, 1, 'B ne voit que son Daara');
select app._expect_count($q$ select 1 from public.integrity_issues $q$, 0, 'vue d''intégrité isolée par Daara');
select app._expect_fail($q$ insert into public.children (daara_id, last_name, first_name, birth_date, enrolled_on, entry_level_id)
  values (current_setting('test.da')::uuid, 'Pirate', 'A', '2018-01-01', '2020-01-01', current_setting('test.l1')::uuid) $q$, 'B ne peut pas écrire chez A');
select app._expect_fail($q$ insert into public.children (daara_id, last_name, first_name, birth_date, enrolled_on, entry_level_id)
  values (current_setting('test.db')::uuid, 'Mixte', 'B', '2018-01-01', '2020-01-01', current_setting('test.l1')::uuid) $q$, 'niveau d''un autre Daara refusé (clé composite)');
select app._expect_count($q$ update public.levels set name = 'Piraté' where daara_id = current_setting('test.da')::uuid returning 1 $q$, 0, 'B ne peut pas modifier les niveaux de A');
select app._expect_fail($q$ select public.add_member(current_setting('test.da')::uuid, 'admin.b@test.local', 'admin') $q$, 'B ne peut pas s''ajouter comme membre de A');
select app._expect_count($q$ select 1 from public.child_progress_summary('11111111-1111-1111-1111-111111111111') $q$, 0, 'progression de A invisible pour B');

-- =============================================================================
-- C. ENSEIGNANT du Daara A
-- =============================================================================
reset role;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
set local role authenticated;

select app._expect_count($q$ select 1 from public.children $q$, 1, 'l''enseignant consulte les enfants');
select app._expect_fail($q$ insert into public.children (daara_id, last_name, first_name, birth_date, enrolled_on, entry_level_id)
  values (current_setting('test.da')::uuid, 'Non', 'Autorisé', '2018-01-01', '2020-01-01', current_setting('test.l1')::uuid) $q$, 'l''enseignant n''inscrit pas d''enfant');
select app._expect_fail($q$ insert into public.child_level_history (daara_id, child_id, from_level_id, to_level_id, changed_on)
  values (current_setting('test.da')::uuid, '11111111-1111-1111-1111-111111111111',
          current_setting('test.l2')::uuid, current_setting('test.l1')::uuid, app.today(current_setting('test.da')::uuid)) $q$, 'l''enseignant ne change pas le niveau');
select app._expect_fail($q$ insert into public.levels (daara_id, name) values (current_setting('test.da')::uuid, 'Autre') $q$, 'l''enseignant ne crée pas de niveau');
select app._expect_fail($q$ insert into public.mistake_categories (daara_id, name) values (current_setting('test.da')::uuid, 'Autre2') $q$, 'l''enseignant ne crée pas de catégorie');
select app._expect_count($q$ update public.daaras set name = 'Piraté' returning 1 $q$, 0, 'l''enseignant ne modifie pas le Daara');
select app._expect_count($q$ select 1 from public.memberships $q$, 1, 'l''enseignant ne voit que sa propre appartenance');

-- Séance de l'enseignant : passages, fautes, validation
insert into public.recitation_sessions (id, daara_id, child_id, session_date, rating, observation)
values ('22222222-2222-2222-2222-222222222222', current_setting('test.da')::uuid,
        '11111111-1111-1111-1111-111111111111', app.today(current_setting('test.da')::uuid) - 3, 'good', 'Bonne fluidité');
insert into public.session_listeners (session_id, teacher_id, daara_id)
values ('22222222-2222-2222-2222-222222222222', current_setting('test.ta')::uuid, current_setting('test.da')::uuid);
insert into public.session_passages (daara_id, session_id, surah, verse_from, verse_to)
values (current_setting('test.da')::uuid, '22222222-2222-2222-2222-222222222222', 78, 1, 20),
       (current_setting('test.da')::uuid, '22222222-2222-2222-2222-222222222222', 67, 1, 10);

select app._expect_fail($q$ insert into public.session_passages (daara_id, session_id, surah, verse_from, verse_to)
  values (current_setting('test.da')::uuid, '22222222-2222-2222-2222-222222222222', 112, 1, 5) $q$, 'verset de fin hors sourate (112 compte 4 versets)');
select app._expect_fail($q$ insert into public.session_passages (daara_id, session_id, surah, verse_from, verse_to)
  values (current_setting('test.da')::uuid, '22222222-2222-2222-2222-222222222222', 78, 15, 25) $q$, 'passages qui se chevauchent');
select app._expect_fail($q$ insert into public.session_passages (daara_id, session_id, surah, verse_from, verse_to)
  values (current_setting('test.da')::uuid, '22222222-2222-2222-2222-222222222222', 78, 30, 20) $q$, 'début après la fin');

insert into public.recitation_mistakes (daara_id, session_id, surah, verse, word, category_id, description)
values (current_setting('test.da')::uuid, '22222222-2222-2222-2222-222222222222', 78, 4, 'كلا', current_setting('test.c1')::uuid, 'Mot omis'),
       (current_setting('test.da')::uuid, '22222222-2222-2222-2222-222222222222', 78, 11, null, current_setting('test.c4')::uuid, 'Madd à allonger');
select app._expect_fail($q$ insert into public.recitation_mistakes (daara_id, session_id, surah, verse, category_id)
  values (current_setting('test.da')::uuid, '22222222-2222-2222-2222-222222222222', 78, 99, current_setting('test.c1')::uuid) $q$, 'faute hors limites de la sourate');

insert into public.memorization_validations (id, daara_id, child_id, surah, verse_from, verse_to, validated_on)
values ('33333333-3333-3333-3333-333333333333', current_setting('test.da')::uuid,
        '11111111-1111-1111-1111-111111111111', 78, 1, 10, app.today(current_setting('test.da')::uuid) - 1);
select app._expect_fail($q$ insert into public.memorization_validations (daara_id, child_id, surah, verse_from, verse_to, validated_on)
  values (current_setting('test.da')::uuid, '11111111-1111-1111-1111-111111111111', 78, 1, 41, app.today(current_setting('test.da')::uuid)) $q$, 'validation hors limites');

-- Droits sur les séances : les siennes oui, celles des autres non
select app._expect_count($q$ update public.recitation_sessions set observation = 'modifiée'
  where id = '22222222-2222-2222-2222-222222222222' returning 1 $q$, 1, 'l''enseignant modifie SA séance');
select app._expect_count($q$ update public.recitation_sessions set observation = 'piraté'
  where id = '44444444-4444-4444-4444-444444444444' returning 1 $q$, 0, 'l''enseignant ne modifie pas la séance d''un autre');
select app._expect_fail($q$ insert into public.session_listeners (session_id, teacher_id, daara_id)
  values ('44444444-4444-4444-4444-444444444444', current_setting('test.ta')::uuid, current_setting('test.da')::uuid) $q$, 'pas d''écoutant ajouté à la séance d''un autre');

-- Progression (mêmes valeurs que l'application) : 10 Appris, 1 En cours, 19 Récité, 6206 Non commencé
select app._expect_count($q$ select 1 from public.child_progress_summary('11111111-1111-1111-1111-111111111111')
  where (state = 0 and verses = 6206) or (state = 1 and verses = 1) or (state = 2 and verses = 10) or (state = 3 and verses = 19) $q$, 4, 'progression : répartition des états');
select app._expect_count($q$ select 1 from (select sum(verses) s from public.child_progress_summary('11111111-1111-1111-1111-111111111111')) x where s = 6236 $q$, 1, 'progression : 6236 versets au total');
select app._expect_count($q$ select 1 from public.child_verse_states('11111111-1111-1111-1111-111111111111') where state = 2 $q$, 10, 'versets appris');

-- « À réviser » : validation ancienne + délai court (modifiés en tant que propriétaire)
reset role;
update public.daaras set review_days = 2 where id = current_setting('test.da')::uuid;
-- validation ancienne (40 jours) ; dernière récitation il y a 3 jours > délai de 2 jours
update public.memorization_validations set validated_on = app.today(current_setting('test.da')::uuid) - 40
 where id = '33333333-3333-3333-3333-333333333333';
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
set local role authenticated;
select app._expect_count($q$ select 1 from public.child_verse_states('11111111-1111-1111-1111-111111111111') where state = 4 $q$, 10, 'appris non récité depuis plus de 2 jours → à réviser');

-- Retrait d'une validation : tracé, irréversible, historique conservé
select app._expect_count($q$ update public.memorization_validations set revoked_on = app.today(current_setting('test.da')::uuid)
  where id = '33333333-3333-3333-3333-333333333333' returning 1 $q$, 1, 'retrait de la validation');
select app._expect_count($q$ select 1 from public.memorization_validations
  where id = '33333333-3333-3333-3333-333333333333' and revoked_by = '00000000-0000-0000-0000-0000000000a2' $q$, 1, 'retrait tracé (revoked_by)');
select app._expect_fail($q$ update public.memorization_validations set revoked_on = null where id = '33333333-3333-3333-3333-333333333333' $q$, 'retrait irréversible');
select app._expect_count($q$ select 1 from public.child_verse_states('11111111-1111-1111-1111-111111111111') where state in (2, 4) $q$, 0, 'plus aucun verset appris après le retrait');
select app._expect_count($q$ select 1 from public.child_progress_summary('11111111-1111-1111-1111-111111111111')
  where (state = 1 and verses = 2) or (state = 3 and verses = 28) $q$, 2, 'progression après retrait');

-- =============================================================================
-- D. VISITEUR NON CONNECTÉ et protections générales
-- =============================================================================
reset role;
set local role anon;
select app._expect_fail($q$ select * from public.children $q$, 'anon : aucun accès aux enfants');
select app._expect_fail($q$ select * from public.quran_surahs $q$, 'anon : aucun accès au référentiel');
reset role;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
set local role authenticated;
select app._expect_fail($q$ insert into public.quran_surahs values (115, 'X', 'X', 5) $q$, 'référentiel non modifiable');
reset role;

-- Dernier administrateur protégé
select app._expect_fail($q$ update public.memberships set active = false where user_id = '00000000-0000-0000-0000-0000000000a1' $q$, 'dernier administrateur protégé');
select app._expect_fail($q$ delete from public.memberships where user_id = '00000000-0000-0000-0000-0000000000b1' $q$, 'dernier administrateur protégé (suppression)');

-- Tout est annulé : aucune donnée de test ne reste.
rollback;
