# App map

Every app in Maktab Suite is an existing, mature open-source project. Maktab adds
the glue: one gateway, one login, one database server, one portal, and Arabic/RTL
defaults.

| Area          | App                                                                                                                      | Open-source project                                                                                                                         | Licence               | Sub-domain                          | Bundle       | Sign-in                                   |
| ------------- | ------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------- | --------------------- | ----------------------------------- | ------------ | ----------------------------------------- |
| Office        | Drive, Calendar, Contacts, Notes, Boards, Tasks                                                                          | [Nextcloud](https://github.com/nextcloud/server)                                                                                            | AGPL-3.0              | `cloud.`                            | office       | SSO (OIDC, auto-configured) + local admin |
| Office        | Docs, Sheets, Slides (Word/Excel/PowerPoint)                                                                             | [Collabora Online (CODE)](https://github.com/CollaboraOnline/online)                                                                        | MPL-2.0               | `office.` (used from Drive)         | office       | via Drive                                 |
| Office        | PDF tools, OCR                                                                                                           | [Stirling-PDF](https://github.com/Stirling-Tools/Stirling-PDF)                                                                              | MIT (open-core)       | `pdf.`                              | office       | SSO gateway                               |
| Office        | Records (spreadsheet-database)                                                                                           | [Grist](https://github.com/gristlabs/grist-core) (`grist-oss` image)                                                                        | Apache-2.0            | `records.`                          | office       | SSO (trusted header)                      |
| Office        | Diagrams                                                                                                                 | [draw.io](https://github.com/jgraph/drawio)                                                                                                 | Apache-2.0            | `diagrams.`                         | office       | SSO gateway                               |
| Office        | Whiteboard                                                                                                               | [Excalidraw](https://github.com/excalidraw/excalidraw)                                                                                      | MIT                   | `whiteboard.`                       | office       | SSO gateway                               |
| Communication | Mail server (SMTP/IMAP/JMAP, spam filter)                                                                                | [Stalwart](https://github.com/stalwartlabs/stalwart)                                                                                        | AGPL-3.0 (open-core)  | `mailadmin.` + ports 25/465/587/993 | comms        | SSO gateway + Stalwart admin              |
| Communication | Webmail                                                                                                                  | [Roundcube](https://github.com/roundcube/roundcubemail)                                                                                     | GPL-3.0               | `mail.`                             | comms        | mailbox password                          |
| Communication | Meet (video)                                                                                                             | [Jitsi Meet](https://github.com/jitsi/docker-jitsi-meet)                                                                                    | Apache-2.0            | `meet.` + UDP 10000                 | comms        | open rooms (see SECURITY)                 |
| Communication | Chat (rooms, direct messages, calls, end-to-end encryption)                                                              | [Element](https://github.com/element-hq/element-web) + [Synapse](https://github.com/element-hq/synapse) (Matrix)                            | AGPL-3.0 / Apache-2.0 | `chat.` + `matrix.`                 | comms        | SSO (OIDC, auto-configured)               |
| Communication | E-signature                                                                                                              | [DocuSeal](https://github.com/docusealco/docuseal)                                                                                          | AGPL-3.0              | `sign.`                             | comms        | own accounts                              |
| Productivity  | Tasks & Projects (list, Kanban, Gantt)                                                                                   | [Vikunja](https://github.com/go-vikunja/vikunja)                                                                                            | AGPL-3.0              | `tasks.`                            | productivity | SSO (OIDC, auto-configured)               |
| Productivity  | Wiki                                                                                                                     | [Wiki.js](https://github.com/requarks/wiki)                                                                                                 | AGPL-3.0              | `wiki.`                             | productivity | own accounts (OIDC possible)              |
| Productivity  | Surveys                                                                                                                  | [LimeSurvey](https://github.com/LimeSurvey/LimeSurvey)                                                                                      | GPL-2.0               | `survey.`                           | productivity | own accounts                              |
| Business      | Accounting, Invoicing, Expenses, CRM, Sales, Purchase, Inventory, POS, HR, Recruitment, Time Off, Fleet, Website builder | [Odoo Community](https://github.com/odoo/odoo)                                                                                              | LGPL-3.0              | `erp.`                              | business     | own accounts                              |
| Business      | Help desk / customer inbox                                                                                               | [Chatwoot](https://github.com/chatwoot/chatwoot) (`-ce` image)                                                                              | MIT                   | `helpdesk.`                         | business     | own accounts                              |
| Creative      | UI design, prototyping, vector                                                                                           | [Penpot](https://github.com/penpot/penpot)                                                                                                  | MPL-2.0               | `design.`                           | creative     | SSO (OIDC, auto-configured)               |
| AI            | Private assistant + document Q&A                                                                                         | [AnythingLLM](https://github.com/Mintplex-Labs/anything-llm) + [Ollama](https://github.com/ollama/ollama)                                   | MIT                   | `ai.`                               | ai           | SSO gateway + own accounts                |
| Business      | Contracts & subscriptions (recurring invoices, renewals)                                                                 | [OCA Contract](https://github.com/OCA/contract) for Odoo (optional add-on)                                                                  | AGPL-3.0              | `erp.`                              | business     | same as Odoo                              |
| Business      | Field service (work orders, routes, equipment, vehicles)                                                                 | [OCA Field Service](https://github.com/OCA/field-service) for Odoo (optional add-on)                                                        | AGPL-3.0              | `erp.`                              | business     | same as Odoo                              |
| Business      | Payroll (salary rules, payslips, batches, accounting entries)                                                            | [OCA Payroll](https://github.com/OCA/payroll) for Odoo (optional add-on)                                                                    | LGPL-3.0              | `erp.`                              | business     | same as Odoo                              |
| Business      | School & nursery (students, parents, admissions, fees, timetable, attendance, exams, library)                            | [OpenEduCat Community](https://github.com/openeducat/openeducat_erp) for Odoo (optional add-on)                                             | LGPL-3.0              | `erp.`                              | business     | same as Odoo                              |
| Business      | Online payments in Oman (Thawani: cards and OmanNet) for invoices, quotes and the shop                                   | `payment_thawani`, Maktab's own Odoo module ([config/odoo/addons/payment_thawani](../config/odoo/addons/payment_thawani))                   | LGPL-3.0              | `erp.`                              | business     | same as Odoo                              |
| Developers    | Git hosting, code review, issues, packages, CI                                                                           | [Forgejo](https://codeberg.org/forgejo/forgejo)                                                                                             | GPL-3.0               | `git.` + SSH port 2222              | dev          | SSO (OIDC, auto-configured)               |
| Platform      | Reverse proxy + automatic HTTPS                                                                                          | [Traefik](https://github.com/traefik/traefik)                                                                                               | MIT                   | —                                   | core         | —                                         |
| Platform      | Single sign-on, user directory, app launcher                                                                             | [Authentik](https://github.com/goauthentik/authentik)                                                                                       | MIT (open-core)       | `auth.`                             | core         | —                                         |
| Platform      | Database / cache                                                                                                         | [PostgreSQL](https://www.postgresql.org/) + [pgvector](https://github.com/pgvector/pgvector), [Valkey](https://github.com/valkey-io/valkey) | PostgreSQL / BSD-3    | —                                   | core         | —                                         |

**Open-core note:** Authentik, Stalwart and Stirling-PDF ship optional paid
features in the same image. They are off unless you buy a licence. Everything this
suite configures uses only the open-source features.

**Deliberately not used:** Mattermost (Team Edition 11 has no single sign-on and
no ARM build; Matrix replaces it), NocoDB (licence changed to a source-available
"Sustainable Use License" in January 2026) and Open WebUI (BSD-3 plus a
branding clause; its maintainers say it is not OSI-compliant). Grist and AnythingLLM
replace them.

## Desktop companions (no server needed)

Photo, video, audio, 3D and CAD work is far better served by desktop software than
by browser clones. The portal links to these under **Desktop apps**:

| Need                                     | App         | Licence  |
| ---------------------------------------- | ----------- | -------- |
| Offline office suite                     | LibreOffice | MPL-2.0  |
| Desktop mail and calendar                | Thunderbird | MPL-2.0  |
| Photo editing                            | GIMP        | GPL-3.0  |
| Vector graphics                          | Inkscape    | GPL-2.0  |
| Video editing                            | Kdenlive    | GPL-3.0  |
| Audio                                    | Audacity    | GPL-3.0  |
| 3D                                       | Blender     | GPL-3.0  |
| CAD / parametric / building design (BIM) | FreeCAD     | LGPL-2.0 |
| Circuits / PCB                           | KiCad       | GPL-3.0  |
| API testing                              | Bruno       | MIT      |

Nextcloud's desktop and mobile apps (Windows, macOS, Linux, Android, iOS) give
offline file sync. Element (Matrix), Jitsi and Thunderbird also have desktop and mobile
apps.

## Not included yet (roadmap)

| Capability                                  | Candidate open-source project                                                 | Status                                                                                                                                              |
| ------------------------------------------- | ----------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| Shift planning                              | [OCA shift-planning](https://github.com/OCA/shift-planning) (`hr_shift`)      | Works on Odoo 18; the Odoo 19 port is an open pull request. Add it to `scripts/odoo-addons.sh` once it is merged.                                   |
| Property management                         | [HaVeWa](https://github.com/fgilde/hausverwaltung) (AGPL-3.0, Postgres, OIDC) | Promising but three months old, one main developer and built around German law. Watching it.                                                        |
| Legal practice                              | —                                                                             | No mature open-source option. Odoo Project + Timesheets cover matters and billable hours meanwhile.                                                 |
| Cap table                                   | —                                                                             | The main project (Captable Inc.) was archived in December 2026.                                                                                     |
| Usage-based billing for SaaS                | [Lago](https://github.com/getlago/lago) (AGPL-3.0)                            | Contracts & subscriptions already cover recurring billing. Lago needs its own Postgres with pg_partman and has no free single sign-on.              |
| App hosting platform (deploy your own apps) | [Coolify](https://github.com/coollabsio/coolify) (Apache-2.0)                 | Takes over ports 80/443 and the host's Docker; run it on a separate server (see [DEPLOY.md](DEPLOY.md#11-optional-app-hosting-on-a-second-server)). |

Games: the portal links to Lichess (chess) and Lidraughts (checkers) on the web,
and to open-source desktop games for backgammon, solitaire and sudoku.
