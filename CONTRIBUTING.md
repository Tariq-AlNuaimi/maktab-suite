# Contributing · المساهمة

Thank you for helping. Maktab Suite is **glue**: compose files, configuration, a few
scripts and a static portal. It wires mature open-source apps together. Most
contributions are one of these:

| You want to…                                            | Where                                                                                                                                                             |
| ------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Fix a bug in how an app is wired (ports, env vars, SSO) | `stacks/<bundle>.yaml`, `config/`                                                                                                                                 |
| Add an app                                              | a service in the right `stacks/<bundle>.yaml`, a tile in `portal/apps.js`, a launcher entry in `config/authentik/blueprints/maktab.yaml`, a row in `docs/APPS.md` |
| Improve Arabic or English text                          | `portal/main.js` (UI strings), `portal/apps.js` (app names)                                                                                                       |
| Fix a bug _inside_ an app (Nextcloud, Odoo, …)          | that app's own project, not here                                                                                                                                  |

## Rules for adding an app

1. **OSI-approved licence only.** Source-available licences (BUSL, SSPL,
   "Sustainable Use", branding-restricted BSD) are not accepted. Open-core projects are
   fine when the suite uses only their open-source features. Record the licence in
   `docs/APPS.md`.
2. **Use the shared services.** Use the shared PostgreSQL (add a role to
   `config/postgres/init-dbs.sh` and a `DB_PASS_<APP>` to `.env.example`) and Valkey
   where the app supports them. Don't add a private database without a reason.
3. **No secrets in files.** Every secret is a `__GENERATE__` placeholder in
   `.env.example`.
4. **Route through Traefik only.** Use `websecure` and a sub-domain. Use the `sso@docker`
   middleware when the app has no login of its own or trusts identity headers. Never
   publish a port unless the protocol cannot go through HTTP (mail, WebRTC media).
5. **Pin a version.** Add an `<APP>_IMAGE` variable to `.env.example`.
6. **Prefer Arabic defaults** (language, locale, `TZ`) where the app supports them.

## Before you open a pull request

```sh
./scripts/init-env.sh                         # if you have no .env yet
COMPOSE_PROFILES=all docker compose config -q # every bundle must still parse
```

Then boot at least the bundle you touched with `DOMAIN=maktab.localhost` and check
that its sub-domain loads. Describe what you tested in the pull request. CI runs the
`compose config` check for every bundle, shellcheck, the gateway plugin tests and the
Odoo module tests, then installs the `productivity` bundle on a fresh machine and
backs it up and restores it. It does not boot every bundle: say which ones you booted.

Keep pull requests small: one app or one fix each.
