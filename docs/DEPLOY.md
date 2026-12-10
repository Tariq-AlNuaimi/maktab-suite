# Deploying Maktab Suite on a server

This guide takes you from an empty Linux server to a running suite on your own
domain, with HTTPS, single sign-on and backups. Allow about an hour, most of it
waiting for DNS and downloads.

**Fastest way:** the installer does steps 3 to 6 and 8 for you. Choose a
server (step 1), then either paste [`deploy/cloud-init.yaml`](../deploy/cloud-init.yaml)
into the provider's **Cloud config / User data** box when you create it, or log
in and run:

```sh
curl -fsSL https://raw.githubusercontent.com/Tariq-AlNuaimi/maktab-suite/main/install.sh -o install.sh
sudo bash install.sh
```

The installer shows the DNS records from step 2 and waits for them. The rest of
this guide is the manual route, and explains what the installer does.

## 1. Choose a server

| Bundles you want                         | RAM   | vCPU | Disk           |
| ---------------------------------------- | ----- | ---- | -------------- |
| `office` only                            | 6 GB  | 2    | 40 GB + files  |
| `office,comms`                           | 10 GB | 4    | 60 GB + files  |
| `office,comms,productivity,business,dev` | 16 GB | 6    | 100 GB + files |
| `all` (includes the local AI)            | 32 GB | 8    | 150 GB + files |

Any provider works (a VPS, a dedicated server or a machine in your office).
Use **Ubuntu 24.04 LTS** or **Debian 12**. If your data must stay in Oman, pick a
data centre in Oman.

**Mail:** to send email directly, the server needs outbound port 25 open and a
**reverse DNS (PTR) record** for its IP set to `mail.your-domain`. Many cloud
providers block port 25 by default; ask them to open it. Without it, use an
SMTP relay (Stalwart supports one).

## 2. Point your domain at the server

At your DNS provider, create these records (replace `203.0.113.10` with the
server's public IP, and `example.om` with your domain):

| Type | Name           | Value                                               |
| ---- | -------------- | --------------------------------------------------- |
| A    | `example.om`   | `203.0.113.10`                                      |
| A    | `*.example.om` | `203.0.113.10`                                      |
| MX   | `example.om`   | `10 mail.example.om` (only with the `comms` bundle) |
| TXT  | `example.om`   | `v=spf1 mx -all` (only with the `comms` bundle)     |

DKIM and DMARC records come later from Stalwart's admin panel (step 7).
Check with `dig +short cloud.example.om` that the wildcard resolves before you
start; Let's Encrypt needs it.

## 3. Prepare the server

```sh
# as root, or with sudo
apt update && apt upgrade -y
curl -fsSL https://get.docker.com | sh          # Docker Engine + Compose plugin
adduser maktab && usermod -aG docker maktab     # a separate user for the suite
# (members of the docker group can control Docker, which is root-equivalent:
#  give this account only to people who already have root)

# firewall: SSH, web, mail, video calls, Git over SSH
apt install -y ufw
ufw allow OpenSSH
ufw allow 80,443/tcp
ufw allow 25,465,587,993,4190/tcp     # mail (comms bundle)
ufw allow 10000/udp                   # Jitsi video (comms bundle)
ufw allow 2222/tcp                    # Git over SSH (dev bundle)
ufw enable
```

Docker publishes ports itself, so also make sure your provider's firewall (if it
has one) allows the same ports.

## 4. Install the suite

```sh
su - maktab
git clone https://github.com/Tariq-AlNuaimi/maktab-suite.git
cd maktab-suite
./scripts/init-env.sh      # creates .env with fresh random secrets
nano .env
```

In `.env`, set at least:

| Variable           | Example                                  |
| ------------------ | ---------------------------------------- |
| `DOMAIN`           | `example.om`                             |
| `PUBLIC_IP`        | `203.0.113.10`                           |
| `ACME_EMAIL`       | your email, for certificate notices      |
| `ADMIN_EMAIL`      | the first administrator's email          |
| `COMPOSE_PROFILES` | `office,comms` (or `all`)                |
| `AI_MODEL`         | `qwen3:4b`, or a bigger model with a GPU |

Then start everything:

```sh
docker compose pull        # first download takes 5 to 20 minutes
docker compose up -d
docker compose ps          # wait until services show "running" / "healthy"
```

Optional Odoo add-ons (contracts and subscriptions, field service):

```sh
./scripts/odoo-addons.sh && docker compose restart odoo
```

## 5. First sign-in

1. Open `https://example.om`. The portal should load with a valid certificate.
2. Click **Sign in** and log in as `akadmin` with `AUTHENTIK_BOOTSTRAP_PASSWORD`
   from `.env`. Change this password straight away (**Settings → Password**).
3. In Authentik, open **Admin → Directory → Users** and create your users.
   Everyone is asked to set up two-factor sign-in (an authenticator app or a
   security key) the first time they sign in (`MAKTAB_MFA` in `.env`).
4. Finish the one setup the suite cannot do for you: Stalwart's mail setup
   wizard at `https://mailadmin.example.om` (see the README's **First sign-in**
   table). Odoo's database, Wiki, Sign and Help Desk are created on the first
   start. In Odoo, set your company and country **Oman** in Settings.

## 6. Check that it works

| Check                            | How                                                           |
| -------------------------------- | ------------------------------------------------------------- |
| HTTPS on every app               | open `https://cloud.example.om`, `https://erp.example.om`, …  |
| Single sign-on                   | sign in once, then open PDF Tools: no second login            |
| Drive, Chat, Tasks, Design, Code | each shows a button named after the suite: click it           |
| Video calls                      | start a meeting at `https://meet.example.om` with two devices |
| Mail                             | send to and from an outside address; test at mail-tester.com  |

## 7. Mail records (comms bundle)

Sign in at `https://mailadmin.example.om` as `admin` with
`STALWART_ADMIN_PASSWORD`, finish the setup wizard, add your domain, and copy
the **DKIM** and **DMARC** records it shows into your DNS. Mail clients
(Thunderbird, phones) connect to `mail.example.om` on IMAP 993 and SMTP 465/587.

**Certificate for IMAP and SMTP.** Traefik already gets a trusted certificate for
`mail.example.om` (the webmail site). Every 5 minutes `scripts/check.sh` copies it
to the mail server (`scripts/mail-cert.sh`), renewals included. Tell Stalwart to
use it once: in the mail admin, **Settings → TLS → Certificates**, add a
certificate whose certificate file is `/etc/stalwart/tls/fullchain.pem` and whose
private key file is `/etc/stalwart/tls/privkey.pem`. Until then mail apps warn
about the certificate. Check with
`openssl s_client -connect mail.example.om:993 -servername mail.example.om`.
(This step is not covered by the automated tests; Stalwart's own ACME support is
an alternative.)

**E-mail from the apps.** Set the `SMTP_*` settings in `.env` (host, port, user,
password, sender address) and re-run `sudo bash install.sh`. The apps then send
their e-mail through that server: the sign-in page offers **Forgot password?**
(a reset link by e-mail; two-factor sign-in still applies after it), and Drive,
Sign and Help Desk send notifications. Use your Stalwart server (create a mailbox
such as `no-reply@example.om`, host `mail.example.om`, port 587) or any SMTP
provider. With no `SMTP_HOST` the apps send no e-mail and the sign-in page has no
reset link; an admin resets passwords in Authentik. Test with
`docker compose exec authentik-worker ak test_email you@example.om`.

Chat user IDs look like `@name:example.om`. Element's desktop and phone apps
sign in with just `example.om` as the server; the portal publishes the
discovery files that point them to `matrix.example.om`.

## 8. Backups

```sh
./scripts/backup.sh                       # writes ./backups/<date-time>/ (root-only)
./scripts/restore.sh backups/<date-time>  # replaces ALL data with that backup
```

A backup holds every database, every data volume, `.env` and
`credentials.txt` (restored apps need the same secrets to read their own data),
plus checksums and a `MANIFEST` of the versions it was taken with. The installer
schedules it every night at 02:30. Each run keeps the newest `BACKUP_KEEP` on the
server (3 when backups also go off the server, which keeps the history; 7
otherwise). When the disk is short of space it removes older backups first,
always keeping the newest, and refuses to start if that is not enough
(`BACKUP_MIN_FREE_GB`). A backup and an update never run at the same time
(`.maktab.lock`). On a manual install, schedule it yourself:

```sh
crontab -e
# 02:30 every night
30 2 * * * cd ~/maktab-suite && ./scripts/backup.sh >> ~/maktab-backup.log 2>&1
```

**Send backups off the server**: set `BACKUP_REPOSITORY` in `.env` to a restic
repository (for example `s3:https://s3.eu-central-1.amazonaws.com/my-bucket/maktab`
with `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`) and each backup is sent there,
incremental and encrypted with `backup.key`. Keep a copy of `backup.key` off the
server. Test a restore on a spare server once: copy the repository settings and the
key there, then `./scripts/offsite.sh fetch latest backups/offsite` and
`sudo ./scripts/restore.sh --with-settings backups/offsite`.

Every off-site backup ends with an `INDEX` of its files and their SHA-256 checksums.
A backup without one (an upload that stopped halfway) never counts: `fetch` refuses
it, checks every file it downloads against the `INDEX`, and old backups are removed
whole, never file by file. When an upload fails, `scripts/check.sh` reports it to
`MONITOR_URL` until a later one succeeds, and also when no backup has reached the
repository for 26 hours.

### Off-site backups an intruder cannot delete

The repository credentials in `.env` can delete backups, so someone with root on the
server (ransomware, for example) could erase the off-site copies too. To rule that
out, give this server storage it can only add to:

- **restic REST server in append-only mode** (simplest): run
  [rest-server](https://github.com/restic/rest-server) with `--append-only
  --private-repos` on another machine, set `BACKUP_REPOSITORY=rest:https://maktab:<password>@backup.example.com/maktab/`
  and `BACKUP_REPOSITORY_NO_FORGET=1`. The server can add backups but not remove
  any. Remove old ones from the backup machine itself, now and then:
  `restic -r /srv/restic/maktab forget --keep-daily 14 --keep-weekly 8 --keep-monthly 12 --prune`.
- **S3 or Backblaze B2 with Object Lock**: create the bucket with versioning and
  Object Lock on, with a default retention of, say, 30 days (governance or compliance
  mode). Deletions by this server then only hide files: every version stays
  recoverable for 30 days. Keep the retention longer than you would take to notice an
  intrusion.

Either way, keep `backup.key` and the storage's admin credentials off this server.

## 9. Updates

- **Security updates of the server:** the installer installs `unattended-upgrades`
  and switches it on (`/etc/apt/apt.conf.d/20auto-upgrades`). On a manual install:
  `apt install unattended-upgrades && dpkg-reconfigure -plow unattended-upgrades`.
- **Container logs:** the installer limits them to 20 MB x 5 per app in
  `/etc/docker/daemon.json` (only if that file did not exist). On a manual install,
  add `"log-opts": {"max-size": "20m", "max-file": "5"}` there.
- **The suite:** run `sudo bash install.sh` again in the install folder. It
  backs up first (and refuses if it cannot), fetches the next release, adds any new settings and secrets,
  moves image versions you left at the default, keeps the ones you changed, and
  restarts the apps. It then carries on with the release after that, one at a time,
  until it reaches the newest. If an app is unhealthy afterwards it rolls back (by
  itself when nobody is at the terminal) and stops on `MAKTAB_CHANNEL=hold`.
- **One app by hand:** change its `*_IMAGE` line in `.env`, read that project's
  release notes, run `./scripts/backup.sh`, then
  `docker compose pull <service> && docker compose up -d <service>`.
- **Version changes an app cannot make by itself.** The installer refuses these
  before changing anything, and you do them by hand, after `./scripts/backup.sh`:
  - *Nextcloud* moves one major version at a time: set `NEXTCLOUD_IMAGE` to the
    newest release of the next major, run `docker compose up -d nextcloud`, wait
    until it is healthy, and repeat.
  - *PostgreSQL* major versions (`POSTGRES_IMAGE`, `-pgNN`): every database is in
    the backup's dumps. Check the backup first, then stop the suite
    (`docker compose down`), remove the old database files
    (`docker volume rm maktab_postgres`), set the new image and run
    `./scripts/restore.sh` with that backup: it starts the new PostgreSQL and loads them.
  - *Odoo* major versions need the database migrated with
    [OpenUpgrade](https://github.com/OCA/OpenUpgrade) on a copy first; until then
    keep `ODOO_IMAGE` on the current major (an update leaves a version you set alone).
- **Rolling back:** `git checkout <commit>` (from the backup's `MANIFEST`), then
  `./scripts/restore.sh --with-settings backups/before-update-<date>`; see the
  README, "Rolling back an update".

## 10. Hardening checklist

- [ ] `akadmin` password changed, and two-factor sign-in set up for it.
- [ ] SSH: key login only (`PasswordAuthentication no`), root login off.
- [ ] Only the ports in step 3 are open.
- [ ] Off-site backups run nightly (`BACKUP_REPOSITORY`), and one restore has
      been tested on another machine.
- [ ] `MONITOR_URL` is set, so someone is told when an app, the disk, the
      certificate or a backup fails.
- [ ] Meet stays behind the suite sign-in unless you chose otherwise
      (`MAKTAB_MEET_ACCESS`).
- [ ] Grist: only trusted users create documents, or enable gVisor.

## 11. Optional: app hosting on a second server

To deploy your own apps with one click (from Git, with automatic HTTPS), add
[Coolify](https://github.com/coollabsio/coolify) (Apache-2.0) on a **separate**
small server (2 vCPU / 2 GB is enough to start). Don't install it on the Maktab
server: it takes over ports 80/443 and manages the host's Docker.

1. Create the second server (Ubuntu LTS) and add DNS records `apps.example.om`
   and `*.apps.example.om` pointing to its IP.
2. On it, download Coolify's installer, read it, then run it:

   ```sh
   curl -fsSL https://cdn.coollabs.io/coolify/install.sh -o coolify-install.sh
   less coolify-install.sh
   sudo bash coolify-install.sh
   ```

3. Open `http://<second-server-ip>:8000`, create the admin account, then set the
   instance domain to `https://apps.example.om` and the wildcard domain to
   `https://*.apps.example.om`.

Your Forgejo repositories (`git.example.om`) can be added as Git sources, so
pushes deploy automatically.

## Troubleshooting

| Symptom                               | Likely cause and fix                                                                                                         |
| ------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| Browser warns about the certificate   | DNS not pointing at the server yet, or port 80/443 blocked. Fix, then `docker compose restart traefik`.                      |
| "Log in with …" button gives an error | The app cannot reach `https://auth.DOMAIN` from inside Docker. Check DNS from the server: `curl -I https://auth.example.om`. |
| Code (Forgejo) has no SSO button      | `docker compose logs forgejo-setup`; re-run it with `docker compose up forgejo-setup` once Authentik is up.                  |
| A service keeps restarting            | `docker compose logs --tail 50 <service>`. Most often: not enough RAM.                                                       |
| Mail is rejected by Gmail or Outlook  | Missing PTR, SPF, DKIM or DMARC record (steps 1, 2 and 7).                                                                   |
