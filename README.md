# Maktab Suite · مكتب

**A self-hosted, Arabic-first office suite built entirely from open-source software.**
Documents, spreadsheets, slides, drive, mail, calendar, meetings, chat, e-signature,
tasks, wiki, surveys, accounting, CRM, inventory, POS, HR, help desk, design and a
private AI assistant, behind **one login**, on **your own server**.

> حزمة مكتبية متكاملة تعمل على خادمك الخاص، مبنية بالكامل من برمجيات مفتوحة المصدر،
> بواجهة عربية أولاً ودعم كامل للكتابة من اليمين إلى اليسار، وتسجيل دخول موحّد لكل التطبيقات.

Maktab does not reinvent any app. It assembles mature open-source projects (Nextcloud,
Collabora, Odoo, Jitsi, Mattermost, Penpot and others) and adds the glue that makes
them one product:

- **One gateway.** Traefik with automatic Let's Encrypt HTTPS, one sub-domain per app.
- **One login.** Authentik SSO. It is configured automatically from
  `config/authentik/blueprints/maktab.yaml`.
- **One database server.** A shared PostgreSQL. Each app gets its own role and
  database, created idempotently on every start.
- **One portal.** A bilingual (Arabic/English, RTL) landing page and app directory in `portal/`.
- **Arabic defaults.** Nextcloud, Collabora, Mattermost, Jitsi and Roundcube start in
  Arabic, with the `Asia/Muscat` time zone and Omani locale.

The full app list with licences is in **[docs/APPS.md](docs/APPS.md)**.

| Portal (Arabic, RTL)                                | Portal (English)                                     |
| --------------------------------------------------- | ---------------------------------------------------- |
| ![Portal in Arabic](docs/screenshots/portal-ar.png) | ![Portal in English](docs/screenshots/portal-en.png) |

One sign-in at `auth.DOMAIN` opens every app. The Authentik launcher groups them by
bundle ([screenshot](docs/screenshots/sso-launcher.png)).

---

## Bundles

Turn bundles on with `COMPOSE_PROFILES` in `.env` (for example `office,comms`, or `all`).
Optional Odoo add-ons for **contracts & subscriptions** and **field service** come from the
Odoo Community Association: run `./scripts/odoo-addons.sh`, restart Odoo, then install
them from Odoo's Apps screen.

| Bundle           | Apps                                                                                                                                        | Approx. RAM |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------- | ----------- |
| core (always on) | Gateway, SSO, PostgreSQL, Valkey, portal                                                                                                    | 1.5 GB      |
| `office`         | Drive, Calendar, Contacts, Notes, Boards (Nextcloud) · Docs/Sheets/Slides (Collabora) · PDF tools · Records (Grist) · Diagrams · Whiteboard | 3 GB        |
| `comms`          | Mail server + webmail · Meet (Jitsi) · Chat (Mattermost) · Sign (DocuSeal)                                                                  | 3 GB        |
| `productivity`   | Tasks & Projects (Vikunja) · Wiki (Wiki.js) · Survey (LimeSurvey)                                                                           | 1 GB        |
| `business`       | Odoo: Accounting, Invoicing, CRM, Inventory, POS, HR, Website · Help Desk (Chatwoot)                                                        | 3 GB        |
| `creative`       | Design (Penpot)                                                                                                                             | 1.5 GB      |
| `ai`             | Private assistant (AnythingLLM + Ollama, model runs locally)                                                                                | 4–8 GB      |
| `dev`            | Code & CI: Git hosting, code review, issues, packages, CI (Forgejo)                                                                         | 0.5 GB      |

**Server sizing:** office + comms needs about 8 GB RAM and 4 vCPU. `all` needs
**16 GB minimum, 32 GB recommended**, plus disk for your files.

---

## Quick start

Requirements: a Linux server with Docker Engine 24+ and the Compose plugin, a domain,
and ports 80/443 open (plus 25/465/587/993 for mail, UDP 10000 for video and 2222 for
Git over SSH). **Step-by-step server guide: [docs/DEPLOY.md](docs/DEPLOY.md).**

```sh
git clone https://github.com/Tariq-AlNuaimi/maktab-suite.git && cd maktab-suite
./scripts/init-env.sh          # creates .env with fresh random secrets
nano .env                      # set DOMAIN, PUBLIC_IP, ACME_EMAIL, ADMIN_EMAIL, COMPOSE_PROFILES
docker compose up -d
```

**DNS:** point `DOMAIN` and `*.DOMAIN` (A records) at the server. For mail, also add
MX, SPF, DKIM and DMARC records. Stalwart's admin panel generates the DKIM and DNS
records for you.

**First sign-in**

| Where                                                                | User                                                                                                            | Password                                                                          |
| -------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------- |
| `https://auth.DOMAIN` (SSO, every app behind the gateway)            | `akadmin`                                                                                                       | `AUTHENTIK_BOOTSTRAP_PASSWORD` in `.env`                                          |
| `https://cloud.DOMAIN` (also has a **Log in with Authentik** button) | `admin`                                                                                                         | `NEXTCLOUD_ADMIN_PASSWORD`                                                        |
| `https://erp.DOMAIN`                                                 | create the first database in the web wizard; choose country **Oman** for the Omani chart of accounts and 5% VAT | —                                                                                 |
| `https://mailadmin.DOMAIN`                                           | `admin`                                                                                                         | `STALWART_ADMIN_PASSWORD`, then finish the setup wizard (IMAP/SMTP open after it) |
| `https://git.DOMAIN` (or the SSO button)                             | `forgejo-admin`                                                                                                 | `FORGEJO_ADMIN_PASSWORD`                                                          |
| `https://survey.DOMAIN/admin`                                        | `admin`                                                                                                         | `LIMESURVEY_ADMIN_PASSWORD`                                                       |
| Chat, Tasks, Wiki, Sign, Help Desk, Design, AI                       | the first account you create becomes admin                                                                      | —                                                                                 |

Create users once in Authentik (**Admin → Directory → Users**). They can then use
everything behind the gateway, and Drive via SSO.

### Try it on a laptop

Set `DOMAIN=maktab.localhost` and `COMPOSE_PROFILES=office`, then
`docker compose up -d` and open `https://maktab.localhost`. Browsers resolve
`*.localhost` to your machine. Certificates are self-signed, so accept the warning.

---

## How sign-in works

| Mode                                         | Apps                                                                                                | What the user sees                                                                                                                                                       |
| -------------------------------------------- | --------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **SSO gateway** (Authentik forward-auth)     | PDF, Records, Diagrams, Whiteboard, Mail admin, AI                                                  | Signs in once at `auth.DOMAIN`, then every gateway app opens directly. Records (Grist) also receives the user's identity, so it needs no second login.                   |
| **SSO via OpenID Connect** (auto-configured) | Drive / Calendar / Contacts / Docs (Nextcloud) · Tasks (Vikunja) · Design (Penpot) · Code (Forgejo) | A sign-in button named after the suite. Nextcloud's desktop and mobile sync apps keep working.                                                                           |
| **App's own accounts**                       | Chat, Wiki, Sign, Survey, ERP, Help Desk, Webmail                                                   | Each app has its own login. Wiki.js and Odoo can use OIDC: add a provider in Authentik, then connect it in the app's admin settings. Mattermost Team Edition has no SSO. |

OIDC sign-in needs a real domain: the apps fetch `https://auth.DOMAIN` from inside
their containers, which cannot work with `*.localhost`.

To put any app behind the gateway, add one label to its router:
`traefik.http.routers.<name>.middlewares=sso@docker`. Apps with mobile or
desktop clients (Nextcloud, Mattermost, mail) are deliberately not behind the
gateway, because it would break those clients.

---

## Operating it

```sh
docker compose ps                       # status
docker compose logs -f <service>        # logs
docker compose pull && docker compose up -d   # upgrade (pin versions in .env first)
./scripts/backup.sh                     # back up databases + volumes
```

**Upgrades.** Image versions are pinned in `.env` (`*_IMAGE` variables). Upgrade one
app at a time and read its release notes first. Nextcloud and Odoo must be upgraded
one major version at a time.

**Backups.** `scripts/backup.sh` writes `postgres.sql.gz` (every database) and one
tarball per volume. To restore: create a fresh `docker compose up -d postgres` and run
`gunzip -c postgres.sql.gz | docker compose exec -T postgres psql -U postgres`. Then
untar each volume back before starting the apps. Copy backups off the server.

**Adding a bundle later.** Add it to `COMPOSE_PROFILES` and run `docker compose up -d`.
The `db-init` service creates its database automatically.

---

## Security notes

- Every secret is generated by `scripts/init-env.sh`. `.env` is git-ignored; never commit it.
- Only Traefik (80/443), mail (25/465/587/993/4190), Jitsi media (UDP 10000) and Git
  over SSH (2222) are published. Databases and caches are reachable only on the internal Docker network.
- The portal sends a strict Content-Security-Policy and makes no third-party requests.
- Jitsi rooms are open to anyone with the link. For authenticated meetings, enable
  Jitsi's JWT or internal auth (`ENABLE_AUTH`).
- Traefik reads the Docker socket (read-only). On hardened hosts, use a socket proxy.
- AI runs fully locally. No prompt or document leaves your server.
- Grist's Python formulas run unsandboxed in this default setup. Only trusted users
  should create Grist documents, or enable gVisor (`GRIST_SANDBOX_FLAVOR=gvisor`).

## Hosting notes

- **IPv6-disabled hosts** are supported: Authentik and Collabora are bound to IPv4 explicitly.
- **Behind another proxy or load balancer:** forward 80/443 to Traefik as plain TCP
  (TLS passthrough), or switch Traefik's ACME challenge to DNS.
- **Kubernetes:** every component here has an official Helm chart. This compose
  file is the reference for how they are wired together.

## Repository layout

```
compose.yaml              entry point (includes stacks/*)
stacks/core.yaml          Traefik, Authentik, PostgreSQL, Valkey, portal, db-init
stacks/<bundle>.yaml      office, comms, productivity, business, creative, ai, dev
config/                   per-app configuration and first-boot hooks
portal/                   static bilingual portal (edit brand.js / apps.js to rebrand)
scripts/                  init-env.sh, backup.sh, odoo-addons.sh
docs/APPS.md              app map, licences, roadmap
docs/DEPLOY.md            server deployment guide
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues privately, as
described in [SECURITY.md](SECURITY.md).

## Licence

The glue in this repository (compose files, scripts, portal) is MIT-licensed (see [LICENSE](LICENSE)). Each
bundled application keeps its own licence (see [docs/APPS.md](docs/APPS.md)). All
names and logos belong to their owners. Maktab Suite is not affiliated with any of
these projects.
