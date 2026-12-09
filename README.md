# Maktab Suite · مكتب

**A self-hosted, Arabic-first office suite built entirely from open-source software.**
Documents, spreadsheets, slides, drive, mail, calendar, meetings, chat, e-signature,
tasks, wiki, surveys, accounting, CRM, inventory, POS, HR, help desk, design and a
private AI assistant, behind **one login**, on **your own server**.

> حزمة مكتبية متكاملة تعمل على خادمك الخاص، مبنية بالكامل من برمجيات مفتوحة المصدر،
> بواجهة عربية أولاً ودعم كامل للكتابة من اليمين إلى اليسار، وتسجيل دخول موحّد لكل التطبيقات.

Maktab does not reinvent any app. It assembles mature open-source projects (Nextcloud,
Collabora, Odoo, Jitsi, Matrix, Penpot and others) and adds the glue that makes
them one product:

- **One gateway.** Traefik with automatic Let's Encrypt HTTPS, one sub-domain per app.
- **One login.** Authentik SSO with a Maktab-branded sign-in page. It is configured
  automatically from `config/authentik/blueprints/maktab.yaml`. Drive, Chat, Tasks,
  Design, Code and Business (Odoo) open straight from that sign-in, with no second login.
- **One look.** The gateway adds the same Maktab bar to the top of every app: home, an
  app switcher, your account and sign-out, in Arabic or English. Apps carry the Maktab
  name, logo and colours where they allow it. See `config/traefik/` and `portal/_maktab/`.
- **One database server.** A shared PostgreSQL. Each app gets its own role and
  database, created idempotently on every start.
- **One portal.** A bilingual (Arabic/English, RTL) landing page and app directory in `portal/`.
- **Arabic defaults.** Nextcloud, Collabora, Jitsi and Roundcube start in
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
Optional Odoo add-ons for **contracts & subscriptions**, **field service**, **payroll** (Odoo
Community Association) and **school & nursery** (OpenEduCat): run `./scripts/odoo-addons.sh`,
restart Odoo, then install them from Odoo's Apps screen. **Thawani** online payments (cards
and OmanNet) ship with the suite as an Odoo module: install _Payment Provider: Thawani_.

| Bundle           | Apps                                                                                                                                        | Approx. RAM |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------- | ----------- |
| core (always on) | Gateway, SSO, PostgreSQL, Valkey, portal                                                                                                    | 1.5 GB      |
| `office`         | Drive, Calendar, Contacts, Notes, Boards (Nextcloud) · Docs/Sheets/Slides (Collabora) · PDF tools · Records (Grist) · Diagrams · Whiteboard | 3 GB        |
| `comms`          | Mail server + webmail · Meet (Jitsi) · Chat (Matrix/Element) · Sign (DocuSeal)                                                              | 3 GB        |
| `productivity`   | Tasks & Projects (Vikunja) · Wiki (Wiki.js) · Survey (LimeSurvey)                                                                           | 1 GB        |
| `business`       | Odoo: Accounting, Invoicing, CRM, Inventory, POS, HR, Website · Help Desk (Chatwoot)                                                        | 3 GB        |
| `creative`       | Design (Penpot)                                                                                                                             | 1.5 GB      |
| `ai`             | Private assistant (AnythingLLM + Ollama, model runs locally)                                                                                | 4–8 GB      |
| `dev`            | Code & CI: Git hosting, code review, issues, packages, CI (Forgejo)                                                                         | 0.5 GB      |

**Server sizing:** office + comms needs about 8 GB RAM and 4 vCPU. `all` needs
**16 GB minimum, 32 GB recommended**, plus disk for your files.

---

## Install

You need a server with **Ubuntu 24.04 or Debian 12** (see the sizes in
[docs/DEPLOY.md](docs/DEPLOY.md#1-choose-a-server)) and a domain whose DNS you
control. Pick one of the two ways below. Both do everything for you:

- install Docker;
- open the firewall;
- wait for your DNS;
- create every password and secret;
- start the apps;
- turn on nightly backups and security updates;
- tell you where to sign in.

**A. No terminal: paste and go.** When you create the server, paste
[`deploy/cloud-init.yaml`](deploy/cloud-init.yaml) into the provider's
**Cloud config / User data** box. Change its last line (domain, email, apps,
password), create the server, then point `example.om` and `*.example.om` at its
IP. About 30 minutes later, open `https://example.om`.

**B. One command.** Log in to the server and run:

```sh
curl -fsSL https://raw.githubusercontent.com/Tariq-AlNuaimi/maktab-suite/main/install.sh -o install.sh
sudo bash install.sh
```

It asks for your domain, your email, which apps you want and an admin
password, and shows the DNS records to add if they are missing. Run
`sudo bash /opt/maktab-suite/install.sh` again at any time to update.

The step-by-step manual route is in [docs/DEPLOY.md](docs/DEPLOY.md).

**First sign-in**

If you used the installer, every password in this table is the admin password
you chose. It is also saved in `credentials.txt` in the install folder.

| Where                                                                 | User                                                                                                    | Password                                                                          |
| --------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------- |
| `https://auth.DOMAIN` (SSO, every app behind the gateway)             | `akadmin`                                                                                               | `AUTHENTIK_BOOTSTRAP_PASSWORD` in `.env`                                          |
| `https://cloud.DOMAIN/login?direct=1` (everyone else: one-click SSO)  | `admin`                                                                                                 | `NEXTCLOUD_ADMIN_PASSWORD`                                                        |
| `https://erp.DOMAIN/web/login?local=1` (everyone else: one-click SSO) | `ADMIN_EMAIL`; then set your company and country **Oman** (Omani chart of accounts, 5% VAT) in Settings | `ODOO_ADMIN_PASSWORD`                                                             |
| `https://mailadmin.DOMAIN`                                            | `admin`                                                                                                 | `STALWART_ADMIN_PASSWORD`, then finish the setup wizard (IMAP/SMTP open after it) |
| `https://git.DOMAIN/user/login?local=1` (everyone else: SSO)          | `forgejo-admin`                                                                                         | `FORGEJO_ADMIN_PASSWORD`                                                          |
| `https://survey.DOMAIN/admin`                                         | `admin`                                                                                                 | `LIMESURVEY_ADMIN_PASSWORD`                                                       |
| `https://wiki.DOMAIN/login?all=1` (everyone else: one-click SSO)      | `ADMIN_EMAIL`                                                                                           | `WIKIJS_ADMIN_PASSWORD`                                                           |
| `https://sign.DOMAIN`                                                 | `ADMIN_EMAIL`                                                                                           | `DOCUSEAL_ADMIN_PASSWORD`                                                         |
| `https://helpdesk.DOMAIN`                                             | `ADMIN_EMAIL`                                                                                           | `CHATWOOT_ADMIN_PASSWORD`                                                         |
| AI                                                                    | the first account you create becomes admin                                                              | —                                                                                 |

Create users once in Authentik (**Admin → Directory → Users**). They can then use
everything behind the gateway, and Drive, Chat, Tasks, Wiki, Design, Code and
Business sign them in with that account. Business (Odoo), Wiki and Code match an
existing account by e-mail, so keep Authentik's default that users cannot change
their own e-mail. The Wiki is private: only signed-in suite members can read it.

Sign, Help Desk and Wiki are set up for you on the first start (no setup forms),
with your admin e-mail and password. Still separate sign-ins (no single sign-on in
their free editions): Mail (your mailbox password), Sign, Help Desk, Surveys and
the AI assistant.

### Try it on a laptop

Install and start [Docker Desktop](https://docs.docker.com/get-docker/), then
run this (on Windows, inside WSL):

```sh
git clone https://github.com/Tariq-AlNuaimi/maktab-suite.git && cd maktab-suite
bash install.sh --local
```

Open `https://maktab.localhost` in Chrome or Firefox and accept the self-signed
certificate warning (once for each app address). Sign in as `akadmin` with the
password the installer shows. Pick `office` or `productivity` on a laptop; leave
`all` for a server.

Some sign-ins need a real domain, because the apps cannot reach the login server
from inside Docker under `*.localhost`:

- **Chat** signs in only through the suite login, so it cannot be used locally.
- The suite sign-in buttons in Drive, Tasks, Design and Code don't work; use
  their own logins (Drive `admin`, Design's password login, Code `forgejo-admin`).
- Mail cannot reach the internet.

---

## How sign-in works

| Mode                                         | Apps                                                                                                                                                   | What the user sees                                                                                                                                     |
| -------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **SSO gateway** (Authentik forward-auth)     | PDF, Records, Diagrams, Whiteboard, Mail admin, AI                                                                                                     | Signs in once at `auth.DOMAIN`, then every gateway app opens directly. Records (Grist) also receives the user's identity, so it needs no second login. |
| **SSO via OpenID Connect** (auto-configured) | Drive / Calendar / Contacts / Docs (Nextcloud) · Chat (Matrix) · Tasks (Vikunja) · Wiki (Wiki.js) · Design (Penpot) · Code (Forgejo) · Business (Odoo) | Opens straight on the Maktab sign-in page (once signed in, no second login). Nextcloud's desktop and mobile sync apps keep working.                    |
| **App's own accounts**                       | Sign, Survey, Help Desk, Webmail                                                                                                                       | Each app has its own login (set up for you; see the table above).                                                                                      |

OIDC sign-in needs a real domain: the apps fetch `https://auth.DOMAIN` from inside
their containers, which cannot work with `*.localhost`.

To put any app behind the gateway, add one label to its router:
`traefik.http.routers.<name>.middlewares=sso@docker`. Apps with mobile or
desktop clients (Nextcloud, Matrix, mail) are deliberately not behind the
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
