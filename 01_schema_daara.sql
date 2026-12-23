-- =============================================================================
-- DAARA — Schéma de base de données (Supabase / PostgreSQL 15 ou plus)
-- Fichier 01 : tables, contraintes, déclencheurs, progression, sécurité (RLS)
-- =============================================================================
-- À EXÉCUTER UNE SEULE FOIS sur un projet vide (de préférence un projet de TEST).
-- Tout le script est dans une transaction : en cas d'erreur, rien n'est créé.
--
-- Décisions appliquées (modifiables : fonction app.can_manage_children en section 3,
-- politiques en section 6) :
--   • Administrateur : tous les droits sur son Daara.
--   • Enseignant     : consulte tout ; saisit séances, fautes et validations ;
--                      ne modifie que SES séances ; ne gère ni enfants, ni niveaux,
--                      ni enseignants, ni catégories, ni paramètres.
--   • Un seul Daara au lancement, mais toutes les tables portent daara_id.
--   • Aucune suppression physique côté application : archivage / désactivation.
--   • Les identifiants uuid sont fournis par la base (ou par l'import, plus tard).
--
-- Sommaire
--   0. Extensions et schéma interne
--   1. Référentiel du Coran (commun à tous les Daaras)
--   2. Tables
--   3. Fonctions utilitaires
--   4. Déclencheurs (intégrité et cohérence des dates)
--   5. Progression coranique (calculée, jamais stockée)
--   6. Sécurité : RLS et politiques
--   7. Privilèges
--   8. Vues, fonctions publiques, amorçage du premier Daara
--   9. Vérifications finales
-- =============================================================================

begin;

-- =============================================================================
-- 0. EXTENSIONS ET SCHÉMA INTERNE
-- =============================================================================
-- btree_gist : nécessaire pour interdire le chevauchement de passages (section 2).
create extension if not exists btree_gist with schema extensions;

-- Schéma "app" : fonctions internes, NON exposé par l'API Supabase (seul "public" l'est).
create schema if not exists app;

-- =============================================================================
-- 1. RÉFÉRENTIEL DU CORAN (lecture seule pour tous les utilisateurs connectés)
-- =============================================================================
create table public.quran_surahs (
  number      smallint primary key check (number between 1 and 114),
  name_latin  text     not null,
  name_ar     text     not null,
  verse_count smallint not null check (verse_count > 0)
);

-- Premier verset de chaque juz (Coran de Médine).
create table public.quran_juz_starts (
  juz   smallint primary key check (juz between 1 and 30),
  surah smallint not null references public.quran_surahs(number),
  verse smallint not null check (verse > 0)
);

insert into public.quran_surahs (number, name_latin, name_ar, verse_count) values
  (1, 'Al-Fatiha', 'الفاتحة', 7),
  (2, 'Al-Baqara', 'البقرة', 286),
  (3, 'Al-Imran', 'آل عمران', 200),
  (4, 'An-Nisa', 'النساء', 176),
  (5, 'Al-Maida', 'المائدة', 120),
  (6, 'Al-Anam', 'الأنعام', 165),
  (7, 'Al-Araf', 'الأعراف', 206),
  (8, 'Al-Anfal', 'الأنفال', 75),
  (9, 'At-Tawba', 'التوبة', 129),
  (10, 'Yunus', 'يونس', 109),
  (11, 'Hud', 'هود', 123),
  (12, 'Yusuf', 'يوسف', 111),
  (13, 'Ar-Rad', 'الرعد', 43),
  (14, 'Ibrahim', 'إبراهيم', 52),
  (15, 'Al-Hijr', 'الحجر', 99),
  (16, 'An-Nahl', 'النحل', 128),
  (17, 'Al-Isra', 'الإسراء', 111),
  (18, 'Al-Kahf', 'الكهف', 110),
  (19, 'Maryam', 'مريم', 98),
  (20, 'Ta-Ha', 'طه', 135),
  (21, 'Al-Anbiya', 'الأنبياء', 112),
  (22, 'Al-Hajj', 'الحج', 78),
  (23, 'Al-Muminun', 'المؤمنون', 118),
  (24, 'An-Nur', 'النور', 64),
  (25, 'Al-Furqan', 'الفرقان', 77),
  (26, 'Ash-Shuara', 'الشعراء', 227),
  (27, 'An-Naml', 'النمل', 93),
  (28, 'Al-Qasas', 'القصص', 88),
  (29, 'Al-Ankabut', 'العنكبوت', 69),
  (30, 'Ar-Rum', 'الروم', 60),
  (31, 'Luqman', 'لقمان', 34),
  (32, 'As-Sajda', 'السجدة', 30),
  (33, 'Al-Ahzab', 'الأحزاب', 73),
  (34, 'Saba', 'سبأ', 54),
  (35, 'Fatir', 'فاطر', 45),
  (36, 'Ya-Sin', 'يس', 83),
  (37, 'As-Saffat', 'الصافات', 182),
  (38, 'Sad', 'ص', 88),
  (39, 'Az-Zumar', 'الزمر', 75),
  (40, 'Ghafir', 'غافر', 85),
  (41, 'Fussilat', 'فصلت', 54),
  (42, 'Ash-Shura', 'الشورى', 53),
  (43, 'Az-Zukhruf', 'الزخرف', 89),
  (44, 'Ad-Dukhan', 'الدخان', 59),
  (45, 'Al-Jathiya', 'الجاثية', 37),
  (46, 'Al-Ahqaf', 'الأحقاف', 35),
  (47, 'Muhammad', 'محمد', 38),
  (48, 'Al-Fath', 'الفتح', 29),
  (49, 'Al-Hujurat', 'الحجرات', 18),
  (50, 'Qaf', 'ق', 45),
  (51, 'Adh-Dhariyat', 'الذاريات', 60),
  (52, 'At-Tur', 'الطور', 49),
  (53, 'An-Najm', 'النجم', 62),
  (54, 'Al-Qamar', 'القمر', 55),
  (55, 'Ar-Rahman', 'الرحمن', 78),
  (56, 'Al-Waqia', 'الواقعة', 96),
  (57, 'Al-Hadid', 'الحديد', 29),
  (58, 'Al-Mujadila', 'المجادلة', 22),
  (59, 'Al-Hashr', 'الحشر', 24),
  (60, 'Al-Mumtahana', 'الممتحنة', 13),
  (61, 'As-Saff', 'الصف', 14),
  (62, 'Al-Jumua', 'الجمعة', 11),
  (63, 'Al-Munafiqun', 'المنافقون', 11),
  (64, 'At-Taghabun', 'التغابن', 18),
  (65, 'At-Talaq', 'الطلاق', 12),
  (66, 'At-Tahrim', 'التحريم', 12),
  (67, 'Al-Mulk', 'الملك', 30),
  (68, 'Al-Qalam', 'القلم', 52),
  (69, 'Al-Haqqa', 'الحاقة', 52),
  (70, 'Al-Maarij', 'المعارج', 44),
  (71, 'Nuh', 'نوح', 28),
  (72, 'Al-Jinn', 'الجن', 28),
  (73, 'Al-Muzzammil', 'المزمل', 20),
  (74, 'Al-Muddaththir', 'المدثر', 56),
  (75, 'Al-Qiyama', 'القيامة', 40),
  (76, 'Al-Insan', 'الإنسان', 31),
  (77, 'Al-Mursalat', 'المرسلات', 50),
  (78, 'An-Naba', 'النبأ', 40),
  (79, 'An-Naziat', 'النازعات', 46),
  (80, 'Abasa', 'عبس', 42),
  (81, 'At-Takwir', 'التكوير', 29),
  (82, 'Al-Infitar', 'الانفطار', 19),
  (83, 'Al-Mutaffifin', 'المطففين', 36),
  (84, 'Al-Inshiqaq', 'الانشقاق', 25),
  (85, 'Al-Buruj', 'البروج', 22),
  (86, 'At-Tariq', 'الطارق', 17),
  (87, 'Al-Ala', 'الأعلى', 19),
  (88, 'Al-Ghashiya', 'الغاشية', 26),
  (89, 'Al-Fajr', 'الفجر', 30),
  (90, 'Al-Balad', 'البلد', 20),
  (91, 'Ash-Shams', 'الشمس', 15),
  (92, 'Al-Layl', 'الليل', 21),
  (93, 'Ad-Duha', 'الضحى', 11),
  (94, 'Ash-Sharh', 'الشرح', 8),
  (95, 'At-Tin', 'التين', 8),
  (96, 'Al-Alaq', 'العلق', 19),
  (97, 'Al-Qadr', 'القدر', 5),
  (98, 'Al-Bayyina', 'البينة', 8),
  (99, 'Az-Zalzala', 'الزلزلة', 8),
  (100, 'Al-Adiyat', 'العاديات', 11),
  (101, 'Al-Qaria', 'القارعة', 11),
  (102, 'At-Takathur', 'التكاثر', 8),
  (103, 'Al-Asr', 'العصر', 3),
  (104, 'Al-Humaza', 'الهمزة', 9),
  (105, 'Al-Fil', 'الفيل', 5),
  (106, 'Quraysh', 'قريش', 4),
  (107, 'Al-Maun', 'الماعون', 7),
  (108, 'Al-Kawthar', 'الكوثر', 3),
  (109, 'Al-Kafirun', 'الكافرون', 6),
  (110, 'An-Nasr', 'النصر', 3),
  (111, 'Al-Masad', 'المسد', 5),
  (112, 'Al-Ikhlas', 'الإخلاص', 4),
  (113, 'Al-Falaq', 'الفلق', 5),
  (114, 'An-Nas', 'الناس', 6);

insert into public.quran_juz_starts (juz, surah, verse) values
  (1, 1, 1),
  (2, 2, 142),
  (3, 2, 253),
  (4, 3, 93),
  (5, 4, 24),
  (6, 4, 148),
  (7, 5, 82),
  (8, 6, 111),
  (9, 7, 88),
  (10, 8, 41),
  (11, 9, 93),
  (12, 11, 6),
  (13, 12, 53),
  (14, 15, 1),
  (15, 17, 1),
  (16, 18, 75),
  (17, 21, 1),
  (18, 23, 1),
  (19, 25, 21),
  (20, 27, 56),
  (21, 29, 46),
  (22, 33, 31),
  (23, 36, 28),
  (24, 39, 32),
  (25, 41, 47),
  (26, 46, 1),
  (27, 51, 31),
  (28, 58, 1),
  (29, 67, 1),
  (30, 78, 1);

-- Contrôle de cohérence du référentiel (6236 versets au total).
do $$
begin
  if (select count(*) from public.quran_surahs) <> 114
     or (select sum(verse_count) from public.quran_surahs) <> 6236 then
    raise exception 'Référentiel du Coran invalide (114 sourates / 6236 versets attendus)';
  end if;
  if exists (select 1 from public.quran_juz_starts j
             join public.quran_surahs s on s.number = j.surah
             where j.verse > s.verse_count) then
    raise exception 'Début de juz hors limites de la sourate';
  end if;
end $$;

-- =============================================================================
-- 2. TABLES
-- Convention multi-Daara : chaque table "métier" a une colonne daara_id et une
-- contrainte unique (id, daara_id). Les clés étrangères sont COMPOSITES
-- (xxx_id, daara_id) : il est impossible de relier deux lignes de Daaras différents.
-- =============================================================================

-- ---- 2.1 Suivi des imports de données locales (utilisé à l'étape de migration)
create table public.import_batches (
  id           uuid primary key default gen_random_uuid(),
  daara_id     uuid not null,                       -- clé étrangère ajoutée plus bas
  created_by   uuid references auth.users(id) on delete set null default auth.uid(),
  created_at   timestamptz not null default now(),
  source       text not null default 'local-storage-v1',
  payload_hash text not null,                       -- empreinte du contenu importé
  counts       jsonb not null default '{}'::jsonb,  -- nombres par table
  status       text not null default 'completed'
               check (status in ('dry_run','completed','rolled_back'))
);

-- ---- 2.2 Daaras
create table public.daaras (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (btrim(name) <> ''),
  address     text,
  phone       text,
  logo_url    text,
  timezone    text not null default 'Africa/Dakar',          -- sert à définir « aujourd'hui »
  review_days smallint not null default 30 check (review_days between 1 and 365), -- délai « À réviser »
  alert_days  smallint not null default 7  check (alert_days  between 1 and 365), -- alerte « sans récitation »
  created_by  uuid references auth.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

alter table public.import_batches
  add constraint import_batches_daara_fk foreign key (daara_id) references public.daaras(id) on delete cascade;
-- Un même contenu ne peut pas être importé deux fois (anti-doublon).
create unique index import_batches_hash_uq on public.import_batches (daara_id, payload_hash)
  where status = 'completed';

-- ---- 2.3 Niveaux
create table public.levels (
  id              uuid primary key default gen_random_uuid(),
  daara_id        uuid not null references public.daaras(id) on delete cascade,
  name            text not null check (btrim(name) <> ''),
  sort_order      integer not null default 0,           -- ordre d'affichage (réordonnable)
  active          boolean not null default true,        -- désactivé = plus proposé, historique conservé
  import_batch_id uuid references public.import_batches(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (id, daara_id)
);
create unique index levels_name_uq on public.levels (daara_id, lower(btrim(name)));

-- ---- 2.4 Enseignants / écoutants
create table public.teachers (
  id              uuid primary key default gen_random_uuid(),
  daara_id        uuid not null references public.daaras(id) on delete cascade,
  first_name      text not null check (btrim(first_name) <> ''),
  last_name       text not null check (btrim(last_name) <> ''),
  phone           text,
  job_title       text not null default 'Écoutant',     -- fonction
  active          boolean not null default true,
  can_listen      boolean not null default true,        -- autorisé à écouter les récitations
  archived_at     timestamptz,
  import_batch_id uuid references public.import_batches(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (id, daara_id)
);
-- Même règle que l'application : pas deux enseignants non archivés au même nom.
create unique index teachers_name_uq on public.teachers
  (daara_id, lower(first_name || ' ' || last_name)) where archived_at is null;

-- ---- 2.5 Utilisateurs et rôles (un compte peut appartenir à plusieurs Daaras)
create table public.memberships (
  id         uuid primary key default gen_random_uuid(),
  daara_id   uuid not null references public.daaras(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  role       text not null check (role in ('admin','teacher')),
  teacher_id uuid,                                      -- fiche enseignant liée (facultatif)
  active     boolean not null default true,
  created_at timestamptz not null default now(),
  unique (daara_id, user_id),
  foreign key (teacher_id, daara_id) references public.teachers(id, daara_id)
);
create index memberships_user_idx on public.memberships (user_id) where active;

-- ---- 2.6 Parents / tuteurs (une personne peut être liée à plusieurs enfants : fratries)
create table public.guardians (
  id              uuid primary key default gen_random_uuid(),
  daara_id        uuid not null references public.daaras(id) on delete cascade,
  full_name       text not null check (btrim(full_name) <> ''),
  phone           text,
  archived_at     timestamptz,
  import_batch_id uuid references public.import_batches(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (id, daara_id)
);

-- ---- 2.7 Enfants
create table public.children (
  id               uuid primary key default gen_random_uuid(),
  daara_id         uuid not null references public.daaras(id) on delete cascade,
  last_name        text not null check (btrim(last_name) <> ''),
  first_name       text not null check (btrim(first_name) <> ''),
  birth_date       date not null,
  address          text,
  enrolled_on      date not null,                        -- date d'inscription
  status           text not null default 'active' check (status in ('active','inactive','left')), -- Actif / Inactif / Sorti
  entry_level_id   uuid not null,                        -- niveau à l'entrée (non modifiable)
  current_level_id uuid not null,                        -- MAINTENU PAR LA BASE depuis l'historique
  archived_at      timestamptz,
  circumcised      boolean,                               -- circoncis : true = oui, false = non, NULL = non renseigné
  origin_school    text check (origin_school is null or char_length(btrim(origin_school)) between 1 and 120), -- établissement d'origine (facultatif)
  import_batch_id  uuid references public.import_batches(id),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  check (enrolled_on >= birth_date),
  unique (id, daara_id),
  foreign key (entry_level_id,   daara_id) references public.levels(id, daara_id),
  foreign key (current_level_id, daara_id) references public.levels(id, daara_id)
);
create index children_list_idx on public.children (daara_id, archived_at, status);
create index children_name_idx on public.children (daara_id, lower(last_name), lower(first_name));
create index children_level_idx on public.children (daara_id, current_level_id);

-- Liens enfant ↔ parent/tuteur (père, mère, tuteur, personne à contacter)
create table public.child_guardians (
  child_id           uuid not null,
  guardian_id        uuid not null,
  daara_id           uuid not null references public.daaras(id) on delete cascade,
  relation           text not null check (relation in ('father','mother','guardian','emergency')),
  is_primary_contact boolean not null default false,
  primary key (child_id, guardian_id, relation),
  foreign key (child_id,    daara_id) references public.children(id, daara_id)  on delete cascade,
  foreign key (guardian_id, daara_id) references public.guardians(id, daara_id)
);
-- Au plus un père, une mère, un tuteur par enfant ; un seul contact principal.
create unique index child_guardians_rel_uq on public.child_guardians (child_id, relation)
  where relation in ('father','mother','guardian');
create unique index child_guardians_primary_uq on public.child_guardians (child_id) where is_primary_contact;
create index child_guardians_guardian_idx on public.child_guardians (guardian_id);

-- ---- 2.8 Historique des niveaux (jamais modifié ni supprimé par l'application)
create table public.child_level_history (
  id            uuid primary key default gen_random_uuid(),
  seq           bigint generated always as identity,     -- ordre d'insertion (départage les dates égales)
  daara_id      uuid not null references public.daaras(id) on delete cascade,
  child_id      uuid not null,
  from_level_id uuid,                                    -- NULL = niveau d'entrée
  to_level_id   uuid not null,
  changed_on    date not null,
  note          text,                                    -- observation / décision de l'enseignant
  changed_by    uuid references auth.users(id) on delete set null default auth.uid(),
  created_at    timestamptz not null default now(),
  check (from_level_id is null or from_level_id <> to_level_id),
  foreign key (child_id,      daara_id) references public.children(id, daara_id) on delete cascade,
  foreign key (from_level_id, daara_id) references public.levels(id, daara_id),
  foreign key (to_level_id,   daara_id) references public.levels(id, daara_id)
);
create unique index child_level_entry_uq on public.child_level_history (child_id) where from_level_id is null;
create index child_level_history_idx on public.child_level_history (child_id, changed_on desc, seq desc);

-- ---- 2.9 Catégories de fautes (configurables)
create table public.mistake_categories (
  id              uuid primary key default gen_random_uuid(),
  daara_id        uuid not null references public.daaras(id) on delete cascade,
  name            text not null check (btrim(name) <> ''),
  sort_order      integer not null default 0,
  active          boolean not null default true,
  import_batch_id uuid references public.import_batches(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (id, daara_id)
);
create unique index mistake_categories_name_uq on public.mistake_categories (daara_id, lower(btrim(name)));

-- ---- 2.10 Séances de récitation
create table public.recitation_sessions (
  id              uuid primary key default gen_random_uuid(),
  daara_id        uuid not null references public.daaras(id) on delete cascade,
  child_id        uuid not null,
  session_date    date not null,
  session_time    time,                                  -- facultative
  rating          text check (rating in ('excellent','very_good','good','average','to_review')),
                                                         -- Excellent / Très bien / Bien / Moyen / À revoir
  observation     text,
  created_by      uuid references auth.users(id) on delete set null default auth.uid(),
  import_batch_id uuid references public.import_batches(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (id, daara_id),
  foreign key (child_id, daara_id) references public.children(id, daara_id) on delete cascade
);
create index sessions_child_idx on public.recitation_sessions (child_id, session_date desc);
create index sessions_daara_date_idx on public.recitation_sessions (daara_id, session_date desc);

-- Écoutants d'une séance (une séance peut avoir plusieurs écoutants)
-- Règle « au moins un écoutant » : appliquée par l'application, contrôlée par la vue integrity_issues.
create table public.session_listeners (
  session_id uuid not null,
  teacher_id uuid not null,
  daara_id   uuid not null references public.daaras(id) on delete cascade,
  primary key (session_id, teacher_id),
  foreign key (session_id, daara_id) references public.recitation_sessions(id, daara_id) on delete cascade,
  foreign key (teacher_id, daara_id) references public.teachers(id, daara_id)
);
create index session_listeners_teacher_idx on public.session_listeners (teacher_id);

-- Passages récités (plusieurs par séance)
create table public.session_passages (
  id          uuid primary key default gen_random_uuid(),
  daara_id    uuid not null references public.daaras(id) on delete cascade,
  session_id  uuid not null,
  surah       smallint not null references public.quran_surahs(number),
  verse_from  smallint not null check (verse_from >= 1),
  verse_to    smallint not null,
  sort_order  smallint not null default 0,
  check (verse_from <= verse_to),
  foreign key (session_id, daara_id) references public.recitation_sessions(id, daara_id) on delete cascade,
  -- deux passages d'une même sourate ne se chevauchent pas dans une séance
  constraint session_passages_no_overlap exclude using gist (
    session_id with =, surah with =, int4range(verse_from::int, verse_to::int, '[]') with &&)
);
create index session_passages_session_idx on public.session_passages (session_id);

-- Fautes (localisées : sourate + verset, mot facultatif, catégorie, correction)
create table public.recitation_mistakes (
  id          uuid primary key default gen_random_uuid(),
  daara_id    uuid not null references public.daaras(id) on delete cascade,
  session_id  uuid not null,
  surah       smallint not null references public.quran_surahs(number),
  verse       smallint not null check (verse >= 1),
  word        text,                                      -- mot concerné (facultatif)
  category_id uuid not null,
  description text,                                      -- description / correction
  severity    smallint check (severity between 1 and 3), -- réservé : gravité (non utilisée aujourd'hui)
  sort_order  smallint not null default 0,
  foreign key (session_id,  daara_id) references public.recitation_sessions(id, daara_id) on delete cascade,
  foreign key (category_id, daara_id) references public.mistake_categories(id, daara_id)
);
create index mistakes_session_idx  on public.recitation_mistakes (session_id);
create index mistakes_category_idx on public.recitation_mistakes (daara_id, category_id);

-- ---- 2.11 Validations « Appris » (explicites ; une récitation ne vaut jamais validation)
create table public.memorization_validations (
  id                    uuid primary key default gen_random_uuid(),
  daara_id              uuid not null references public.daaras(id) on delete cascade,
  child_id              uuid not null,
  surah                 smallint not null references public.quran_surahs(number),
  verse_from            smallint not null check (verse_from >= 1),
  verse_to              smallint not null,
  validated_on          date not null,
  validated_by_teacher_id uuid,                          -- enseignant ayant validé (si connu)
  validated_by_user     uuid references auth.users(id) on delete set null default auth.uid(),
  validated_by_label    text,                            -- ex. « Administrateur » (données importées)
  note                  text,
  revoked_on            date,                            -- validation retirée (historique conservé)
  revoked_by            uuid references auth.users(id) on delete set null,
  import_batch_id       uuid references public.import_batches(id),
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  check (verse_from <= verse_to),
  check (revoked_on is null or revoked_on >= validated_on),
  foreign key (child_id, daara_id) references public.children(id, daara_id) on delete cascade,
  foreign key (validated_by_teacher_id, daara_id) references public.teachers(id, daara_id)
);
create index validations_child_idx on public.memorization_validations (child_id, surah);

-- =============================================================================
-- 3. FONCTIONS UTILITAIRES (schéma interne "app")
-- Toutes en SECURITY DEFINER avec search_path vide : elles lisent les tables sans
-- être bloquées par la RLS et ne peuvent pas être détournées.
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

-- « Aujourd'hui » dans le fuseau du Daara (évite les décalages avec l'heure du serveur)
create function app.today(p_daara uuid) returns date
language sql stable security definer set search_path = '' as $$
  select (now() at time zone d.timezone)::date from public.daaras d where d.id = p_daara
$$;

-- Qui peut inscrire / modifier / archiver les enfants et leurs parents ?
-- Par défaut : administrateurs. Pour ouvrir aux enseignants, remplacer le corps par
--   select p_daara in (select app.my_daaras())
create function app.can_manage_children(p_daara uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_daara in (select app.my_admin_daaras())
$$;

-- Une séance est modifiable par un administrateur, ou par l'enseignant qui l'a créée
create function app.can_edit_session(p_session uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.recitation_sessions s
    join public.memberships m
      on m.daara_id = s.daara_id and m.user_id = auth.uid() and m.active
    where s.id = p_session and (m.role = 'admin' or s.created_by = auth.uid())
  )
$$;

-- =============================================================================
-- 4. DÉCLENCHEURS (intégrité et cohérence, appliqués aussi aux imports)
-- =============================================================================

-- 4.1 updated_at automatique
create function app.touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;

-- 4.2 Une ligne ne change jamais de Daara
create function app.forbid_daara_change() returns trigger language plpgsql as $$
begin raise exception 'Le Daara d''une ligne ne peut pas être modifié' using errcode = '23514'; end $$;

do $$
declare t text;
begin
  foreach t in array array['daaras','levels','teachers','guardians','children',
                           'mistake_categories','recitation_sessions','memorization_validations'] loop
    execute format('create trigger %I before update on public.%I for each row execute function app.touch_updated_at()',
                   t || '_touch', t);
  end loop;
  foreach t in array array['memberships','levels','teachers','guardians','child_guardians','children',
                           'child_level_history','mistake_categories','recitation_sessions','session_listeners',
                           'session_passages','recitation_mistakes','memorization_validations'] loop
    execute format('create trigger %I before update on public.%I for each row when (old.daara_id is distinct from new.daara_id) execute function app.forbid_daara_change()',
                   t || '_no_daara_change', t);
  end loop;
end $$;

-- 4.3 Enfants : dates cohérentes, niveau d'entrée figé, niveau actuel initialisé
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
      select min(s.session_date) into v_first_session from public.recitation_sessions s where s.child_id = new.id;
      if v_first_session is not null and new.enrolled_on > v_first_session then
        raise exception 'L''inscription ne peut pas être postérieure à la première récitation (%)', v_first_session
          using errcode = '23514';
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

-- 4.4 Historique des niveaux : chaîne cohérente (ancien niveau = niveau actuel, dates ordonnées)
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

-- 4.5 Séances : pas dans le futur, pas avant l'inscription de l'enfant
create function app.sessions_before_write() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_enrolled date;
begin
  if new.session_date > app.today(new.daara_id) then
    raise exception 'La date de la séance ne peut pas être dans le futur' using errcode = '23514';
  end if;
  select c.enrolled_on into v_enrolled from public.children c where c.id = new.child_id;
  if v_enrolled is not null and new.session_date < v_enrolled then
    raise exception 'La séance ne peut pas précéder l''inscription de l''enfant (%)', v_enrolled
      using errcode = '23514';
  end if;
  return new;
end $$;
create trigger sessions_check before insert or update on public.recitation_sessions
  for each row execute function app.sessions_before_write();

-- 4.6 Versets : toujours dans les limites de la sourate
create function app.passages_check() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_max smallint;
begin
  select verse_count into v_max from public.quran_surahs where number = new.surah;
  if new.verse_to > v_max then
    raise exception 'La sourate % compte % versets (verset de fin : %)', new.surah, v_max, new.verse_to
      using errcode = '23514';
  end if;
  return new;
end $$;
create trigger passages_bounds before insert or update on public.session_passages
  for each row execute function app.passages_check();

create function app.mistakes_check() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_max smallint;
begin
  select verse_count into v_max from public.quran_surahs where number = new.surah;
  if new.verse > v_max then
    raise exception 'La sourate % compte % versets (verset de la faute : %)', new.surah, v_max, new.verse
      using errcode = '23514';
  end if;
  return new;
end $$;
create trigger mistakes_bounds before insert or update on public.recitation_mistakes
  for each row execute function app.mistakes_check();

-- 4.7 Validations : limites, date, retrait irréversible et tracé
create function app.validations_check() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_max smallint; v_today date := app.today(new.daara_id);
begin
  select verse_count into v_max from public.quran_surahs where number = new.surah;
  if new.verse_to > v_max then
    raise exception 'La sourate % compte % versets (verset de fin : %)', new.surah, v_max, new.verse_to
      using errcode = '23514';
  end if;
  if new.validated_on > v_today then
    raise exception 'La date de validation ne peut pas être dans le futur' using errcode = '23514';
  end if;
  if new.revoked_on is not null and new.revoked_on > v_today then
    raise exception 'La date de retrait ne peut pas être dans le futur' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' then
    if old.revoked_on is not null and new.revoked_on is null then
      raise exception 'Une validation retirée ne peut pas être rétablie : créez une nouvelle validation'
        using errcode = '23514';
    end if;
    if old.revoked_on is null and new.revoked_on is not null then
      new.revoked_by := auth.uid();
    end if;
  end if;
  return new;
end $$;
create trigger validations_check before insert or update on public.memorization_validations
  for each row execute function app.validations_check();

-- 4.8 Toujours au moins un administrateur actif par Daara
create function app.keep_one_admin() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_leaving boolean;
begin
  if tg_op = 'DELETE' then
    v_leaving := true;
  else
    v_leaving := (new.role <> 'admin' or not new.active);
  end if;
  if old.role = 'admin' and old.active and v_leaving
     and exists (select 1 from public.daaras d where d.id = old.daara_id)
     and not exists (select 1 from public.memberships m
                      where m.daara_id = old.daara_id and m.id <> old.id and m.role = 'admin' and m.active) then
    raise exception 'Un Daara doit toujours conserver au moins un administrateur actif' using errcode = '23514';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
create trigger memberships_keep_admin before update or delete on public.memberships
  for each row execute function app.keep_one_admin();

-- =============================================================================
-- 5. PROGRESSION CORANIQUE (calculée à la demande, jamais stockée)
-- Reproduit exactement l'algorithme de l'application :
--   0 Non commencé · 1 En cours · 2 Appris · 3 Récité · 4 À réviser
--   • Appris     : validé explicitement (validation non retirée)
--   • À réviser  : appris, mais ni validé ni récité depuis plus de review_days jours
--   • En cours   : récité, avec une faute sur ce verset lors de la DERNIÈRE récitation
--   • Récité     : récité, sans faute lors de la dernière récitation, non validé
--   • Non commencé : jamais récité ni validé
-- SECURITY INVOKER : la RLS s'applique (un utilisateur ne voit que ses enfants).
-- =============================================================================
create function public.child_verse_states(p_child uuid)
returns table (surah smallint, verse smallint, state smallint, last_recited_on date, learned_on date)
language sql stable set search_path = '' as $$
  with cfg as (
    select d.review_days, (now() at time zone d.timezone)::date as today
    from public.children c join public.daaras d on d.id = c.daara_id
    where c.id = p_child
  ),
  rec as (   -- dernière récitation de chaque verset, et présence d'une faute lors de celle-ci
    select distinct on (ps.surah, gv.v)
           ps.surah as surah, gv.v::smallint as verse, s.session_date as last_on,
           exists (select 1 from public.recitation_mistakes m
                    where m.session_id = s.id and m.surah = ps.surah and m.verse = gv.v) as had_mistake
    from public.recitation_sessions s
    join public.session_passages ps on ps.session_id = s.id
    cross join lateral generate_series(ps.verse_from::int, ps.verse_to::int) as gv(v)
    where s.child_id = p_child
    order by ps.surah, gv.v, s.session_date desc, s.session_time desc nulls last, s.created_at desc, s.id desc
  ),
  lrn as (   -- date de validation la plus récente de chaque verset (hors validations retirées)
    select v.surah as surah, gv.v::smallint as verse, max(v.validated_on) as learned_on
    from public.memorization_validations v
    cross join lateral generate_series(v.verse_from::int, v.verse_to::int) as gv(v)
    where v.child_id = p_child and v.revoked_on is null
    group by v.surah, gv.v
  )
  select q.number as surah, g.v::smallint as verse,
         (case
            when l.learned_on is not null then
              case when (cfg.today - greatest(l.learned_on, coalesce(r.last_on, l.learned_on))) > cfg.review_days
                   then 4 else 2 end
            when r.last_on is not null then case when r.had_mistake then 1 else 3 end
            else 0
          end)::smallint as state,
         r.last_on as last_recited_on, l.learned_on as learned_on
  from public.quran_surahs q
  cross join lateral generate_series(1, q.verse_count::int) as g(v)
  cross join cfg
  left join rec r on r.surah = q.number and r.verse = g.v
  left join lrn l on l.surah = q.number and l.verse = g.v
  order by q.number, g.v
$$;

-- Résumé : nombre de versets et pourcentage par état
create function public.child_progress_summary(p_child uuid)
returns table (state smallint, label text, verses integer, percent numeric)
language sql stable set search_path = '' as $$
  select s.state,
         (array['Non commencé','En cours','Appris','Récité','À réviser'])[s.state + 1],
         count(*)::int,
         round(100.0 * count(*) / sum(count(*)) over (), 1)
  from public.child_verse_states(p_child) s
  group by s.state
  order by s.state
$$;

-- =============================================================================
-- 6. SÉCURITÉ : ROW LEVEL SECURITY (RLS)
-- Principe : tout est refusé par défaut ; chaque politique ouvre un droit précis.
-- Aucun accès pour le rôle "anon" (visiteur non connecté).
-- =============================================================================

-- Active la RLS sur TOUTES les tables du schéma public
do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;

-- 6.1 Référentiel du Coran : lecture pour tout utilisateur connecté
create policy quran_surahs_read on public.quran_surahs for select to authenticated using (true);
create policy quran_juz_read    on public.quran_juz_starts for select to authenticated using (true);

-- 6.2 Daaras : tout membre lit ; l'administrateur modifie (création via la fonction d'amorçage)
create policy daaras_select on public.daaras for select to authenticated
  using (id in (select app.my_daaras()));
create policy daaras_update on public.daaras for update to authenticated
  using (id in (select app.my_admin_daaras())) with check (id in (select app.my_admin_daaras()));

-- 6.3 Membres : chacun voit sa propre appartenance ; l'administrateur voit et gère tous les membres.
--     L'ajout passe uniquement par public.add_member (aucune politique d'insertion).
create policy memberships_select on public.memberships for select to authenticated
  using (user_id = (select auth.uid()) or daara_id in (select app.my_admin_daaras()));
create policy memberships_update on public.memberships for update to authenticated
  using (daara_id in (select app.my_admin_daaras())) with check (daara_id in (select app.my_admin_daaras()));
create policy memberships_delete on public.memberships for delete to authenticated
  using (daara_id in (select app.my_admin_daaras()));

-- 6.4 Données de paramétrage : lecture par tous les membres, écriture par l'administrateur
do $$
declare t text;
begin
  foreach t in array array['levels','teachers','mistake_categories'] loop
    execute format('create policy %I on public.%I for select to authenticated using (daara_id in (select app.my_daaras()))', t||'_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (daara_id in (select app.my_admin_daaras()))', t||'_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (daara_id in (select app.my_admin_daaras())) with check (daara_id in (select app.my_admin_daaras()))', t||'_update', t);
  end loop;
end $$;

-- 6.5 Enfants, parents, liens : lecture par les membres ; écriture selon app.can_manage_children()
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

-- 6.6 Historique des niveaux : lecture par les membres ; ajout par l'administrateur ; jamais modifié/supprimé
create policy child_level_history_select on public.child_level_history for select to authenticated
  using (daara_id in (select app.my_daaras()));
create policy child_level_history_insert on public.child_level_history for insert to authenticated
  with check (daara_id in (select app.my_admin_daaras()));

-- 6.7 Séances : tout membre en crée (à son nom) ; modification par l'auteur ou un administrateur
create policy sessions_select on public.recitation_sessions for select to authenticated
  using (daara_id in (select app.my_daaras()));
create policy sessions_insert on public.recitation_sessions for insert to authenticated
  with check (daara_id in (select app.my_daaras()) and created_by = (select auth.uid()));
create policy sessions_update on public.recitation_sessions for update to authenticated
  using (app.can_edit_session(id)) with check (app.can_edit_session(id));

-- Écoutants, passages, fautes : suivent les droits de la séance
do $$
declare t text;
begin
  foreach t in array array['session_listeners','session_passages','recitation_mistakes'] loop
    execute format('create policy %I on public.%I for select to authenticated using (daara_id in (select app.my_daaras()))', t||'_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (app.can_edit_session(session_id))', t||'_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (app.can_edit_session(session_id)) with check (app.can_edit_session(session_id))', t||'_update', t);
    execute format('create policy %I on public.%I for delete to authenticated using (app.can_edit_session(session_id))', t||'_delete', t);
  end loop;
end $$;

-- 6.8 Validations : tout membre valide (à son nom) et peut retirer une validation
create policy validations_select on public.memorization_validations for select to authenticated
  using (daara_id in (select app.my_daaras()));
create policy validations_insert on public.memorization_validations for insert to authenticated
  with check (daara_id in (select app.my_daaras()) and validated_by_user = (select auth.uid()));
create policy validations_update on public.memorization_validations for update to authenticated
  using (daara_id in (select app.my_daaras())) with check (daara_id in (select app.my_daaras()));

-- 6.9 Imports : consultation réservée aux administrateurs (écriture via fonction sécurisée, plus tard)
create policy import_batches_select on public.import_batches for select to authenticated
  using (daara_id in (select app.my_admin_daaras()));

-- =============================================================================
-- 7. PRIVILÈGES (deuxième verrou, en plus de la RLS)
-- On retire tout, puis on accorde le strict nécessaire, colonne par colonne
-- quand c'est important (le niveau actuel de l'enfant n'est pas modifiable à la main).
-- =============================================================================
revoke all on all tables    in schema public from anon, authenticated;
revoke all on all functions in schema public from public, anon;
revoke all on all functions in schema app    from public, anon, authenticated;

grant usage on schema public to authenticated;
grant usage on schema app    to authenticated;
grant select on all tables in schema public to authenticated;

-- Daaras : l'administrateur modifie les informations (RLS), pas les identifiants
grant update (name, address, phone, logo_url, timezone, review_days, alert_days) on public.daaras to authenticated;
-- Membres : rôle, activation, fiche enseignant liée ; retrait d'un membre
grant update (role, active, teacher_id) on public.memberships to authenticated;
grant delete on public.memberships to authenticated;
-- Paramétrage
grant insert on public.levels, public.mistake_categories, public.teachers, public.guardians to authenticated;
grant update (name, sort_order, active) on public.levels             to authenticated;
grant update (name, sort_order, active) on public.mistake_categories to authenticated;
grant update (first_name, last_name, phone, job_title, active, can_listen, archived_at) on public.teachers to authenticated;
grant update (full_name, phone, archived_at) on public.guardians to authenticated;
-- Liens enfant-parent
grant insert, delete on public.child_guardians to authenticated;
grant update (is_primary_contact) on public.child_guardians to authenticated;
-- Enfants : le niveau actuel et le niveau d'entrée ne sont jamais écrits à la main
grant insert (id, daara_id, last_name, first_name, birth_date, address, enrolled_on, status, entry_level_id, circumcised, origin_school)
  on public.children to authenticated;
grant update (last_name, first_name, birth_date, address, enrolled_on, status, archived_at, circumcised, origin_school)
  on public.children to authenticated;
-- Historique : ajout seulement (ni modification, ni suppression)
grant insert (id, daara_id, child_id, from_level_id, to_level_id, changed_on, note, changed_by)
  on public.child_level_history to authenticated;
-- Séances, écoutants, passages, fautes
grant insert (id, daara_id, child_id, session_date, session_time, rating, observation, created_by)
  on public.recitation_sessions to authenticated;
grant update (child_id, session_date, session_time, rating, observation)
  on public.recitation_sessions to authenticated;
grant insert, update, delete on public.session_listeners, public.session_passages, public.recitation_mistakes to authenticated;
-- Validations : création, puis seulement retrait / note
grant insert (id, daara_id, child_id, surah, verse_from, verse_to, validated_on, validated_by_teacher_id,
              validated_by_user, validated_by_label, note)
  on public.memorization_validations to authenticated;
grant update (revoked_on, note) on public.memorization_validations to authenticated;

grant execute on function app.my_daaras(), app.my_admin_daaras(), app.today(uuid),
                          app.can_manage_children(uuid), app.can_edit_session(uuid) to authenticated;

-- =============================================================================
-- 8. VUES, FONCTIONS PUBLIQUES, AMORÇAGE
-- =============================================================================

-- 8.1 Contrôle d'intégrité continu (équivalent de la vérification interne de l'application)
create view public.integrity_issues with (security_invoker = true) as
  select s.daara_id, 'session_sans_ecoutant'::text as issue, s.id as entity_id
    from public.recitation_sessions s
   where not exists (select 1 from public.session_listeners l where l.session_id = s.id)
  union all
  select c.daara_id, 'niveau_actuel_desynchronise', c.id
    from public.children c
   where c.current_level_id is distinct from
         (select h.to_level_id from public.child_level_history h
           where h.child_id = c.id order by h.changed_on desc, h.seq desc limit 1)
  union all
  select m.daara_id, 'faute_hors_passages', m.id
    from public.recitation_mistakes m
   where not exists (select 1 from public.session_passages p
                      where p.session_id = m.session_id and p.surah = m.surah
                        and m.verse between p.verse_from and p.verse_to);
revoke all on public.integrity_issues from public, anon, authenticated;
grant select on public.integrity_issues to authenticated;

-- 8.2 Ajouter un membre à un Daara (administrateur uniquement).
--     La personne doit d'abord exister : Authentication > Users > Invite user.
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

-- 8.3 Amorçage d'un Daara (à lancer depuis le SQL Editor, jamais depuis l'application).
--     Crée le Daara, son premier administrateur et les niveaux/catégories de départ.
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
    insert into public.mistake_categories (daara_id, name, sort_order) values
      (v_daara, 'Oubli', 1), (v_daara, 'Erreur de lecture', 2), (v_daara, 'Prononciation', 3),
      (v_daara, 'Tajwid', 4), (v_daara, 'Confusion entre versets', 5), (v_daara, 'Autre', 6);
  end if;
  return v_daara;
end $$;
revoke all on function app.bootstrap_daara(text, text, boolean) from public, anon, authenticated;

-- Droits d'exécution des fonctions publiques (appelables par l'application)
revoke all on function public.add_member(uuid, text, text, uuid) from public, anon;
grant execute on function public.add_member(uuid, text, text, uuid)  to authenticated;
grant execute on function public.child_verse_states(uuid)            to authenticated;
grant execute on function public.child_progress_summary(uuid)        to authenticated;

-- =============================================================================
-- 9. VÉRIFICATIONS FINALES (la transaction est annulée si l'une échoue)
-- =============================================================================
do $$
declare n int;
begin
  select count(*) into n from pg_tables where schemaname = 'public' and not rowsecurity;
  if n > 0 then raise exception '% table(s) du schéma public sans RLS', n; end if;
  select count(*) into n from pg_tables where schemaname = 'public';
  if n <> 17 then raise exception '17 tables attendues, % trouvées', n; end if;
end $$;

commit;

-- Résultat attendu : "Success. No rows returned".
-- Étape suivante : voir les instructions (créer le premier administrateur, puis app.bootstrap_daara).
