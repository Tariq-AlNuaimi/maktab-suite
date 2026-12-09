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
- Keep `MAKTAB_LOCAL_LOGIN=sso` (the default) so the apps' own admin sign-in pages stay
  behind the suite sign-in; use `open` only while repairing single sign-on.
- Keep `MAKTAB_MEET_ACCESS=sso` unless guests without an account must join meetings.
- Keep a copy of `backup.key` off the server, and never next to the backups you copy
  off it (the copy on the server is needed for the nightly backups).
- Deactivate departing users instead of deleting them, and never reuse a username:
  apps link accounts by username.
- Only trusted users should create Grist documents, or enable its gVisor sandbox.
- Backups run nightly, encrypted. Set `BACKUP_REPOSITORY` to send them off the server and
  `MONITOR_URL` to be told when one fails, or when an app or the disk has a problem. Test `./scripts/restore.sh` on a spare server.
