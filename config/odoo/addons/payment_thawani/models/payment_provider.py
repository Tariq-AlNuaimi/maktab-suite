from odoo import api, fields, models
from odoo.tools.urls import urljoin as url_join

from odoo.addons.payment import utils as payment_utils
from odoo.addons.payment.const import REPORT_REASONS_MAPPING
from odoo.addons.payment_thawani import const


class PaymentProvider(models.Model):
    _inherit = "payment.provider"

    code = fields.Selection(
        selection_add=[("thawani", "Thawani")], ondelete={"thawani": "set default"}
    )
    thawani_publishable_key = fields.Char(
        string="Thawani Publishable Key",
        help="Identifies the merchant on Thawani's hosted payment page.",
        required_if_provider="thawani",
        copy=False,
    )
    thawani_secret_key = fields.Char(
        string="Thawani Secret Key",
        required_if_provider="thawani",
        copy=False,
        groups="base.group_system",
    )
    thawani_webhook_secret = fields.Char(
        string="Thawani Webhook Secret",
        help="Optional. Set it to accept Thawani's server-to-server notifications.",
        copy=False,
        groups="base.group_system",
    )

    def _get_supported_currencies(self):
        supported = super()._get_supported_currencies()
        if self.code == "thawani":
            supported = supported.filtered(lambda c: c.name in const.SUPPORTED_CURRENCIES)
        return supported

    def _get_default_payment_method_codes(self):
        self.ensure_one()
        if self.code != "thawani":
            return super()._get_default_payment_method_codes()
        return const.DEFAULT_PAYMENT_METHOD_CODES

    @api.model
    def _get_compatible_providers(self, *args, is_validation=False, report=None, **kwargs):
        """Thawani cannot run zero-amount validation payments."""
        providers = super()._get_compatible_providers(
            *args, is_validation=is_validation, report=report, **kwargs
        )
        if is_validation:
            unfiltered = providers
            providers = providers.filtered(lambda p: p.code != "thawani")
            payment_utils.add_to_report(
                report,
                unfiltered - providers,
                available=False,
                reason=REPORT_REASONS_MAPPING["validation_not_supported"],
            )
        return providers

    # === REQUEST HELPERS === #

    def _thawani_base_url(self):
        return const.API_URLS["enabled" if self.state == "enabled" else "test"]

    def _build_request_url(self, endpoint, **kwargs):
        if self.code != "thawani":
            return super()._build_request_url(endpoint, **kwargs)
        return url_join(self._thawani_base_url(), f"api/v1/{endpoint}")

    def _build_request_headers(self, *args, **kwargs):
        if self.code != "thawani":
            return super()._build_request_headers(*args, **kwargs)
        return {"thawani-api-key": self.thawani_secret_key}

    def _parse_response_error(self, response):
        if self.code != "thawani":
            return super()._parse_response_error(response)
        try:
            return response.json().get("description", "")
        except ValueError:
            return response.text[:200]

    def _parse_response_content(self, response, **kwargs):
        if self.code != "thawani":
            return super()._parse_response_content(response, **kwargs)
        return response.json()["data"]
