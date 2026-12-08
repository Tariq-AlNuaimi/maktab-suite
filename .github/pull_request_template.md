## What changed

## How I tested it

<!-- e.g. COMPOSE_PROFILES=office, DOMAIN=maktab.localhost, opened cloud.maktab.localhost -->

## Checklist

- [ ] `COMPOSE_PROFILES=all docker compose config -q` passes
- [ ] New secrets are `__GENERATE__` placeholders in `.env.example`
- [ ] New apps: OSI licence recorded in `docs/APPS.md`, image pinned in `.env.example`
