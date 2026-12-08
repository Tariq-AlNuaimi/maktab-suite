import hashlib
import hmac
import time
from unittest.mock import patch

from werkzeug.exceptions import Forbidden

from odoo.fields import Command
from odoo.tests import tagged

from odoo.addons.payment.tests.common import PaymentCommon
from odoo.addons.payment_thawani.controllers.main import ThawaniController

SEND = "odoo.addons.payment.models.payment_provider.PaymentProvider._send_api_request"


@tagged("post_install", "-at_install")
class TestThawani(PaymentCommon):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.currency = cls._enable_currency("OMR")
        cls.amount = 12.345
        cls.provider = cls._prepare_provider(
            "thawani",
            update_values={
                "thawani_publishable_key": "pk_test",
                "thawani_secret_key": "sk_test",
                "thawani_webhook_secret": "whsec_test",
                "available_currency_ids": [Command.set(cls.currency.ids)],
            },
        )

    def _session(self, status):
        return {
            "session_id": "checkout_abc",
            "client_reference_id": self.reference,
            "payment_status": status,
            "total_amount": 12345,
            "currency": "OMR",
        }

    def test_only_omr_supported(self):
        self.assertEqual(self.provider._get_supported_currencies().mapped("name"), ["OMR"])

    def test_uses_test_api_in_test_mode(self):
        self.assertEqual(self.provider.state, "test")
        self.assertEqual(
            self.provider._build_request_url("checkout/session"),
            "https://uatcheckout.thawani.om/api/v1/checkout/session",
        )
        self.assertEqual(
            self.provider._build_request_headers("POST", "checkout/session", {}),
            {"thawani-api-key": "sk_test"},
        )

    def test_rendering_creates_session_in_baisa(self):
        tx = self._create_transaction(flow="redirect")
        with patch(SEND, return_value={"session_id": "checkout_abc"}) as send:
            values = tx._get_specific_rendering_values(None)
        payload = send.call_args.kwargs["json"]
        self.assertEqual(payload["products"][0]["unit_amount"], 12345)
        self.assertEqual(payload["client_reference_id"], self.reference)
        self.assertIn("/payment/thawani/return?reference=", payload["success_url"])
        self.assertEqual(tx.provider_reference, "checkout_abc")
        self.assertEqual(
            values,
            {
                "api_url": "https://uatcheckout.thawani.om/pay/checkout_abc",
                "publishable_key": "pk_test",
            },
        )

    def test_redirect_form_carries_key(self):
        tx = self._create_transaction(flow="redirect")
        with patch(SEND, return_value={"session_id": "checkout_abc"}):
            processing_values = tx._get_processing_values()
        form = self._extract_values_from_html_form(processing_values["redirect_form_html"])
        self.assertEqual(form["action"], "https://uatcheckout.thawani.om/pay/checkout_abc")
        self.assertEqual(form["method"], "get")
        self.assertEqual(form["inputs"], {"key": "pk_test"})

    def test_paid_session_confirms(self):
        tx = self._create_transaction(flow="redirect")
        tx._process("thawani", self._session("paid"))
        self.assertEqual(tx.state, "done")

    def test_unpaid_session_is_pending(self):
        tx = self._create_transaction(flow="redirect")
        tx._process("thawani", self._session("unpaid"))
        self.assertEqual(tx.state, "pending")

    def test_cancelled_session_cancels(self):
        tx = self._create_transaction(flow="redirect")
        tx._process("thawani", self._session("cancelled"))
        self.assertEqual(tx.state, "cancel")

    def test_amount_mismatch_is_rejected(self):
        tx = self._create_transaction(flow="redirect")
        data = dict(self._session("paid"), total_amount=1)
        tx._process("thawani", data)
        self.assertNotEqual(tx.state, "done")

    def test_webhook_signature(self):
        body, ts = '{"data":{}}', str(int(time.time()))
        good = hmac.new(b"whsec_test", f"{body}-{ts}".encode(), hashlib.sha256).hexdigest()
        ThawaniController._verify_signature(body, good, ts, "whsec_test")
        for sig, stamp, secret in (
            ("bad", ts, "whsec_test"),
            (good, str(int(time.time()) - 3600), "whsec_test"),
            (good, ts, False),
            (None, ts, "whsec_test"),
        ):
            with self.assertRaises(Forbidden):
                ThawaniController._verify_signature(body, sig, stamp, secret)
