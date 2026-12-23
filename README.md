# Daara — Application de gestion (GitHub + Render)

Application web en **un seul fichier** (`deploy/index.html`), sans installation.
Hébergement prévu : **GitHub** (le code) + **Render** (le site, gratuit).
Connexion et données partagées : **Supabase** (e-mail + mot de passe).

> Sans configuration Supabase, l'application s'affiche **verrouillée** (« Configuration manquante ») : rien n'est visible. C'est volontaire, et c'est aussi le moyen le plus simple de vérifier que l'hébergement fonctionne (voir l'étape 3).

## Contenu

| Élément | Rôle |
|---|---|
| `render.yaml` | Configuration automatique de Render (site statique) |
| `deploy/index.html` | L'application complète |
| `deploy/build.js` | Crée `config.js` à partir des variables d'environnement de Render |
| `deploy/config.example.js` | Modèle de configuration (pour un hébergement sans variables) |
| `deploy/netlify.toml`, `vercel.json` | Équivalents pour Netlify / Vercel (facultatif) |
| `sql/01b_schema_enfants_7_tables.sql` | **À exécuter dans Supabase** : tables, sécurité (RLS), droits |
| `sql/03_membres_admin.sql` | **À exécuter dans Supabase** : liste des membres |
| `sql/04_enfants_circoncision_etablissement.sql` | Seulement si la base a été installée avant l'ajout de la circoncision |
| `sql/01_schema_daara.sql`, `02_tests_securite.sql` | Schéma complet de référence et tests (facultatifs) |
| `sql/99_reset_TEST_UNIQUEMENT.sql` | ⚠️ Efface tout. Projet de test uniquement |
| `logo/`, `docs/` | Logo et notes techniques |

---

## Étape 1 — Mettre le code sur GitHub

**Sans ligne de commande**
1. Sur https://github.com → **New repository** → nom `daara` → *Private* (recommandé) → **Create repository**.
2. Cliquez **uploading an existing file**, puis glissez **le contenu** de ce dossier (`render.yaml`, `README.md`, `deploy`, `sql`, `logo`, `docs`). Le fichier `render.yaml` doit être **à la racine** du dépôt.
3. **Commit changes**.

**Avec Git**
```bash
cd daara
git init
git add .
git commit -m "Daara : première version"
git branch -M main
git remote add origin https://github.com/VOTRE-COMPTE/daara.git
git push -u origin main
```

## Étape 2 — Déployer sur Render

**Méthode A — automatique (recommandée)**
1. https://dashboard.render.com → **New → Blueprint** → autorisez GitHub → choisissez le dépôt `daara`.
2. Render lit `render.yaml` et propose le site « daara ». Pour un premier test, laissez les deux variables vides si Render l'accepte (sinon, utilisez la méthode B).
3. **Apply** / **Deploy**.

**Méthode B — manuelle**
1. **New → Static Site** → choisissez le dépôt `daara`.
2. Renseignez :
   - **Root Directory** : `deploy`
   - **Build Command** : `node build.js`
   - **Publish Directory** : `.`
3. **Create Static Site**.

## Étape 3 — Premier test (sans Supabase)
Ouvrez l'adresse fournie par Render (`https://daara-xxxx.onrender.com`).
✅ Vous devez voir un écran **« Configuration manquante »**, sans aucune donnée : l'hébergement fonctionne et l'application est bien verrouillée.

## Étape 4 — Brancher Supabase (vraie connexion)
1. https://supabase.com → **New project**.
2. **SQL Editor** : exécutez dans l'ordre `sql/01b_schema_enfants_7_tables.sql` puis `sql/03_membres_admin.sql`.
3. **Authentication → Users → Add user → Create new user** : votre e-mail + mot de passe, cochez **Auto Confirm User**.
4. **SQL Editor** :
   ```sql
   select app.bootstrap_daara('votre-email@exemple.com', 'Nom du Daara');
   ```
5. **Authentication** : désactivez **« Allow new users to sign up »**.
6. **Project Settings → API** : copiez **Project URL** et la **clé publique** (anon / publishable).
   ⚠️ Jamais la clé `service_role` / secrète : l'application et `build.js` la refusent.
7. Dans Render → votre site → **Environment** : ajoutez
   - `SUPABASE_URL` = l'adresse du projet
   - `SUPABASE_ANON_KEY` = la clé publique
8. **Manual Deploy → Clear build cache & deploy**.
9. Ouvrez le site : l'écran **« Connexion »** (e-mail + mot de passe) apparaît. Connectez-vous avec le compte de l'étape 3 → espace **Administrateur**.

## Étape 5 — Utiliser
- **Ajouter un professeur** : créez son compte dans Supabase (Authentication → Users), puis dans l'application **Administration → Utilisateurs et rôles**.
- **Reprendre des données saisies en mode local** : **Compte → Télécharger la sauvegarde → Analyser → Importer**.
- **Mettre à jour l'application** : modifiez les fichiers sur GitHub → Render redéploie tout seul.

## Droits
- **Administrateur** : tout (enfants, enseignants, niveaux, listes, paramètres, utilisateurs).
- **Professeur** : consultation, séances, fautes, appréciations, observations. Règles appliquées **dans la base** (RLS), pas seulement à l'écran.

## À savoir
- Partagés via Supabase : enfants (avec circoncision et établissement d'origine), niveaux, comptes, paramètres.
- **Encore enregistrés dans le navigateur de chaque appareil** : enseignants, séances de récitation, fautes, progression, validations et suivi de la récitation intégrale. Ils ne sont pas partagés entre utilisateurs ; faites des sauvegardes manuelles en attendant leur migration vers Supabase.
- L'offre gratuite de Render sert les sites statiques sans mise en veille.

## Dépannage
| Constat | Solution |
|---|---|
| « Configuration manquante » après avoir ajouté les variables | Refaire un déploiement avec **Clear build cache & deploy** |
| Le déploiement Render échoue avec « doivent être renseignées toutes les deux » | Renseigner `SUPABASE_URL` **et** `SUPABASE_ANON_KEY` (ou aucune des deux) |
| « Clé refusée » | Vous avez utilisé la clé secrète : prendre la clé publique |
| « E-mail ou mot de passe incorrect » | Vérifier le compte dans Supabase (confirmé, bon mot de passe) |
| Connexion réussie mais accès refusé | Le compte n'est rattaché à aucun Daara : relancer `app.bootstrap_daara` ou l'ajouter dans « Utilisateurs et rôles » |
| Message sur « circoncision » / « établissement d'origine » | Exécuter `sql/04_enfants_circoncision_etablissement.sql` |
