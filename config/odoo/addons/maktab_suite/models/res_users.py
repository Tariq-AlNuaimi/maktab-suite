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
            user = self._maktab_match_by_email(email)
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
    def _maktab_match_by_email(self, email):
        """An existing user whose login or e-mail is exactly this address (any case).

        `=ilike` alone would treat `_` and `%` as wildcards, so candidates are checked
        again in Python. Administrators are never linked automatically: a suite account
        that happens to carry an admin's address must not inherit their rights. The one
        exception is the first administrator, whose address the installer set
        (ADMIN_EMAIL) on purpose.
        """
        candidates = self.sudo().with_context(active_test=False).search(
            ["|", ("login", "=ilike", email), ("email", "=ilike", email)]
        )
        exact = candidates.filtered(
            lambda u: (u.login or "").strip().lower() == email
            or (u.email or "").strip().lower() == email
        )
        if not exact:
            return exact
        # Two users with the same address, an archived user, or one already tied to a
        # different suite account: refuse rather than guess.
        if len(exact) > 1 or not exact.active or exact.oauth_uid:
            _logger.warning("Maktab: refused an ambiguous or archived match for %s", email)
            raise AccessDenied()
        admin = self.env.ref("base.user_admin", raise_if_not_found=False)
        configured = os.environ.get("ADMIN_EMAIL", "").strip().lower()
        if exact.has_group("base.group_system") or exact._is_superuser():
            if not (admin and exact == admin and configured and configured == email):
                _logger.warning("Maktab: refused to link a suite account to administrator %s", exact.login)
                raise AccessDenied()
        return exact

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
