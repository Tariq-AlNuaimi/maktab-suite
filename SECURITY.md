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
- Enable two-factor authentication in Authentik (**Flows → default-authentication-flow**).
- Restrict Jitsi rooms (`ENABLE_AUTH`) if meetings must not be open to anyone with the link.
- Only trusted users should create Grist documents, or enable its gVisor sandbox.
- Run `./scripts/backup.sh` on a schedule and keep copies off the server.
