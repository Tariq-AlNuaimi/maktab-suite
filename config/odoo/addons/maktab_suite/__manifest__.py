{
    "name": "Maktab Suite",
    "summary": "Sign in to Odoo with the suite's single account, and Maktab defaults",
    "description": """
Connects Odoo to the Maktab Suite single sign-on (Authentik):

* the sign-in page goes straight to the suite's sign-in (local form: /web/login?local=1);
* suite accounts are matched to existing Odoo users by e-mail, and new ones become
  employees (internal users) on first sign-in;
* Maktab green instead of Odoo purple;
* Arabic and the Asia/Muscat time zone for the first administrator.

Settings come from the container environment: MAKTAB_DOMAIN, ADMIN_EMAIL and
ODOO_ADMIN_PASSWORD.
""",
    "version": "19.0.1.0.0",
    "category": "Hidden/Tools",
    "author": "Maktab Suite contributors",
    "website": "https://github.com/Tariq-AlNuaimi/maktab-suite",
    "license": "LGPL-3",
    "depends": ["auth_oauth", "web"],
    "data": ["data/maktab_setup.xml"],
    "assets": {
        "web._assets_primary_variables": [
            ("prepend", "maktab_suite/static/src/scss/primary_variables.scss"),
        ],
    },
    "post_init_hook": "post_init_hook",
    "installable": True,
    "auto_install": False,
}
