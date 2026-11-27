# m1-automatisation-Villain-Marc

Projet fil rouge du Master 1 DFS « Ingénierie de l'automatisation ».

Le projet est un backend Supabase de ticketing multi-tenant, verrouillé par RLS. Chaque ticket créé déclenche un webhook vers n8n, qui le qualifie avec un agent IA, le met à jour et journalise le traitement. L'agent lit l'historique via un serveur MCP PostgreSQL en lecture seule (`tickets-mcp`). n8n expose aussi deux capacités métier en serveur MCP pour des hôtes IA externes.

```
Supabase (tickets) ──webhook INSERT──> tunnel Cloudflare ──> n8n [CORE]
                                                               ├─ agent IA (Gemini, repli Groq)
                                                               │    ├─ historique : MCP Client → tickets-mcp (dbhub, rôle mcp_readonly)
                                                               │    └─ escalade : [SUB] audit + Discord
                                                               └─ [OPS] en cas d'erreur

Hôte MCP externe ──Bearer──> tunnel Cloudflare ──> n8n [MCP] ──> [TOOL] historique, [SUB] escalade
```

## Démarrage quotidien

À faire à chaque reprise du projet. L'URL du tunnel change à chaque relance de `cloudflared`, d'où les étapes 2 et 4.

1. Lancer le tunnel dans un terminal dédié et le laisser ouvert :

   ```bash
   cloudflared tunnel --url http://localhost:5678
   ```

   Noter l'URL `https://<mots>.trycloudflare.com` affichée dans l'encadré.

2. Dans `orchestration/.env`, remplacer `WEBHOOK_URL` par cette URL (sans `/` final).

3. Démarrer (ou redémarrer) n8n et le serveur MCP :

   ```bash
   cd orchestration
   docker compose up -d --force-recreate
   ```

4. Dans le dashboard Supabase, aller dans **Database > Webhooks > `on_ticket_mutation`** et mettre l'URL :

   ```
   https://<mots>.trycloudflare.com/webhook/ticket-webhook.
   ```

   Le point final fait partie du chemin.

   Les hôtes MCP externes (MCP Inspector, IDE) passent aussi par le tunnel : leur URL devient `https://<mots>.trycloudflare.com/mcp/capacites-support`.

5. Sur http://localhost:5678, vérifier que les 5 workflows sont en **Published**.

6. Contrôler que tout répond :

   ```bash
   # n8n : doit afficher 200
   curl -s -o /dev/null -w '%{http_code}\n' http://localhost:5678/healthz

   # serveur MCP : doit renvoyer "serverInfo":{"name":"DBHub MCP Server"...}
   curl -s http://localhost:8080/mcp \
     -H 'Content-Type: application/json' \
     -H 'Accept: application/json, text/event-stream' \
     -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"curl","version":"0"}}}'
   ```

7. Test de bout en bout : dans Bruno, lancer `scenario-3-nominal`. Une nouvelle exécution doit apparaître dans **Executions** du [CORE] et le ticket doit passer en `en_cours`.

## Installation (une seule fois)

### Prérequis

- Docker avec Docker Compose
- [Supabase CLI](https://supabase.com/docs/guides/cli) v3 ou plus
- [cloudflared](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/)
- [Bruno](https://www.usebruno.com/)
- Node.js, uniquement pour MCP Inspector (`npx @modelcontextprotocol/inspector`)

### 1. Base Supabase

```bash
supabase login
supabase link --project-ref <project-ref>
supabase db push --remote
```

Avec la CLI v3, `db push` sans `--remote` vise la stack locale.

Ensuite, dans le SQL Editor du dashboard, donner un mot de passe au rôle MCP (il n'est jamais versionné) :

```sql
ALTER ROLE mcp_readonly WITH LOGIN PASSWORD '<mot-de-passe>';
```

Le webhook `on_ticket_mutation` (table `tickets`, événement INSERT, méthode POST) se crée dans **Database > Webhooks**, comme le demande l'énoncé. Il n'est donc pas dans les migrations.

### 2. Fichier `orchestration/.env`

Ce fichier est ignoré par Git. Le créer avec :

```dotenv
N8N_ENFORCE_SETTINGS_FILE_PERMISSIONS=true
GENERIC_TIMEZONE=Europe/Paris
N8N_DEFAULT_BINARY_DATA_MODE=filesystem
WEBHOOK_URL=https://<mots>.trycloudflare.com
TICKETS_READONLY_DB_URL=postgres://mcp_readonly.<project-ref>:<mot-de-passe>@aws-0-eu-west-1.pooler.supabase.com:5432/postgres?sslmode=require
```

`TICKETS_READONLY_DB_URL` passe par le Session Pooler, car la connexion directe à Supabase est IPv6 uniquement.

### 3. Workflows n8n

Démarrer la stack (`docker compose up -d` dans `orchestration/`), puis importer les 5 workflows :

```bash
docker cp orchestration/workflows n8n_orchestrator:/tmp/workflows
docker exec n8n_orchestrator n8n import:workflow --separate --input=/tmp/workflows
```

Les IDs sont conservés à l'import, donc les liens entre workflows ([CORE] et [MCP] → [TOOL] et [SUB], et [OPS] comme Error Workflow) restent valides. Les credentials, eux, ne sont pas exportés. Il faut les recréer dans n8n, puis les sélectionner dans chaque nœud :

| Credential | Type n8n | Contenu |
|---|---|---|
| `Header Auth account` | Header Auth | nom `apikey`, valeur : clé secrète Supabase (`sb_secret_…`) |
| `Google Gemini(PaLM) Api account` | Google Gemini (PaLM) API | clé API Google AI Studio |
| `Groq account` | Groq | clé API Groq |
| `Discord Webhook account` | Discord Webhook | URL du webhook Discord |
| `Bearer Auth account 2` | Bearer Auth | jeton du serveur [MCP], généré avec `openssl rand -hex 32` |

Publier ensuite les 5 workflows.

### 4. Bruno

Ouvrir la collection `bruno/M1-automatisation/`, puis renseigner dans l'environnement `Supabase` les variables secrètes :

- `baseUrl` : `https://<project-ref>.supabase.co/rest/v1`
- `publishableKey` : clé publishable Supabase
- `secretKey` : clé secrète Supabase

## Structure

| Dossier | Contenu |
|---|---|
| `supabase/migrations/` | Schéma, RLS, tables de logs, rôle `mcp_readonly`. Une migration par changement, jamais modifiée après application. |
| `orchestration/` | `docker-compose.yml` : `n8n` (port 5678) et `tickets-mcp` (dbhub, `127.0.0.1:8080`). |
| `orchestration/workflows/` | Exports JSON des workflows [CORE], [SUB], [OPS], [TOOL] et [MCP]. |
| `bruno/M1-automatisation/` | Cahier de recette API : RLS, webhook, idempotence, scénarios IA, injection. |
| `docs/` | Relevés demandés par les TP (benchmark LLM). |

## Points d'attention

- **Aucun secret versionné.** Avant chaque commit d'export n8n, vérifier l'absence de `sb_secret` et d'URL de webhook Discord :

  ```bash
  grep -rE 'sb_secret|discord(app)?\.com/api/webhooks' orchestration/workflows/ || echo OK
  ```

- **Mettre à jour un export** :

  ```bash
  docker exec n8n_orchestrator n8n export:workflow --id=<id> --pretty --output=/tmp/wf.json
  docker cp n8n_orchestrator:/tmp/wf.json "orchestration/workflows/<nom>.json"
  ```

  Retirer ensuite les clés `shared` et `versionMetadata`.

- **Serveur MCP depuis n8n** : l'adresse est `http://tickets-mcp:8080/mcp` (réseau Docker), et non `localhost`. dbhub refuse tout autre nom d'hôte, d'où `--allowed-hosts tickets-mcp` dans le compose.
