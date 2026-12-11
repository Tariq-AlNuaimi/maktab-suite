# Changelog

All notable changes to Maktab Suite. Versions follow [Semantic Versioning](https://semver.org/):
a **major** version may need manual steps (they are listed here), a **minor**
version adds apps or features, a **patch** version fixes things. Re-run
`sudo bash install.sh` to update; it takes a backup first.

## [Unreleased]

## [0.2.0] - 2026-12-11

Update from 0.1.1 with `sudo bash install.sh` as usual. The update moves the mail
server's data into the backed-up volumes (see Fixed); take an off-server copy of the
last backup first if you run the comms bundle.

### Changed

- Drive (Nextcloud) may use 4 GB of memory, enough for about 50 active users
  (`NEXTCLOUD_MEM_LIMIT`); the office bundle now asks for 6 GB of RAM in all.
- The installer ends with a warning when backups stay on the server only or
  nobody is told of problems (`BACKUP_REPOSITORY`, `MONITOR_URL`).
- Updates go one release at a time, each backed up before and checked after, until
  the newest, so no release's upgrade steps are skipped.
- An update refuses, before changing anything, a PostgreSQL or Odoo major version
  change and a Nextcloud jump of more than one major version (DEPLOY.md, section 9).
- An update whose apps stay unhealthy rolls back by itself when nobody is at the
  terminal; at a terminal the default answer is now to roll back
  (`MAKTAB_AUTO_ROLLBACK=0` keeps the new version).
- Backups no longer take Drive (or any app) offline for the whole copy: each
  volume is copied while its app runs, then the app is paused only while its
  databases are dumped and the files that changed meanwhile are copied
  (`delta-<volume>.tar.gz`). Older backups still restore.

### Added

- CI restores a backup onto a fresh server: a new folder with no settings and no
  volumes, only the backup and its key (`restore.sh --key`).
- Outgoing e-mail for the apps (`SMTP_*` settings): the sign-in page offers a
  password reset by e-mail, and Drive, Sign and Help Desk send notifications.
  Without `SMTP_HOST` nothing changes.
- The mail server gets Traefik's trusted certificate for `mail.DOMAIN` for IMAP and
  SMTP, renewals included (`scripts/mail-cert.sh`, run by `check.sh`; one setting
  in the mail admin, DEPLOY.md section 7). The installer now installs `jq`.
- The health check (`check.sh`) reports a newer signed release once a day
  (`MONITOR_UPDATES=0` turns it off) and checks every site's certificate, not only
  the sign-in site's.
- `GITHUB_TOKEN` (any read-only token) lets an update ask GitHub about CI past the
  anonymous limit of 60 requests an hour, which shared cloud IPs can use up.

### Fixed

- Mail (Stalwart 1.x) kept its messages and settings outside the suite's volume, so
  backups missed them and a restore lost them. They now live in the `stalwart` and
  `stalwart-config` volumes; an update moves them there once, owned by the user
  the mail server runs as.
- The deployment checklist no longer asks for settings that are already the
  default (two-factor sign-in, Meet behind the sign-in, the Docker socket proxy).
- Backups (local and off-site) no longer include the off-site tool's own cache volume.
- The installer installs `python3`, which off-site backups need.

## [0.1.1] - 2026-12-10

First tagged and signed release.

### Changed

- Off-site backups end with an `INDEX` of their files and checksums. A backup whose
  upload stopped halfway never counts: `offsite.sh fetch` refuses it and checks every
  file it downloads, and old backups are removed whole, never file by file. Backups
  sent before this change have no `INDEX`, so the first new backup removes them; take
  one right after updating.
- A failed backup or off-site upload is reported to `MONITOR_URL` at once, and
  `check.sh` keeps reporting it until a backup succeeds (`backups/.status`); it also
  reports when nothing reached the off-site repository for 26 hours.
- `backups/` keeps 3 nightly backups when they also go off the server (7 otherwise;
  was 14). Short of space, a backup removes older ones first, never the newest. If your
  `.env` sets `BACKUP_KEEP=14`, empty it to use the new default.
- Backups and updates take turns (`.maktab.lock`), and `check.sh` does not report the
  apps a running backup or update has paused, unless it runs for over 4 hours.
- Drive (Nextcloud) is in maintenance mode only while its own data is copied, not for
  the whole backup.
- Health checks for Traefik, Nextcloud, Grist, Vikunja, Wiki.js, LimeSurvey, Odoo,
  Chatwoot, DocuSeal, Roundcube, Jitsi (web, video bridge), Penpot, Ollama, the portal and the socket
  proxy (Authentik, Synapse, Stalwart, Collabora, Element and others have them in
  their images), so the update health gate and automatic rollback see a broken app,
  not only a stopped one.
- Rolling back an update restores with the newest `restore.sh` (it reads every
  backup format), in the installer's automatic rollback, its printed command and the
  README.
- Chat (Matrix) no longer federates with other Matrix servers by default. To keep
  talking to them, set `MATRIX_FEDERATION=*` (or a list of servers) in `.env` and run
  `docker compose up -d`.

### Added

- `BACKUP_REPOSITORY_NO_FORGET=1` and a guide to off-site storage an intruder on the
  server cannot delete from (restic REST server in append-only mode, or S3/B2 Object
  Lock): docs/DEPLOY.md.
- CI: an off-site upload that stops halfway is refused, a failed upload is reported,
  paused apps during a backup are not, and an update whose app stays unhealthy rolls
  back by itself.
- CI: every bundle but AI installs and becomes healthy; an update from the previous
  commit followed by a rollback brings the data back; single sign-on through the
  gateway works end to end, including group-limited access.
- Monitoring: `scripts/check.sh` runs every 5 minutes (apps running and healthy, free
  disk, a trusted certificate with 14+ days left, last night's backup) and reports to
  `MONITOR_URL`, which the installer asks for. CI checks it, including a stopped app.
- Consistent backups per app: each app is paused while both its databases and its
  volumes are copied. Databases are now one file each (`db-<name>.sql.gz` plus
  `postgres-globals.sql.gz`); older backups with one `postgres.sql.gz` still restore,
  which CI checks.
- Off-site backups with restic: set `BACKUP_REPOSITORY` (S3, B2, a REST server or a
  disk) and every backup is also sent there, incremental and encrypted with the
  backup key, with daily, weekly and monthly retention. `scripts/offsite.sh` lists,
  fetches (into a folder `restore.sh` restores) and checks them. CI covers the round
  trip.
- Release channel: `MAKTAB_CHANNEL=stable` (the default) installs and updates to the
  newest release tag only if every CI check passed on it (and, once a signers list
  ships in `.github/release-signers`, only if the tag is signed by a key in it); `main` follows the branch; `hold` freezes the code (set
  automatically after a rolled-back update). Tag pushes publish a GitHub release only
  for commits that passed CI.
- `BACKUP_ALERT_URL`: ping a monitor (for example healthchecks.io) after each
  backup, and on failure. The nightly backup log keeps every run.
- CI checks that data written before a backup is back after the restore.
- Rolling back an update: each backup records the suite version and app versions
  (`MANIFEST`); `restore.sh --with-settings` restores the settings from the
  backup too; the installer prints the rollback command after an update.
- Backups keep the newest `BACKUP_KEEP` (14) and refuse to start on a nearly
  full disk (`BACKUP_MIN_FREE_GB`). The backup log is rotated.
- Container logs are rotated (20 MB x 5 per app) on new servers.

### Security

- Releases are signed. `.github/release-signers` lists the SSH key allowed to sign
  release tags; servers on the stable channel refuse a release whose tag it did not
  sign, and `release.yml` refuses to publish one. CI tests that path.
- Odoo's and Drive's password-reset pages (and Odoo's sign-up) need the suite
  sign-in too, like their sign-in pages.
- Webmail, the Wiki's API (where a password sign-in can also be sent), Sign's own
  sign-in and password reset, and the Help Desk agents' app and sign-in API now open
  only after the suite sign-in, with two-factor. Survey forms, the Help Desk widget
  and help center, and Sign's signing links stay open to outsiders by design; the
  README lists them. Chatwoot's phone app needs `MAKTAB_LOCAL_LOGIN=open`. CI checks
  every gated and open address for each bundle.
- Odoo accepts only sign-in tokens issued to Odoo: a token another suite app received
  no longer signs its holder in to Odoo.
- Traefik reads containers through a read-only Docker socket proxy instead of the
  socket itself.
- Every long-running container has a memory limit.
- Records (Grist), PDF, Diagrams and Whiteboard run on networks of their own, shared
  only with Traefik, so no other container can reach them or forge Grist's identity
  header.
- `MAKTAB_APP_ACCESS=groups` limits each app to the members of its Authentik group.
- Suite accounts can no longer take over an app's own local account: Drive does
  not adopt existing users, Code links an existing account only with its own
  password (and its admin has an address of its own), Chat no longer attaches to
  existing users, and names reserved for app administrators (`admin`, `root`,
  `forgejo-admin`, ...) are denied at the suite sign-in.
- Password-only side doors closed: Surveys administration is behind the suite
  sign-in; Odoo's XML-RPC, JSON-RPC and session login are too
  (`MAKTAB_ODOO_API=open` reopens them); Code's API and Git over HTTPS take tokens,
  not passwords; Drive's sync apps and WebDAV need app passwords.
- The apps' own admin sign-in pages (Odoo `?local=1`, Drive `?direct=1`, Code
  `?local=1`, Wiki `?all=1`) and the Office admin console now need the suite
  sign-in first (two-factor included). `MAKTAB_LOCAL_LOGIN=open` reopens them
  while single sign-on is being repaired.
- Meetings are for suite accounts by default (`MAKTAB_MEET_ACCESS=open` for
  guests).
- Backups are encrypted with `backup.key` (GnuPG, AES-256), made by the
  installer and kept out of the backups. Older, unencrypted backups still restore.
- Two-factor sign-in is required for every account by default (`MAKTAB_MFA=skip` to opt out).
- The installer refuses the example password from `deploy/cloud-init.yaml`.
- Odoo links a suite account to an existing Odoo user only on an exact e-mail
  match (the old match treated `_` and `%` as wildcards), never to an
  administrator other than the one set up by the installer, and never to a
  user already linked to another suite account. Covered by new module tests.

### Fixed

- Publishing a release waits for checks still running on the tagged commit instead
  of failing, and pushing a tag no longer starts a second CI run.
- `MAKTAB_CHANNEL=hold bash install.sh` on an installed server is honoured again;
  the update read the channel from `.env` only. CI tests it with a newer tag present.
- An update now waits until every app is healthy; if one is not, it offers to roll
  back (`MAKTAB_AUTO_ROLLBACK=1` does it unattended). A failed update always prints
  the rollback command. Images replaced by an update are removed afterwards.
- An install folder without git still takes a backup before an update.
- A failed off-server copy is reported as such (the local backup is complete), and
  old backups are cleaned up before copying.
- Container log limits are also added to an existing `/etc/docker/daemon.json`.
- README: removed claims CI could not back up ("every commit passed CI", "tested
  before each release").
- A failed backup now stops with an error and never reports success; the
  update refuses to start without a good backup. Restore stops on any database
  error and checks every database came back. It also stops apps of bundles that
  are switched off but still running, which used to keep their old databases.
- Backups work when run by a non-root user (volume copies are owned by the caller).
- Drive (Nextcloud) is in maintenance mode for the whole backup, so its
  database and files are saved at the same moment.
- An update refuses to start when the suite is not running (no backup could be
  taken); `MAKTAB_SKIP_BACKUP=1` overrides.
- Re-running the downloaded `install.sh` (outside the install folder) no longer
  fetches the new version before the pre-update backup. It used to record the
  new version as the previous one, so image versions stopped moving and the
  rollback command pointed at the wrong commit.
- After a rollback (a fixed version checked out), the update says so instead of
  blaming local changes.
- `restore.sh` asks before it changes anything, the settings file included, and
  refuses to keep this server's settings when their secrets differ from the
  backup's (use `--with-settings`).
- A backup stops if Drive cannot be put into maintenance mode.
- Odoo and LimeSurvey get same-version rebuilds (security fixes) from Renovate;
  their dated tags were treated as fixed before.
- Backups taken before updates (the newest 3 are kept) and failed backups are
  cleaned up; failed ones no longer count in the free-space estimate.
- "Automatic security updates are on" is now true: the installer switches
  `unattended-upgrades` on instead of only installing it.
- Every image, including Nextcloud, Odoo, Wiki.js, LimeSurvey, Forgejo, Penpot
  and the core services, is pinned to an exact release; Renovate also tracks the
  Jitsi and Penpot tags.
- The optional Odoo add-ons (OCA, OpenEduCat) are fetched at reviewed commits,
  not branch heads; a failed fetch is reported.

## [0.1.0] - 2026-12-09

First public version (not tagged on GitHub; `main` at that date).

### Added

- Seven bundles on one server: office, comms, productivity, business, creative,
  dev and AI (36 apps), plus the always-on core (gateway, SSO, PostgreSQL, Valkey, portal).
- One-command installer (`install.sh`) and paste-and-go `deploy/cloud-init.yaml`.
- Single sign-on with a Maktab-branded Authentik flow; one-click sign-in to
  Drive, Chat, Tasks, Wiki, Design, Code and Business (Odoo).
- The Maktab bar on every app (home, app switcher, account, sign-out; Arabic or English).
- First-run setup with no forms for Odoo, Wiki, Sign and Help Desk.
- Thawani payments module for Odoo; optional OCA and OpenEduCat add-ons.
- Nightly backups with `scripts/restore.sh`; optional automatic off-server copy.
- Bilingual portal, also published as the project website.

### Upgrading from a pre-release install

Run `sudo bash install.sh` **twice**. The first run still uses the old
installer, which fetches the new version last; the second run applies the new
version's settings (image pins and new secrets) properly.

### Security

- Each app's own admin account gets its own random password; only the SSO admin
  uses the password you choose.
- App images are pinned to release tags (core services and some apps to a major line;
  tightened to exact releases after 0.1.0).
- Updates take a backup first and keep image versions you changed yourself.

[Unreleased]: https://github.com/Tariq-AlNuaimi/maktab-suite/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/Tariq-AlNuaimi/maktab-suite/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/Tariq-AlNuaimi/maktab-suite/releases/tag/v0.1.1
[0.1.0]: https://github.com/Tariq-AlNuaimi/maktab-suite/tree/10d053c
