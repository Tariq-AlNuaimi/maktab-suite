# Notes for AI coding assistants

This file orients AI assistants (and new human contributors) working on this
repository. Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) first.

## What this repository is

An integration layer: Docker Compose files, configuration, setup scripts and a
static portal that turn ~36 open-source apps into one suite. There is almost no
application code. Most changes are YAML, shell, or a small Python/Ruby/Node
setup script that runs once inside an app's own image.

## Rules

- **Never commit secrets.** `.env`, `credentials.txt` and `backups/` are
  git-ignored. New secrets are `__GENERATE__` placeholders in `.env.example`;
  `scripts/init-env.sh` fills them.
- **Pin every image** to an exact version in `.env.example` (`<APP>_IMAGE`).
  Never use `:latest` without a digest.
- **Route through Traefik only.** Do not publish a port unless the protocol
  cannot go through HTTP (mail, WebRTC media, Git over SSH).
- **Keep it idempotent.** `install.sh`, `config/postgres/init-dbs.sh` and every
  setup sidecar must be safe to run again on an existing install.
- **Headers to apps must be ASCII.** Some Java apps reject non-ASCII header
  values with HTTP 400 (see `stacks/core.yaml`, forward-auth).
- **The bar is generated.** Edit `portal/apps.js`, then run
  `python3 config/traefik/make-bar.py`; never edit `config/traefik/bar.html` by hand.
- **Arabic first.** User-facing text ships in Arabic and English; Arabic is the default.

## Checks (CI runs all of them)

```sh
./scripts/init-env.sh                                  # if there is no .env
for p in "" office comms productivity business creative ai dev all; do
  COMPOSE_PROFILES="$p" docker compose config -q
done
shellcheck install.sh scripts/*.sh config/**/*.sh
python3 config/traefik/make-bar.py && git diff --exit-code config/traefik/bar.html
(cd config/traefik/plugins-local/src/github.com/maktab-suite/maktabbar && go test ./...)
```

CI also installs the Odoo modules and runs their tests, and runs the real
installer in laptop mode followed by a backup and a restore.

## Where things live

| Task                       | Files                                                                                                   |
| -------------------------- | ------------------------------------------------------------------------------------------------------- |
| Add an app                 | `stacks/<bundle>.yaml`, `.env.example`, `portal/apps.js`, `docs/APPS.md`, `config/postgres/init-dbs.sh` |
| Single sign-on for an app  | `config/authentik/blueprints/maktab.yaml` + the app's setup in `config/<app>/`                          |
| Installer / updates        | `install.sh`                                                                                            |
| Backups                    | `scripts/backup.sh`, `scripts/restore.sh`                                                               |
| Portal and project website | `portal/` (`brand.js` holds the website hosts)                                                          |
