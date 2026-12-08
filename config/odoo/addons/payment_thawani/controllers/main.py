import hashlib
import hmac
import time

from werkzeug.exceptions import Forbidden

from odoo import http
from odoo.exceptions import ValidationError
from odoo.http import request

from odoo.addons.payment.logging import get_payment_logger
from odoo.addons.payment_thawani import const

_logger = get_payment_logger(__name__)


class ThawaniController(http.Controller):
    _return_url = "/payment/thawani/return"
    _webhook_url = "/payment/thawani/webhook"

    @http.route(_return_url, type="http", methods=["GET"], auth="public")
    def thawani_return(self, reference=None, cancelled=None, **kwargs):
        """The customer is back from Thawani's page. The status is always re-read from
        Thawani, never trusted from the URL."""
        tx_sudo = request.env["payment.transaction"].sudo()._search_by_reference(
            "thawani", {"client_reference_id": reference}
        )
        if tx_sudo and tx_sudo.provider_reference:
            data = self._fetch(tx_sudo)
            if data is not None:
                if cancelled and (data.get("payment_status") or "").lower() == "unpaid":
                    data = dict(data, payment_status="cancelled")
                tx_sudo._process("thawani", data)
        return request.redirect("/payment/status")

    @http.route(_webhook_url, type="http", methods=["POST"], auth="public", csrf=False)
    def thawani_webhook(self):
        raw = request.httprequest.get_data(as_text=True)
        payload = request.get_json_data()
        data = payload.get("data") or {}
        tx_sudo = request.env["payment.transaction"].sudo()._search_by_reference(
            "thawani", {"client_reference_id": data.get("client_reference_id")}
        )
        if tx_sudo:
            headers = request.httprequest.headers
            self._verify_signature(
                raw,
                headers.get("thawani-signature"),
                headers.get("thawani-timestamp"),
                tx_sudo.provider_id.thawani_webhook_secret,
            )
            fresh = self._fetch(tx_sudo)
            if fresh is not None:
                tx_sudo._process("thawani", fresh)
        return request.make_json_response("")

    @staticmethod
    def _fetch(tx_sudo):
        try:
            return tx_sudo._thawani_fetch_session()
        except ValidationError:
            _logger.error("Unable to read Thawani session for %s", tx_sudo.reference)
            return None

    @staticmethod
    def _verify_signature(raw_body, signature, timestamp, secret):
        """Thawani signs `raw_body + "-" + timestamp` with HMAC-SHA256 (hex)."""
        if not secret or not signature or not timestamp:
            _logger.warning("Thawani notification without signature or webhook secret.")
            raise Forbidden()
        try:
            age = abs(time.time() - int(timestamp))
        except ValueError:
            raise Forbidden() from None
        if age > const.WEBHOOK_MAX_AGE:
            _logger.warning("Thawani notification with a stale timestamp.")
            raise Forbidden()
        expected = hmac.new(
            secret.encode(), f"{raw_body}-{timestamp}".encode(), hashlib.sha256
        ).hexdigest()
        if not hmac.compare_digest(expected, signature):
            _logger.warning("Thawani notification with an invalid signature.")
            raise Forbidden()
