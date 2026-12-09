import os
import secrets

from . import controllers, models


def post_init_hook(env):
    """First install only: make the built-in administrator the suite's administrator."""
    admin = env.ref("base.user_admin")
    values = {"lang": "ar_001" if env["res.lang"]._lang_get("ar_001") else admin.lang, "tz": "Asia/Muscat"}
    email = os.environ.get("ADMIN_EMAIL", "").strip()
    if email:
        values.update(login=email, email=email)
    admin.write(values)
    # Never keep Odoo's default "admin" password. Without a configured one, use a random
    # one: the administrator signs in with their suite account anyway.
    password = os.environ.get("ODOO_ADMIN_PASSWORD", "") or secrets.token_urlsafe(24)
    admin.write({"password": password})
