# Security policy

## Reporting a vulnerability

Please **do not open a public issue** for a security problem. Use GitHub's private
vulnerability reporting instead: **Security → Report a vulnerability** on this
repository. We aim to acknowledge within 7 days.

In scope: anything in this repository. That includes compose wiring, Traefik and SSO
configuration, scripts, the portal, and defaults that expose data or weaken
authentication.

Out of scope: vulnerabilities inside a bundled application (Nextcloud, Odoo,
Authentik, …). Report those to the upstream project. If our configuration makes an
upstream issue exploitable, that part is in scope.

## Hardening checklist for operators

- Keep `.env` private (`chmod 600 .env`). It holds every secret.
- Upgrade images regularly. Versions are pinned in `.env`, so read release notes first.
- Keep two-factor sign-in required (the default; the `maktab-mfa` stage of the
  `maktab-sign-in` flow). Do not set `MAKTAB_MFA=skip` on a server reachable from the internet.
- Restrict Jitsi rooms (`ENABLE_AUTH`) if meetings must not be open to anyone with the link.
- Only trusted users should create Grist documents, or enable its gVisor sandbox.
- Backups run nightly. Set `BACKUP_COPY_CMD` to copy them off the server and
  `BACKUP_ALERT_URL` to be told when one fails. Test `./scripts/restore.sh` on a spare server.
