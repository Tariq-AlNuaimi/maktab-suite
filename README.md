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

**Website:** [maktab-suite.vercel.app](https://maktab-suite.vercel.app) ·
**Status:** early release (0.x), see [CHANGELOG.md](CHANGELOG.md) and
[Project status](#project-status) before running it for a business.

---

## Bundles

Turn bundles on with `COMPOSE_PROFILES` in `.env` (for example `office,comms`, or `all`).
Optional Odoo add-ons for **contracts & subscriptions**, **field service**, **payroll** (Odoo
Community Association) and **school & nursery** (OpenEduCat): run `./scripts/odoo-addons.sh`,
restart Odoo, then install them from Odoo's Apps screen. **Thawani** online payments (cards
and OmanNet) ship with the suite as an Odoo module: install _Payment Provider: Thawani_.

| Bundle           | Apps                                                                                                                                        | Approx. RAM |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------- | ----------- |
| core (always on) | Gateway, SSO, PostgreSQL, Valkey, portal                                                                                                    | 2 GB        |
| `office`         | Drive, Calendar, Contacts, Notes, Boards (Nextcloud) · Docs/Sheets/Slides (Collabora) · PDF tools · Records (Grist) · Diagrams · Whiteboard | 5 GB        |
| `comms`          | Mail server + webmail · Meet (Jitsi) · Chat (Matrix/Element) · Sign (DocuSeal)                                                              | 3 GB        |
| `productivity`   | Tasks & Projects (Vikunja) · Wiki (Wiki.js) · Survey (LimeSurvey)                                                                           | 1 GB        |
| `business`       | Odoo: Accounting, Invoicing, CRM, Inventory, POS, HR, Website · Help Desk (Chatwoot)                                                        | 3 GB        |
| `creative`       | Design (Penpot)                                                                                                                             | 2 GB        |
| `ai`             | Private assistant (AnythingLLM + Ollama, model runs locally)                                                                                | 6 GB        |
| `dev`            | Code: Git hosting, code review, issues, packages (Forgejo)¹                                                                                 | 1 GB        |

¹ Forgejo Actions is switched on, but no CI runner ships with the suite: register a
[Forgejo runner](https://forgejo.org/docs/latest/admin/actions/) on another machine to run jobs.

The RAM column is what the installer adds up and checks before it starts. For the
server to buy (RAM, vCPU and disk per bundle mix), see
[docs/DEPLOY.md](docs/DEPLOY.md#1-choose-a-server): office + comms needs about 10 GB
RAM and 4 vCPU; `all` needs **16 GB minimum, 32 GB recommended**, plus disk for your files.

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

If you used the installer, the `akadmin` password is the one you chose (or the
one it generated). Every other account below has its own random password. All of
them are listed in `credentials.txt` in the install folder (readable only by root).
At the first sign-in you set up two-factor sign-in (an authenticator app, or a
security key / passkey); it is required for everyone by default.

| Where                                                                 | User                                                                                                    | Password                                                                          |
| --------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------- |
| `https://auth.DOMAIN` (SSO, every app behind the gateway)             | `akadmin`                                                                                               | `AUTHENTIK_BOOTSTRAP_PASSWORD` in `.env`                                          |
| `https://cloud.DOMAIN/login?direct=1` (everyone else: one-click SSO)  | `admin`                                                                                                 | `NEXTCLOUD_ADMIN_PASSWORD`                                                        |
| `https://erp.DOMAIN/web/login?local=1` (everyone else: one-click SSO) | `ADMIN_EMAIL`; then set your company and country **Oman** (Omani chart of accounts, 5% VAT) in Settings | `ODOO_ADMIN_PASSWORD`                                                             |
| `https://mailadmin.DOMAIN`                                            | `admin`                                                                                                 | `STALWART_ADMIN_PASSWORD`, then finish the setup wizard (IMAP/SMTP open after it; certificate: DEPLOY.md §7) |
| `https://git.DOMAIN/user/login?local=1` (everyone else: SSO)          | `forgejo-admin`                                                                                         | `FORGEJO_ADMIN_PASSWORD`                                                          |
| `https://survey.DOMAIN/admin`                                         | `admin`                                                                                                 | `LIMESURVEY_ADMIN_PASSWORD`                                                       |
| `https://wiki.DOMAIN/login?all=1` (everyone else: one-click SSO)      | `ADMIN_EMAIL`                                                                                           | `WIKIJS_ADMIN_PASSWORD`                                                           |
| `https://sign.DOMAIN`                                                 | `ADMIN_EMAIL`                                                                                           | `DOCUSEAL_ADMIN_PASSWORD`                                                         |
| `https://helpdesk.DOMAIN`                                             | `ADMIN_EMAIL`                                                                                           | `CHATWOOT_ADMIN_PASSWORD`                                                         |
| AI                                                                    | the first account you create becomes admin: open `https://ai.DOMAIN` yourself right after install       | —                                                                                 |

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

- **Chat** and **Design** sign in only through the suite login, so they cannot
  be used locally.
- The suite sign-in buttons in Drive, Tasks and Code don't work; use their own
  logins (Drive `admin`, Code `forgejo-admin`).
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
sudo bash install.sh                    # update: backup, new version, restart
./scripts/backup.sh                     # back up now (also runs nightly)
./scripts/restore.sh backups/<date>     # restore a backup (replaces all data)
```

**Updates.** Re-run `sudo bash install.sh` in the install folder. It takes a backup
into `backups/before-update-<date>` first (and stops if the backup fails, or if the
suite is not running so no backup can be taken), fetches the new version, then runs **that
version's** installer, so new settings and secrets are added before anything starts.

Which version is "new" depends on `MAKTAB_CHANNEL` in `.env`:

| Channel            | What an update installs                                                                                                                                                          |
| ------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `stable` (default) | The next release tag (`vX.Y.Z`), one release at a time until the newest, each only if every CI check passed on its commit and its tag is signed by a key in `.github/release-signers`. |
| `main`             | The latest commit on `main` (for testing; may be broken).                                                                                                                        |
| `hold`             | Nothing: the code stays where it is (set automatically after a rolled-back update).                                                                                              |

In a copy of the repository with no release yet, `stable` follows `main` and says so. If
GitHub refuses the CI check (60 requests an hour per IP without a token), run the update
with `GITHUB_TOKEN=<any read-only token>`. A local change
to the suite's files stops an update until you commit or undo it.
Every image is pinned to an exact release tag in `.env` (`*_IMAGE`, `*_TAG`;
Excalidraw, which publishes no releases, is pinned by digest). An update moves only the versions you left at the default; a
version you changed yourself is kept and reported. An update never skips a release:
each one is applied, backed up before and checked after, in turn. It refuses, before
changing anything, a PostgreSQL or Odoo major version change and a Nextcloud jump of
more than one major version: those need the manual steps in
[docs/DEPLOY.md](docs/DEPLOY.md#9-updates). See [CHANGELOG.md](CHANGELOG.md) for what changed.

After the restart, the installer waits until every app is running and healthy. If one
is not, it rolls back: by itself when nobody is at the terminal (cron, cloud-init), after
asking otherwise (`MAKTAB_AUTO_ROLLBACK=1` or `0` decides without asking), and sets
`MAKTAB_CHANNEL=hold`. A failed update always prints the rollback command. Images an update replaced are
removed once every app is healthy.

**Backups.** The installer schedules `scripts/backup.sh` every night at 02:30 and keeps
the newest 3 in `backups/` (readable only by root; 7 when nothing goes off the server;
`BACKUP_KEEP`). Short of disk space, a backup removes older ones first (never the
newest), and refuses to start if that is not enough (`BACKUP_MIN_FREE_GB`). Backups and
updates take turns (`.maktab.lock`); a failed backup is reported to `MONITOR_URL` until
one succeeds. Each backup holds every
database and every data volume, your `.env` and `credentials.txt`, a `MANIFEST` with the suite
version and app versions it was taken with, and checksums. Apps are backed up one at a
time: its files are copied while it keeps running, then it is paused (Drive also in
maintenance mode) while its databases are dumped and the files that changed meanwhile
are copied, so the two always match. An app is paused for that last part only:
seconds, even for a large Drive. Each backup still holds a full copy, so it runs at night.
`./scripts/restore.sh backups/<date>` checks the checksums, then replaces all data
with the backup; it also works on a fresh server after cloning this repository (if
the installer already ran there, add `--with-settings`: the restored apps need the
backup's secrets, and restore refuses to mix them). CI runs a whole backup,
change and restore cycle on every push (with the `productivity` bundle), and a restore
onto a fresh server; the other bundles' restores (Drive, ERP, Chat, Mail) are not
tested in CI, so do a restore drill with your own bundles.

A backup on the same disk does not survive losing the server. Set `BACKUP_REPOSITORY`
in `.env` to a [restic](https://restic.net) repository (S3-compatible storage,
Backblaze B2, a restic REST server, or a mounted disk) and every backup is also sent
there. Only what changed since the last backup is uploaded, everything is encrypted with
`backup.key`, and the repository keeps daily, weekly and monthly backups
(`BACKUP_REPOSITORY_KEEP`). Each backup ends with an `INDEX` of its files and their
checksums: a backup whose upload stopped halfway never counts, a fetch checks every
file, and old backups are removed whole. A failed upload is reported to `MONITOR_URL`
until one succeeds. To stop an intruder on the server from deleting the off-site
copies, use append-only or Object Lock storage
([docs/DEPLOY.md](docs/DEPLOY.md#off-site-backups-an-intruder-cannot-delete)).
To restore from it, on this server or a new one:

```sh
./scripts/offsite.sh list                           # backups in the repository
./scripts/offsite.sh fetch latest backups/offsite   # or a name from the list
sudo ./scripts/restore.sh backups/offsite
```

restic runs in its own container, so nothing extra is installed. CI sends a backup to a
repository, fetches it back and restores it on every push. If you prefer your own tool,
`BACKUP_COPY_CMD` runs a command on each backup folder instead, for example
`rclone copy {dir} myremote:maktab/{name}`.

**Encryption.** Every file of a backup except its `MANIFEST` and checksums is encrypted
with `backup.key` (the installer makes it; `BACKUP_KEY_FILE` points elsewhere). The key
is not inside the backups, so copy it somewhere safe off the server, such as a password
manager: a lost key means unreadable backups. To restore on another server, put the
key file there and run `./scripts/restore.sh --key <file> <backup-dir>`.

**Monitoring.** Every 5 minutes `scripts/check.sh` checks that every app is running and
healthy, that the disk has room (`MONITOR_MIN_FREE_PERCENT`), that the HTTPS certificate
is trusted and not about to expire, and that last night's backup succeeded. Problems go
to `/var/log/maktab-check.log` and, if you set `MONITOR_URL` (the installer asks), to a
monitor such as a free [healthchecks.io](https://healthchecks.io) check, which e-mails
you. Run `./scripts/check.sh` yourself at any time.

### Rolling back an update

If something is wrong after an update, the installer's last lines show the exact
command. In general, go back to the code and the data from before the update:

```sh
cd /opt/maktab-suite                     # your install folder
cp scripts/restore.sh /tmp/maktab-restore.sh   # the newest restore reads every backup format
git checkout <commit>                    # suite_commit in the backup's MANIFEST
sudo MAKTAB_DIR=$PWD bash /tmp/maktab-restore.sh --with-settings backups/before-update-<date>
```

`--with-settings` also restores the settings file from the backup (the current one
is kept as `.env.before-restore-<date>`), so every app runs the version its data was
saved with; a newer app version may have already changed the data's format. Data
written after the backup is lost. To take updates again later: `git checkout main`,
then `sudo bash install.sh`.

**Adding a bundle later.** Add it to `COMPOSE_PROFILES` and run `docker compose up -d`.
The `db-init` service creates its database automatically.

---

## Security notes

- Every secret is generated by `scripts/init-env.sh`. `.env` is git-ignored; never commit it.
- Only Traefik (80/443), mail (25/465/587/993/4190), Jitsi media (UDP 10000) and Git
  over SSH (2222) are published. Databases and caches are reachable only on the internal Docker network.
- The portal sends a strict Content-Security-Policy and makes no third-party requests.
- Two-factor sign-in is required for every suite account (`MAKTAB_MFA=skip` in
  `.env` makes it optional; not recommended).
- By default every suite account can open every app. `MAKTAB_APP_ACCESS=groups` in
  `.env` limits each app to the members of its group in Authentik (`app-drive`,
  `app-erp`, `app-chat`, `app-tasks`, `app-wiki`, `app-design`, `app-git`, and `app-web`
  for everything behind the shared gateway, which is allowed or refused together:
  PDF, Records, Diagrams, Whiteboard, AI, Webmail, Mail admin, Meet, the Office admin
  console, and the staff side of Sign, Help Desk and Survey). Administrators can
  always open every app. Admin tools keep a second lock: Mail admin needs the
  Stalwart admin password and the AI assistant has its own admin account.
- **Open to the public by design** (no suite sign-in): survey forms for respondents,
  the Help Desk chat widget and help center for customers, Sign's signing links for
  outside signers and Drive's public share links. (The Wiki's Guests group has no
  access; giving it some in Wiki admin, Groups, makes those pages public.) Meet rooms too with `MAKTAB_MEET_ACCESS=open`.
  Everything else needs the suite sign-in, with two-factor.
- Odoo accepts only sign-in tokens issued to Odoo, not a token another suite app
  received (Odoo's own OAuth module does not check this).
- Chat does not federate with other Matrix servers unless you allow them:
  `MATRIX_FEDERATION=matrix.org,partner.om` for a list, or `*` for all.
- The apps' own password sign-ins open only after the suite sign-in, so they are
  behind two-factor sign-in too, with their password-reset pages: Odoo, Drive, Code, Wiki (its sign-in page and its
  API), Survey admin, Sign (DocuSeal's sign-in and password reset), Help Desk (the
  agents' app and Chatwoot's sign-in API, so Chatwoot's phone app needs
  `MAKTAB_LOCAL_LOGIN=open`) and the whole Webmail site. CI checks each of these
  addresses for every bundle. If single sign-on is broken, `MAKTAB_LOCAL_LOGIN=open` in `.env` (then
  `docker compose up -d`) opens them until you set it back.
- No app accepts an account password from a script or sync app: Drive's sync apps
  and WebDAV need app passwords, Code's API and Git over HTTPS need access tokens,
  and Odoo's XML-RPC, JSON-RPC and session login are behind the suite sign-in
  (`MAKTAB_ODOO_API=open` allows them for integrations and Odoo's phone app; use an
  Odoo API key, not a password).
- Meetings (`meet.`) are for suite accounts only. `MAKTAB_MEET_ACCESS=open` lets
  anyone with a room link in (guests, and the Jitsi phone apps, which cannot use the
  suite sign-in).
- Backups are encrypted (GnuPG, AES-256) with `backup.key`, which the installer
  creates and which is never part of a backup: keep a copy off the server.
- Apps match suite accounts by username. A suite account can never take over an
  app's own local account (Drive, Code and Chat refuse to; Odoo never links an
  administrator), and names reserved for app administrators (`admin`, `root`,
  `forgejo-admin` and others) cannot sign in to the suite. Users cannot change their
  own username or e-mail (Authentik's default; keep it). Still, do not reuse the
  username of a deleted person: deactivate people instead of deleting them.
- Traefik never touches the Docker socket: it reads the list of containers through a
  socket proxy that answers only read-only queries (no exec, no creating or starting
  containers), on an internal network no app can reach.
- Every long-running container has a memory limit, so one runaway app cannot take
  the server down. To change one, add a `compose.override.yaml` with, for example,
  `services: {odoo: {mem_limit: 6g}}`.
- Records (Grist), PDF, Diagrams and Whiteboard each run on a network of their own,
  shared only with Traefik: no other container can reach them (Grist trusts the
  e-mail header the gateway sets), and they cannot reach the database, the cache or
  the sign-in server. The other apps still share one internal network with the
  database, so treat them as one trust zone: a compromised app could reach the
  others' internal ports (each still needs its own password or token).
- Each app's own admin account has its own random password (in `credentials.txt`);
  only the single sign-on admin uses the password you chose.
- AI runs fully locally. No prompt or document leaves your server.
- Grist's Python formulas run unsandboxed in this default setup. Only trusted users
  should create Grist documents, or enable gVisor (`GRIST_SANDBOX_FLAVOR=gvisor`).

## Hosting notes

- **IPv6-disabled hosts** are supported: Authentik and Collabora are bound to IPv4 explicitly.
- **Behind another proxy or load balancer:** forward 80/443 to Traefik as plain TCP
  (TLS passthrough), or switch Traefik's ACME challenge to DNS.
- **Kubernetes:** not supported by this repository. Most components publish Helm
  charts (official or community); this compose file shows how they are wired together.

## Repository layout

```
compose.yaml              entry point (includes stacks/*)
stacks/core.yaml          Traefik, Authentik, PostgreSQL, Valkey, portal, db-init
stacks/<bundle>.yaml      office, comms, productivity, business, creative, ai, dev
config/                   per-app configuration and first-boot hooks
portal/                   static bilingual portal (edit brand.js / apps.js to rebrand)
scripts/                  init-env.sh, backup.sh, restore.sh, odoo-addons.sh
docs/APPS.md              app map, licences, roadmap
docs/DEPLOY.md            server deployment guide
docs/ARCHITECTURE.md      how the pieces fit together
```

## Project status

Maktab Suite is young (first release December 2026) and maintained by one
person, [Tariq Al-Naaimi](https://github.com/Tariq-AlNuaimi), on a best-effort
basis. It was written with substantial help from an AI coding assistant. On
every push, CI (`.github/workflows/validate.yml`) runs the real installer on fresh
machines and checks:

- every bundle except AI installs and all its apps become healthy;
- a test record survives backup and restore, an off-site (restic) round trip, and
  backups in the earlier format;
- updating from the previous commit, then rolling back as described below, brings
  the data back;
- signing in through the suite gateway works end to end (and a wrong password, or a
  user outside an app's group, is refused);
- the health check reports a stopped app; the Odoo module tests pass.

Single sign-on into the apps that use OpenID Connect directly (Drive, Chat, Tasks,
Wiki, ERP, Design, Code) needs a real domain and certificate, so it is checked by hand
on a test server before releases, not in CI.

What that means for you:

- Try it on a spare server first, and test a restore before you rely on it.
- Servers install **releases whose commit passed CI** by default (`MAKTAB_CHANNEL=stable`,
  see [Updates](#updates)), and only if the release tag is signed by a key in
  `.github/release-signers`, checked against the list the server already has (a
  first install trusts the list in the copy it was started from). Until the first
  release is published, servers follow `main` and say so.
  How releases are cut and signed: [.github/RELEASING.md](.github/RELEASING.md).
  To stop updates entirely, set `MAKTAB_CHANNEL=hold`.
- An update always takes a backup first and tells you how to roll back
  ([Rolling back an update](#rolling-back-an-update)).
- The apps themselves (Nextcloud, Odoo, Matrix and others) are mature and
  maintained by their own projects; Maktab is the wiring between them.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and the [Code of Conduct](CODE_OF_CONDUCT.md).
AI assistants: start with [AGENTS.md](AGENTS.md). Report security issues privately,
as described in [SECURITY.md](SECURITY.md).

## Licence

The glue in this repository (compose files, scripts, portal) is MIT-licensed (see [LICENSE](LICENSE)); the two
Odoo modules in `config/odoo/addons/` are LGPL-3.0, like Odoo's own modules. Each
bundled application keeps its own licence (see [docs/APPS.md](docs/APPS.md)). All
names and logos belong to their owners. Maktab Suite is not affiliated with any of
these projects.
