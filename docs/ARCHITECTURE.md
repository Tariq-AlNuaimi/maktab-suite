# Architecture

Maktab Suite is an integration layer. It writes no application code of its own
(apart from two small Odoo modules and a gateway plugin). It runs mature
open-source apps with Docker Compose and adds the parts that make them one
product: one gateway, one sign-in, one look, one database server and one portal.

```
                 Internet (80/443, mail ports, UDP 10000, SSH 2222)
                                    │
                         ┌──────────▼──────────┐
                         │  Traefik (gateway)  │  Let's Encrypt, one sub-domain per app
                         │  + maktabbar plugin │  injects the Maktab bar into every page
                         └──┬───────┬───────┬──┘
             forward-auth   │       │       │  plain routing (app signs in by OIDC)
          ┌─────────────────▼─┐     │       │
          │ Authentik (SSO)   │◄────┼───────┘  OIDC: Drive, Chat, Tasks, Wiki,
          │ branded flow,     │     │           Design, Code, Business
          │ blueprint-managed │     │
          └─────────┬─────────┘     │
                    │        ┌──────▼──────────────────────────────┐
                    │        │ Apps (one container or a few each)  │
                    │        │ Nextcloud, Collabora, Odoo, Synapse │
                    │        │ Jitsi, Penpot, Vikunja, Wiki.js ... │
                    │        └──────┬──────────────────────┬───────┘
              ┌─────▼───────────────▼─────┐        ┌───────▼───────┐
              │ PostgreSQL (shared)       │        │ Valkey        │
              │ one role + database / app │        │ (shared cache)│
              └───────────────────────────┘        └───────────────┘
```

## Files

| Path                           | What it is                                                                                        |
| ------------------------------ | ------------------------------------------------------------------------------------------------- |
| `compose.yaml`                 | Entry point. Includes every file in `stacks/`.                                                    |
| `stacks/core.yaml`             | Always on: Traefik, Authentik, PostgreSQL, Valkey, the portal and `db-init`.                      |
| `stacks/<bundle>.yaml`         | One file per bundle. Every service carries `profiles: [<bundle>, all]`.                           |
| `.env.example`                 | Every setting, secret placeholder (`__GENERATE__`) and pinned image version.                      |
| `install.sh`                   | The installer and updater. Idempotent; re-run it to update.                                       |
| `scripts/`                     | `init-env.sh` (secrets), `backup.sh`, `restore.sh`, `odoo-addons.sh`.                             |
| `config/authentik/blueprints/` | Users, groups, OIDC providers, app tiles, branding and the sign-in flow, applied as code.         |
| `config/traefik/`              | The bar plugin (Go, with tests) and `make-bar.py`, which generates the bar from `portal/apps.js`. |
| `config/<app>/`                | Per-app settings and one-shot setup scripts (first admin, SSO wiring, branding).                  |
| `config/postgres/init-dbs.sh`  | Creates each app's role and database on every start; safe to re-run.                              |
| `portal/`                      | Static bilingual portal. Also the public project site (website mode on `vercel.app`).             |
| `deploy/cloud-init.yaml`       | Paste-and-go server setup that runs `install.sh --yes`.                                           |

## How a request flows

1. **Gateway.** Traefik terminates TLS and routes by host name
   (`cloud.DOMAIN`, `erp.DOMAIN`, ...). It strips any client-sent identity
   headers before anything else.
2. **Sign-in.** Apps with their own OIDC support (Nextcloud, Synapse, Vikunja,
   Wiki.js, Penpot, Forgejo, Odoo) send the user to Authentik and back; the
   setup scripts in `config/<app>/` register them, and `client_whitelist` /
   auto-login settings skip their extra "continue" pages. Apps without login
   (PDF tools, diagrams, whiteboard, Grist) sit behind Traefik forward-auth:
   Authentik checks the session and Traefik passes only `X-authentik-email` and
   `X-authentik-uid` (ASCII only; some Java apps reject non-ASCII headers).
3. **One look.** The `maktabbar` plugin inserts `config/traefik/bar.html` after
   `<body>` in HTML responses. The bar's CSS and JS come from the portal
   (`portal/_maktab/`). The language follows the `maktab_lang` cookie the
   portal sets for the whole domain.
4. **Data.** Each app has its own PostgreSQL role and database; files live in
   named volumes (`maktab_<name>`).

## Design decisions

- **Compose, not Kubernetes.** The target is one server run by a small office.
- **Profiles for bundles.** `COMPOSE_PROFILES` picks bundles; `all` turns on everything.
- **Shared PostgreSQL** to save RAM; `max_connections=400` and per-app pool caps
  (Odoo `--db_maxconn`) keep all bundles within it.
- **Configuration as code.** The Authentik blueprint and the setup sidecars
  make a fresh install reach the same state with no clicking.
- **OSI licences only.** Every app is under an OSI-approved licence; open-core
  apps use only their open editions. See `docs/APPS.md`.

## Known limits

- One flat internal Docker network (see the README's **Security notes**).
- Traefik reads the Docker socket (read-only).
- Mail, Sign, Help Desk, Surveys and AI keep their own sign-ins: their free
  editions have no SSO.
