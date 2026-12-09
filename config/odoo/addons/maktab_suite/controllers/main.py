import secrets
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

from odoo import http
from odoo.http import request

from odoo.addons.auth_oauth.controllers.main import OAuthLogin

from ..models.res_users import PROVIDER_XMLID


class MaktabLogin(OAuthLogin):
    def list_providers(self):
        """Odoo asks for response_type=token, which the suite's sign-in (OpenID Connect)
        does not offer. Ask for "id_token token" instead: the access token Odoo needs still
        comes back, and Odoo checks it against the suite's user-info address as usual."""
        providers = super().list_providers()
        maktab = request.env.ref(PROVIDER_XMLID, raise_if_not_found=False)
        for provider in providers:
            if maktab and provider["id"] == maktab.id and provider.get("auth_link"):
                parts = urlsplit(provider["auth_link"])
                query = dict(parse_qsl(parts.query))
                query.update(response_type="id_token token", nonce=secrets.token_urlsafe(16))
                provider["auth_link"] = urlunsplit(parts._replace(query=urlencode(query)))
        return providers

    @http.route()
    def web_login(self, *args, **kw):
        """Go straight to the suite's sign-in. /web/login?local=1 shows Odoo's own form."""
        if (
            request.httprequest.method == "GET"
            and not request.session.uid
            and not request.params.get("local")
            and not request.params.get("oauth_error")
        ):
            maktab = request.env.ref(PROVIDER_XMLID, raise_if_not_found=False)
            for provider in self.list_providers():
                if maktab and provider["id"] == maktab.id:
                    return request.redirect(provider["auth_link"], local=False)
        return super().web_login(*args, **kw)
