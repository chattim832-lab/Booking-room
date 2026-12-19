# Room Booking : reservation de salles

Application de reservation de salles pour un etablissement : les **etudiants** et les **enseignants** consultent les salles, reservent un creneau et gerent leur historique. L'API garantit qu'une salle ne peut pas etre reservee deux fois sur des creneaux qui se chevauchent : **le premier qui reserve gagne**.

Projet realise par Mohamed Ali Chatti (ISET), avec une chaine DevOps complete (Git, Docker, tests, CI).

## Fonctionnalites

- Inscription et connexion (JWT), avec deux roles : **etudiant** et **enseignant**.
- Liste des salles avec capacite et equipements.
- Reservation d'un creneau, avec **gestion des conflits horaires**.
- Historique des reservations et annulation (l'annulation libere le creneau).
- Emails de confirmation et d'annulation (envoi en arriere-plan).
- Client en **MVVM** (.NET MAUI).

## Regles metier

| Regle | Etudiant | Enseignant |
|---|---|---|
| Duree maximale d'une reservation | 2 heures | 4 heures |
| Reservations a venir en meme temps | 3 maximum | Illimite |
| Salles reservees aux enseignants (labo) | Refuse (403) | Autorise |

Autres regles : pas de reservation dans le passe, la fin doit etre apres le debut, deux creneaux bout a bout (10h-11h puis 11h-12h) sont autorises, on ne peut annuler que ses propres reservations.

## Architecture

```
Client .NET MAUI (MVVM)  --HTTP + JWT-->  API ASP.NET Core (.NET 10)  -->  PostgreSQL
  Vues XAML / ViewModels                    Auth | Salles | Reservations      contrainte anti-chevauchement
  ApiService                                Emails (file + service d'arriere-plan)
```

- **API** : controleurs REST, `BookingService` (regles metier), `TokenService` (JWT), file d'emails en arriere-plan (MailKit).
- **Base** : PostgreSQL 16 via Entity Framework Core (migrations versionnees).
- **Client** : .NET MAUI, MVVM avec CommunityToolkit.Mvvm (vues XAML, ViewModels, service HTTP unique).

### Comment est garanti « le premier gagne »

Deux niveaux de protection :
1. un controle applicatif renvoie un message clair (HTTP 409) dans le cas courant ;
2. une **contrainte PostgreSQL** (`EXCLUDE USING gist` sur la salle et la plage horaire) refuse deux reservations confirmees qui se chevauchent, meme si deux requetes arrivent exactement en meme temps. Un test lance 10 requetes simultanees sur le meme creneau : une seule reussit.

## Endpoints principaux

| Methode | Route | Role |
|---|---|---|
| POST | `/api/auth/register`, `/api/auth/login` | Creer un compte, se connecter |
| GET | `/api/rooms` | Lister les salles (authentifie) |
| POST | `/api/bookings` | Reserver (409 en cas de conflit) |
| GET | `/api/bookings/history` | Mon historique |
| DELETE | `/api/bookings/{id}` | Annuler ma reservation |

## Lancer le projet

Prerequis : .NET 10 SDK, PostgreSQL 16 (installe ou via Docker), Git.

```bash
git clone https://gitlab.com/MohamedaliChatti/room-booking.git
cd room-booking
```

**Base de donnees avec Docker** : copier `.env.example` en `.env` et renseigner les valeurs, puis `docker compose up -d db mailpit`.

**Configuration locale (secrets, jamais dans le depot)** :

```bash
dotnet user-secrets init --project src/RoomBooking.Api
dotnet user-secrets set "ConnectionStrings:Default" "Host=localhost;Port=5432;Database=roombooking;Username=roombooking;Password=..." --project src/RoomBooking.Api
dotnet user-secrets set "Jwt:Key" "<cle de 32 caracteres minimum>" --project src/RoomBooking.Api
dotnet user-secrets set "Auth:TeacherCode" "<code d'invitation enseignant>" --project src/RoomBooking.Api
```

**API** (applique les migrations au demarrage) : `dotnet run --project src/RoomBooking.Api --launch-profile http`

**Client** : `dotnet run --project src/RoomBooking.Mobile -f net10.0-windows10.0.19041.0`

Un compte **enseignant** se cree en saisissant le code d'invitation a l'inscription ; sans code, le compte est un compte etudiant.

## Tests

```bash
dotnet test tests/RoomBooking.Tests
```

- Tests unitaires : regles de chevauchement, durees, quotas, salles reservees, modeles d'emails.
- Tests d'integration (Docker requis, via Testcontainers) : conflits, **10 requetes simultanees**, regles par role, annulation.

## Qualite et DevOps

- Git : branche `main` protegee, une branche par fonctionnalite, fusion par Merge Request.
- Docker : `Dockerfile` multi-etapes (utilisateur non root) et `docker-compose.yml` (base, boite mail de test, API).
- CI GitLab (`.gitlab-ci.yml`) : build, tests unitaires, image Docker. Les runners gratuits de GitLab exigent une verification d'identite ; les memes commandes ont ete executees en local.
- Secrets : aucun mot de passe dans le depot (user-secrets et fichier `.env` ignore).

## Limites connues et pistes d'amelioration

- File d'emails en memoire : un redemarrage perd les emails en attente.
- Quota etudiant verifie avant l'insertion (deux requetes simultanees pourraient le depasser).
- Code d'invitation enseignant simple ; en production, validation par un administrateur.
- A venir : creneaux alternatifs en cas de conflit, jetons de rafraichissement.

## Chaine DevOps

```
Developpeur --push/MR--> GitLab (main protegee) --> GitLab Runner local (shell)
                                                      build -> test -> package
                                                      v
                     Registre prive (registry:2, localhost:5000) <-- image taguee SHA
                                                      |
                                       deploy/deploy.ps1 (pull, stop, run)
                                                      v
  Client MAUI --HTTP+JWT--> API (conteneur) --> PostgreSQL (volume pgdata)
                                 ^
                 Uptime Kuma (sonde /health) --> notification email (Mailpit)
```

| Composant | Role |
|---|---|
| GitLab.com | Code source, Merge Requests, CI |
| GitLab Runner (shell) | Execute les jobs sur la machine locale |
| registry:2 | Registre prive d'images (a la place de Harbor) |
| deploy/deploy.ps1 | Deploiement idempotent (equivalent de pyinfra) |
| Uptime Kuma | Supervision HTTP de /health |
| Mailpit | Boite mail de test (notifications) |

### Docker
Dockerfile multi-stage (SDK pour compiler, runtime ASP.NET pour executer), utilisateur non-root, `.dockerignore`, `docker-compose.yml` avec healthcheck et `depends_on: service_healthy`, volume nomme `pgdata`.

```bash
copy .env.example .env      # renseigner POSTGRES_PASSWORD, JWT_KEY, TEACHER_CODE
docker compose up -d --build
curl http://127.0.0.1:8080/health
```

### Pipeline CI (.gitlab-ci.yml)
| Job | Stage | Role |
|---|---|---|
| build | build | Restaure et compile la solution (Release) |
| unit-tests | test | 21 tests (regles metier, emails). Bloquant : un echec arrete la MR |
| docker-build | package | Construit l'image taguee `$CI_COMMIT_SHORT_SHA` + `latest`, uniquement sur main |

Le pipeline se declenche sur chaque Merge Request et chaque push sur main. Aucun secret en dur.

Limite : GitLab.com exige une verification d'identite pour executer les jobs (SMS indisponible, pas de carte). Un runner local est enregistre et les memes commandes ont ete executees en local.

### Registre et deploiement
```bash
docker run -d --name registry -p 5000:5000 -v registry-data:/var/lib/registry registry:2
docker tag room-booking-api:<SHA> localhost:5000/room-booking-api:<SHA>
docker push localhost:5000/room-booking-api:<SHA>
powershell -ExecutionPolicy Bypass -File deploy/deploy.ps1 -Tag <SHA>
```
Le script est idempotent : le relancer donne le meme resultat, la base reste dans le volume.

### Supervision
```bash
docker run -d --name uptime-kuma -p 3001:3001 -v uptime-kuma-data:/app/data louislam/uptime-kuma:1
```
Monitor HTTP sur `http://host.docker.internal:8080/health` (60 s, 2 essais), notification email vers Mailpit (http://localhost:8025).

### Demo
`powershell -ExecutionPolicy Bypass -File demo.ps1`


## Captures d'ecran

### Connexion et salles
![Connexion](docs/captures/01-connexion.png)
![Liste des salles](docs/captures/02-salles.png)

### Reservation et regles metier
![Reservation](docs/captures/03-reservation.png)
![Conflit de creneau](docs/captures/04-conflit.png)
![Duree maximale](docs/captures/05-duree.png)
![Salle reservee aux enseignants](docs/captures/06-labo-refuse.png)

### Historique et annulation
![Historique](docs/captures/07-historique.png)
![Annulation](docs/captures/08-annulation.png)
