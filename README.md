# E-Learning — Installation et démarrage sous Windows

L’application Flutter communique avec une API Node.js/Express, qui utilise une base PostgreSQL locale. Ce guide part d’une installation sur un nouveau poste. Si le projet est déjà téléchargé, ouvre PowerShell à sa racine et passe à la configuration de la base.

## 1. Prérequis

- **Git** et **Node.js 22** avec npm.
- **PostgreSQL** en cours d’exécution et **pgAdmin** pour administrer la base. Garde à portée de main le mot de passe du compte PostgreSQL créé à l’installation.
- **Flutter** avec Dart 3.11.1 ou supérieur dans la série 3.x. Pour le Web, utilise Chrome ou Edge. Pour Android, installe Android Studio et prépare un émulateur.

```powershell
git --version
node --version
npm.cmd --version
flutter doctor
```

Si tu dois récupérer le dépôt, exécute ces commandes depuis le dossier qui doit contenir le projet.

```powershell
git clone https://github.com/must1phae/e_learning.git
cd e_learning
```

## 2. Créer la base dans pgAdmin

1. Ouvre pgAdmin et connecte-toi à ton serveur PostgreSQL local.
2. Fais un clic droit sur **Databases → Create → Database**. Nomme la base **e_learning**, choisis **postgres** comme propriétaire si tu utilises ce compte, puis enregistre.
3. Dans l’arborescence, sélectionne **e_learning**, puis ouvre **Tools → Query Tool**. Vérifie que l’onglet est connecté à **e_learning**.
4. Ouvre le fichier [database.sql](database.sql) qui se trouve à la racine du projet. Exécute le script entier avec **F5**. Il crée les tables, les contraintes et les déclencheurs.
5. Actualise **Schemas → public → Tables**. Tu dois voir les tables du projet, dont **users**, **courses**, **lessons** et **quizzes**.

Ce script initialise une **base vide**. Si ta base de projet contient déjà les tables, passe à la vérification ci-dessous. Pour refaire une installation indépendante, crée une nouvelle base et utilise son nom dans **DB_NAME**.

```sql
SELECT current_database();

SELECT tablename
FROM pg_tables
WHERE schemaname = 'public'
ORDER BY tablename;
```

Sur une base neuve, la deuxième requête doit lister **12 tables**.

## 3. Configurer et démarrer le backend

Depuis la racine, crée **backend/.env** à partir du modèle. La condition conserve un fichier déjà configuré.

```powershell
if (-not (Test-Path backend/.env)) {
    Copy-Item .env.example backend/.env
}
notepad backend/.env
```

Vérifie que le fichier contient ces paramètres. Remplace les valeurs de **DB_PASSWORD** et de **JWT_SECRET**. Si ton serveur PostgreSQL utilise un autre port ou un autre utilisateur, adapte aussi les paramètres correspondants.

```dotenv
PORT=5000
DB_HOST=localhost
DB_PORT=5432
DB_NAME=e_learning
DB_USER=postgres
DB_PASSWORD=ton_mot_de_passe_PostgreSQL
DB_SSL=false
JWT_SECRET=remplace_par_une_cle_aleatoire
```

**DB_PASSWORD** est le mot de passe du compte PostgreSQL. **JWT_SECRET** signe les jetons utilisés lors de la connexion à l’application. Tu peux générer une clé locale avec cette commande et copier sa sortie dans **backend/.env**.

```powershell
node -e "console.log(require('node:crypto').randomBytes(32).toString('hex'))"
```

Garde le fichier **backend/.env** sur ta machine. Le dépôt l’ignore pour protéger les identifiants.

Dans le premier terminal, depuis la racine du projet :

```powershell
cd backend
npm.cmd ci
node server.js
```

Laisse ce terminal ouvert. Après une modification du **.env**, arrête le serveur avec **Ctrl+C**, puis relance **node server.js** depuis **backend**.

### Vérifier l’accès à PostgreSQL

Dans un autre terminal :

```powershell
Invoke-RestMethod http://localhost:5000/api/test-db
```

La réponse doit afficher **success = True**. Ce test vérifie la connexion entre l’API et PostgreSQL. La liste des tables à l’étape 2 vérifie l’installation du schéma.

## 4. Lancer Flutter

Dans un deuxième terminal ouvert à la racine du projet :

```powershell
cd mobile
flutter pub get
flutter devices
```

Choisis ensuite une cible.

| Cible | Commande depuis **mobile** | Adresse API par défaut |
|---|---|---|
| Chrome | **flutter run -d chrome** | **http://localhost:5000** |
| Edge | **flutter run -d edge** | **http://localhost:5000** |
| Émulateur Android | **flutter run -d ID_APPAREIL** | **http://10.0.2.2:5000** |

Pour Android, lance l’émulateur depuis Android Studio et remplace **ID_APPAREIL** par l’identifiant affiché par **flutter devices**. Le port de la page Flutter Web peut changer à chaque lancement. L’API garde son propre port **5000**.

Si tu changes le port de l’API, relance Flutter avec **API_BASE_URL** adapté à la cible. Exemple pour Chrome si le backend utilise le port 5001 :

```powershell
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:5001
```

## 5. Tester le parcours étudiant

1. Depuis l’écran de connexion Flutter, clique sur **Créer un compte étudiant**.
2. Saisis un nom, une adresse email de test unique et un mot de passe d’au moins 8 caractères.
3. Après la confirmation, utilise les mêmes identifiants sur l’écran de connexion. L’application doit ouvrir **Accueil étudiant**.

## Dépannage rapide

| Symptôme | Vérification |
|---|---|
| Le navigateur ou PowerShell ne joint pas l’API | Vérifie que **node server.js** tourne encore et que le port utilisé correspond à **PORT**. |
| **/api/test-db** renvoie une erreur | Vérifie que PostgreSQL tourne, puis contrôle **DB_HOST**, **DB_PORT**, **DB_NAME**, **DB_USER** et **DB_PASSWORD**. |
| L’inscription échoue et la table **users** est introuvable | Vérifie que **database.sql** a été exécuté dans la base utilisée par le backend. |
| L’inscription réussit et la connexion renvoie une erreur du serveur | Vérifie **JWT_SECRET** dans **backend/.env**, puis redémarre Node.js. |
| Flutter Web indique une erreur CORS | Ouvre l’URL locale proposée par Flutter, sur **localhost** ou **127.0.0.1**, et utilise le mode de développement du backend. |
| **npm.ps1** est bloqué par PowerShell | Utilise **npm.cmd ci** depuis **backend**. |
