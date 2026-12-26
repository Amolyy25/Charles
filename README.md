# Charles : backend

Base de liens malveillants/phishing agrégée depuis des flux publics, exposée à l'app iOS Charles
sous forme de **snapshot binaire** (hashs de 8 octets) + une petite API.

```
flux publics ──► ingest (toutes les heures) ──► SQLite (WAL) ──► snapshot.bin ──► API /v1 ──► Caddy (HTTPS) ──► app iOS
```

- **Stack :** Python 3.12, FastAPI, SQLite (WAL), SQLAlchemy, httpx, pytest. Docker Compose : `api` + `ingest` + `caddy`.
- **Vie privée :** pas de tracking, pas d'access log, aucune IP stockée (même hachée : la clé de rate limiting
  n'existe qu'en mémoire), aucune URL en clair : l'app n'envoie que des hashs de 8 octets.
- **Sources et licences :** voir [SOURCES.md](SOURCES.md) (à lire avant toute distribution publique).

## Normalisation (contrat avec l'app iOS)

L'app doit produire **exactement** les mêmes chaînes. Règles dans la docstring de [app/normalize.py](app/normalize.py),
cas de test dans [tests/vectors.json](tests/vectors.json) (44 cas : entrée → normalisé → `hash8` en hexadécimal).
`hash8` = 8 premiers octets de SHA-256 de la chaîne normalisée (UTF-8). Fais passer ces 44 vecteurs dans les tests unitaires iOS.

## Installation locale

```bash
cd Charles
python3 -m venv .venv
.venv/bin/pip install -r requirements-dev.txt
cp .env.example .env
.venv/bin/pytest -q                     # tests sans accès réseau
```

Lancer l'ingestion (télécharge les vrais flux) puis l'API. URLhaus exige une clé abuse.ch gratuite
(https://auth.abuse.ch/) dans `.env` (`ABUSECH_AUTH_KEY`) ; sans elle cette source est ignorée, les 2 autres tournent :

```bash
.venv/bin/python -m app.ingest.runner                       # une ingestion → data/charles.db + data/snapshot.bin
.venv/bin/python scripts/verify_snapshot.py data/snapshot.bin
.venv/bin/uvicorn app.main:create_app --factory --no-access-log   # http://127.0.0.1:8000
```

Tester l'API :

```bash
curl -s localhost:8000/healthz
curl -s localhost:8000/v1/snapshot/meta
curl -s -o snap.bin -D - localhost:8000/v1/snapshot -H 'Accept-Encoding: gzip' --compressed
curl -s -X POST localhost:8000/v1/check -H 'content-type: application/json' \
  -d '{"domainHash":"0123456789abcdef","urlHash":"fedcba9876543210"}'
curl -s -X POST localhost:8000/v1/report -H 'content-type: application/json' \
  -d '{"urlHash":"fedcba9876543210","comment":"fausse page de connexion"}'
```

## API

| Route | Rôle |
|---|---|
| `GET /healthz` | état : 200, ou 503 si la base est inaccessible **ou si aucune ingestion n'a eu lieu depuis 3 × `INGEST_INTERVAL_SECONDS`** (à brancher sur un ping externe) |
| `GET /confidentialite` | politique de confidentialité (page statique servie par Caddy, `site/`) |
| `GET /v1/snapshot/meta` | `{version, nDomains, nUrls, sizeBytes, sha256}` (taille non compressée) |
| `GET /v1/snapshot` | binaire `LNKSF1`, gzip si accepté, `ETag` + `If-None-Match` → 304 |
| `POST /v1/check` | `{domainHash, urlHash}` → `{verdict: malicious\|suspicious\|unknown, score}` |
| `POST /v1/analyze` | `{url}` → `{score, verdict: safe\|suspicious\|malicious, host, finalUrl, partial, signals[]}` (60/h par client) |
| `POST /v1/analyze/preview` | `{url}` → `{host, signals[]}` : premiers indices (adresse, listes, âge, cadenas) sans ouvrir la page ni verdict, à montrer pendant `/v1/analyze` (60/h par client) |
| `POST /v1/report` | `{urlHash, comment?}` → 202 (10/h par client) |

Format du snapshot : `"LNKSF1"` (6 o) · version u32 BE (timestamp unix) · nDomains u32 BE · nUrls u32 BE ·
nDomains × 8 o triés · nUrls × 8 o triés. Les hash8 sont comparés octet par octet (ordre lexicographique).

Côté app : télécharge le snapshot, cherche d'abord en local (recherche dichotomique). En cas de match,
confirme avec `/v1/check` avant d'alerter (les hash de 8 octets peuvent entrer en collision : faux positifs très rares).

## Analyse approfondie (`POST /v1/analyze`)

Utilisée par l'onglet « Vérifier » de l'app. **Reçoit l'URL en clair** (comme son aperçu
`/v1/analyze/preview`) : jamais écrite sur disque ni journalisée. Code : [app/analyze/](app/analyze/) (moteur) et [app/renderer.py](app/renderer.py) (navigateur).

Le score de confiance (0-100 %, 100 = fiable) part de 60 et chaque signal ajoute ou retire des points
([app/analyze/signals.py](app/analyze/signals.py)) ; chaque signal est renvoyé avec une phrase d'explication.

| Famille | Signaux |
|---|---|
| Adresse | `http` non chiffré, IP au lieu d'un nom, `@` trompeur, punycode/homographes, marque citée hors domaine officiel, typosquat (« paypa1 », « arnazon »), raccourcisseur, extension à risque, mots-appâts (colis, compte, vérifier…) |
| Réseau | domaine inexistant (DNS), certificat TLS invalide/expiré, âge du domaine (RDAP, registre officiel) |
| Page (Chromium) | redirections (et site final réévalué), formulaire de mot de passe ou de carte, page qui imite une marque, formulaire envoyé vers un autre site |
| Listes | flux de menaces (plafonne à 5 %), allowlist Tranco top 10 000 (plancher 85 % sans signal grave) |

Vitesse : un lien déjà listé comme malveillant reçoit sa réponse sans ouvrir la page ; les demandes simultanées du même
lien partagent une seule analyse ; un résultat complet est réutilisé 10 minutes, en mémoire vive seulement (clé =
empreinte salée), sauf si l'adresse de départ ou d'arrivée porte des paramètres, un fragment, ou un chemin qui ressemble à un identifiant,
un code ou un e-mail.

Verdict : ≥ 70 % fiable, < 35 % dangereux (seulement avec un signal grave ou une liste), sinon suspect.
Marques surveillées : [app/analyze/brands.py](app/analyze/brands.py) (à enrichir).

Le navigateur tourne dans le conteneur `renderer` ([Dockerfile.renderer](Dockerfile.renderer)) : réseau Docker
séparé (ne voit que l'API), système de fichiers en lecture seule, aucune capacité, 2 Go max. Garde anti-SSRF :
toute connexion vers une IP non publique (127.0.0.1, 10.x, 169.254.169.254, réseau Docker…) est refusée, côté API
(DNS, TLS) comme dans le navigateur. Chromium est forcé de passer par un mandataire local
([app/analyze/guard_proxy.py](app/analyze/guard_proxy.py)) qui résout chaque nom une seule fois et se connecte à
l'IP vérifiée : pas de « DNS rebinding », WebSockets compris, ports web uniquement. Une analyse dure 35 s au plus (504 sinon). La version de l'image Playwright doit suivre celle de `playwright`
dans [requirements-renderer.txt](requirements-renderer.txt).

## Déploiement sur un VPS OVH (Ubuntu)

Prérequis : un VPS Ubuntu 22.04/24.04, un nom de domaine (ex. `api.persn.me`) dont tu gères la zone DNS.

**1. DNS.** Dans la zone DNS du domaine, crée un enregistrement `A` : `api.persn.me → IPv4 du VPS`
(et `AAAA` vers l'IPv6 si tu en as une). Attends la propagation : `dig +short api.persn.me` doit renvoyer l'IP.
Caddy ne peut obtenir le certificat que si le DNS pointe déjà sur le serveur.

**2. Accès et mises à jour.**

```bash
ssh ubuntu@IP_DU_VPS            # l'utilisateur dépend de l'image OVH (ubuntu / debian / root)
sudo apt update && sudo apt -y upgrade
```

**3. Pare-feu `ufw`** (autorise SSH **avant** d'activer, sinon tu te coupes l'accès) :

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow OpenSSH
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw allow 443/udp
sudo ufw enable
sudo ufw status verbose
```

Attention : Docker publie ses ports en contournant `ufw`. Ici seuls 80/443 sont publiés (Caddy) ; l'API (8000)
n'est volontairement **pas** publiée. Ne rajoute jamais de `ports:` sur `api` ou `ingest`.
Vérifie aussi le pare-feu du manager OVH s'il est activé : ouvre 80/443 là aussi.

**4. Docker** (dépôt officiel) :

```bash
sudo apt -y install ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo $VERSION_CODENAME) stable" | sudo tee /etc/apt/sources.list.d/docker.list
sudo apt update
sudo apt -y install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker $USER    # puis déconnecte/reconnecte-toi
```

**5. Code et configuration.**

```bash
sudo mkdir -p /opt/charles && sudo chown $USER /opt/charles
git clone <ton-depot> /opt/charles     # ou : rsync -av ./Charles/ ubuntu@IP:/opt/charles/
cd /opt/charles
cp .env.example .env
nano .env        # DOMAIN=api.persn.me  +  ABUSECH_AUTH_KEY=<ta clé gratuite https://auth.abuse.ch/>
```

Ne committe jamais `.env`.

**6. Démarrage.**

```bash
docker compose up -d --build
docker compose ps                      # api (healthy), ingest, renderer (healthy), caddy : Up
docker compose logs -f ingest          # première ingestion (quelques minutes)
curl -s https://api.persn.me/healthz
curl -s https://api.persn.me/v1/snapshot/meta
```

Le snapshot n'existe qu'après la première ingestion : jusque-là, `/v1/snapshot*` répond 503.
Les services redémarrent seuls au reboot (`restart: unless-stopped`).

**7. Mise à jour du code.**

```bash
cd /opt/charles && git pull && docker compose up -d --build
```

## Forcer une ingestion

```bash
docker compose exec ingest python -m app.ingest.runner
```

Si un flux a légitimement beaucoup rétréci (alerte `ALERT ... database untouched` à chaque run), accepte sa nouvelle taille :
`docker compose exec ingest python -m app.ingest.runner --accept-drop urlhaus`.

Un verrou empêche deux ingestions simultanées (si la boucle tourne, la commande l'indique et sort).
Suivi : `docker compose logs --tail 50 ingest`. Les lignes `ALERT source=...` signalent un flux vide ou
en chute de plus de 80 % : la base n'a alors pas été touchée pour cette source.

## Sauvegarde de la base

Sauvegarde à chaud (cohérente pendant une ingestion), vérifiée, 7 copies conservées dans le volume :

```bash
docker compose exec -T api python scripts/backup_db.py            # → /data/backups/charles-AAAAMMJJ-HHMMSS-….db
docker compose cp api:/data/backups/. ./backups                      # copie sur l'hôte
```

Automatiser (cron de l'utilisateur, tous les jours à 3 h) puis **copie les fichiers hors du VPS**
(poste perso, stockage objet…) : une sauvegarde sur la même machine ne protège pas de la perte du serveur.

```bash
crontab -e
0 3 * * * cd /opt/charles && docker compose exec -T api python scripts/backup_db.py >/dev/null 2>&1 && docker compose cp api:/data/backups/. /opt/charles/backups
```

Restauration :

```bash
cd /opt/charles
docker compose stop api ingest
docker compose run --rm --no-deps -v "$PWD/backups:/restore:ro" api sh -c 'cp /restore/charles-XXXX.db /data/charles.db && rm -f /data/charles.db-wal /data/charles.db-shm'
docker compose up -d
docker compose exec ingest python -m app.ingest.runner     # régénère le snapshot
```

La base n'est de toute façon reconstructible qu'en partie (les signalements `reports` ne le sont pas) : les
entrées reviennent à l'ingestion suivante.

## Exploitation

- **Logs :** `docker compose logs api|ingest|caddy`. Rotation Docker (3 × 10 Mo). Pas d'access log, aucune URL ni IP.
- **Un seul worker API** (rate limiting en mémoire) : ne passe pas `--workers` au-dessus de 1.
- **Signalements à traiter :** `docker compose exec api python -c "import sqlite3;print(sqlite3.connect('/data/charles.db').execute(\"select id,hex(url_hash),created_at,comment from reports where status='pending' order by id\").fetchall())"`
- **Certificats :** gérés par Caddy, stockés dans le volume `caddy-data` (ne le supprime pas : limites Let's Encrypt).
- **Disque :** snapshot ≈ 8 octets × nombre d'entrées ; surveille `docker system df` et la taille de la base.

## Structure

```
app/            normalize.py · snapshot.py · snapshot_cache.py · ratelimit.py · main.py · api/v1.py
app/ingest/     base.py · urlhaus.py · openphish.py · phishing_database.py · policy.py · allowlist.py · runner.py
scripts/        verify_snapshot.py (relecture + dichotomie) · backup_db.py
tests/          vectors.json + tests pytest (normalisation, snapshot, ingestion sur fixtures, API, sauvegarde)
```
