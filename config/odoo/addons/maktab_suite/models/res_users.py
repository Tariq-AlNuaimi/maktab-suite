import logging
import os

from odoo import api, models
from odoo.exceptions import AccessDenied

_logger = logging.getLogger(__name__)

PROVIDER_XMLID = "maktab_suite.provider_maktab"


class ResUsers(models.Model):
    _inherit = "res.users"

    @api.model
    def _auth_oauth_signin(self, provider, validation, params):
        """Suite accounts: match an existing user by e-mail, else create an employee."""
        maktab = self.env.ref(PROVIDER_XMLID, raise_if_not_found=False)
        if not maktab or provider != maktab.id:
            return super()._auth_oauth_signin(provider, validation, params)

        oauth_uid = validation["user_id"]
        user = self.sudo().search([("oauth_uid", "=", oauth_uid), ("oauth_provider_id", "=", provider)])
        email = (validation.get("email") or "").strip().lower()
        if not user and email:
            user = self.sudo().search(
                ["|", ("login", "=ilike", email), ("email", "=ilike", email)], limit=1
            )
        values = {
            "oauth_provider_id": provider,
            "oauth_uid": oauth_uid,
            "oauth_access_token": params["access_token"],
        }
        if user:
            user.write(values)
            return user.login
        if not email:
            raise AccessDenied()
        user = (
            self.sudo()
            .with_context(no_reset_password=True)
            .create(
                dict(
                    values,
                    name=validation.get("name") or email,
                    login=email,
                    email=email,
                    lang=self.env.ref("base.user_admin").lang,
                    tz="Asia/Muscat",
                )
            )
        )
        _logger.info("Maktab: created employee %s on first sign-in", email)
        return user.login

    @api.model
    def _maktab_setup(self):
        """Runs on every install and update: point the sign-in at this server's suite."""
        domain = os.environ.get("MAKTAB_DOMAIN", "").strip()
        provider = self.env.ref(PROVIDER_XMLID, raise_if_not_found=False)
        if not domain or not provider:
            return
        # The browser goes to the public sign-in page; Odoo checks tokens over the
        # private network (no round trip through the internet).
        internal = os.environ.get("MAKTAB_AUTH_INTERNAL_URL", "http://authentik-server:9000")
        provider.sudo().write(
            {
                "enabled": True,
                "client_id": "odoo",
                "auth_endpoint": f"https://auth.{domain}/application/o/authorize/",
                "validation_endpoint": f"{internal.rstrip('/')}/application/o/userinfo/",
                "scope": "openid profile email",
            }
        )
        params = self.env["ir.config_parameter"].sudo()
        params.set_param("web.base.url", f"https://erp.{domain}")
        params.set_param("web.base.url.freeze", "True")
        # Other sign-in buttons Odoo ships with (Google, Facebook, odoo.com) stay off.
        others = self.env["auth.oauth.provider"].sudo().search([("id", "!=", provider.id)])
        others.write({"enabled": False})
