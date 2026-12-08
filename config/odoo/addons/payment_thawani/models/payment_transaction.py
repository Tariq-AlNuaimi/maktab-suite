from urllib.parse import urlencode

from odoo import _, api, models
from odoo.exceptions import ValidationError
from odoo.tools import urls

from odoo.addons.payment import utils as payment_utils
from odoo.addons.payment.logging import get_payment_logger
from odoo.addons.payment_thawani import const
from odoo.addons.payment_thawani.controllers.main import ThawaniController

_logger = get_payment_logger(__name__)


class PaymentTransaction(models.Model):
    _inherit = "payment.transaction"

    def _get_specific_rendering_values(self, processing_values):
        """Create a Thawani checkout session and return the hosted page to redirect to."""
        res = super()._get_specific_rendering_values(processing_values)
        if self.provider_code != "thawani":
            return res

        base_url = self.provider_id.get_base_url()
        return_url = urls.urljoin(base_url, ThawaniController._return_url)
        name = self.reference
        if len(name) > const.MAX_PRODUCT_NAME:
            name = name[: const.MAX_PRODUCT_NAME - 3] + "..."
        payload = {
            "client_reference_id": self.reference,
            "mode": "payment",
            "products": [
                {
                    "name": name,
                    "quantity": 1,
                    "unit_amount": payment_utils.to_minor_currency_units(
                        self.amount, self.currency_id
                    ),
                }
            ],
            "success_url": f"{return_url}?{urlencode({'reference': self.reference})}",
            "cancel_url": f"{return_url}?{urlencode({'reference': self.reference, 'cancelled': 1})}",
            "metadata": {"odoo_reference": self.reference},
        }
        try:
            session = self._send_api_request("POST", "checkout/session", json=payload)
        except ValidationError as error:
            self._set_error(str(error))
            return {}

        self.provider_reference = session["session_id"]
        return {
            "api_url": urls.urljoin(
                self.provider_id._thawani_base_url(), f"pay/{session['session_id']}"
            ),
            "publishable_key": self.provider_id.thawani_publishable_key,
        }

    def _thawani_fetch_session(self):
        """Read the session back from Thawani: the only source of truth for its status."""
        self.ensure_one()
        return self._send_api_request("GET", f"checkout/session/{self.provider_reference}")

    @api.model
    def _extract_reference(self, provider_code, payment_data):
        if provider_code != "thawani":
            return super()._extract_reference(provider_code, payment_data)
        return payment_data.get("client_reference_id")

    def _extract_amount_data(self, payment_data):
        if self.provider_code != "thawani":
            return super()._extract_amount_data(payment_data)
        return {
            "amount": payment_utils.to_major_currency_units(
                payment_data.get("total_amount", 0), self.currency_id
            ),
            "currency_code": payment_data.get("currency"),
        }

    def _apply_updates(self, payment_data):
        if self.provider_code != "thawani":
            return super()._apply_updates(payment_data)

        self.provider_reference = payment_data.get("session_id") or self.provider_reference
        status = (payment_data.get("payment_status") or "").lower()
        if status in const.PAYMENT_STATUS_MAPPING["pending"]:
            self._set_pending()
        elif status in const.PAYMENT_STATUS_MAPPING["done"]:
            self._set_done()
        elif status in const.PAYMENT_STATUS_MAPPING["cancel"]:
            self._set_canceled()
        else:
            _logger.warning(
                "Received data with invalid payment status (%s) for transaction %s.",
                status,
                self.reference,
            )
            self._set_error(_("Unknown payment status: %s", status))
