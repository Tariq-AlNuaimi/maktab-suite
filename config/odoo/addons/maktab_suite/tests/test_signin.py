import base64
import json
from unittest.mock import patch

from odoo.addons.auth_oauth.models.res_users import ResUsers as OAuthUsers

from odoo.exceptions import AccessDenied
from odoo.tests import TransactionCase, tagged


def _jwt(claims):
    def enc(value):
        return base64.urlsafe_b64encode(json.dumps(value).encode()).rstrip(b"=").decode()

    return f"{enc({'alg': 'RS256'})}.{enc(claims)}.c2ln"


@tagged("post_install", "-at_install")
class TestSuiteSignIn(TransactionCase):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.provider = cls.env.ref("maktab_suite.provider_maktab")
        cls.Users = cls.env["res.users"]
        cls.admin = cls.env.ref("base.user_admin")
        cls.admin.write({"email": "boss@example.com"})

    def _signin(self, uid, email):
        validation = {"user_id": uid, "email": email, "name": email}
        return self.Users._auth_oauth_signin(self.provider.id, validation, {"access_token": "t"})

    def _employee(self, login):
        return self.Users.create({"name": login, "login": login, "email": login})

    def test_new_account_becomes_employee(self):
        login = self._signin("u1", "New.Person@Example.com")
        user = self.Users.search([("login", "=", login)])
        self.assertEqual(login, "new.person@example.com")
        self.assertEqual(user.oauth_uid, "u1")
        self.assertFalse(user.has_group("base.group_system"))

    def test_existing_user_linked_case_insensitively(self):
        user = self._employee("Sara@Example.com")
        self.assertEqual(self._signin("u2", "sara@example.com"), user.login)
        self.assertEqual(user.oauth_uid, "u2")

    def test_wildcards_do_not_match(self):
        user = self._employee("a_b@example.com")
        login = self._signin("u3", "axb@example.com")
        self.assertEqual(login, "axb@example.com")
        self.assertFalse(user.oauth_uid)

    def test_administrator_not_linked_by_address(self):
        with patch.dict("os.environ", {"ADMIN_EMAIL": ""}), self.assertRaises(AccessDenied):
            self._signin("u4", "boss@example.com")
        self.assertFalse(self.admin.oauth_uid)

    def test_configured_administrator_linked(self):
        with patch.dict("os.environ", {"ADMIN_EMAIL": "Boss@example.com"}):
            self._signin("u5", "boss@example.com")
        self.assertEqual(self.admin.oauth_uid, "u5")

    def test_user_tied_to_other_account_refused(self):
        user = self._employee("omar@example.com")
        user.write({"oauth_provider_id": self.provider.id, "oauth_uid": "old"})
        with self.assertRaises(AccessDenied):
            self._signin("u6", "omar@example.com")
        self.assertEqual(user.oauth_uid, "old")

    def _validate(self, token):
        with patch.object(OAuthUsers, "_auth_oauth_validate", return_value={"user_id": "u9"}):
            return self.Users._auth_oauth_validate(self.provider.id, token)

    def test_token_for_odoo_accepted(self):
        self.assertEqual(self._validate(_jwt({"aud": "odoo"}))["user_id"], "u9")
        self.assertEqual(self._validate(_jwt({"aud": ["x", "odoo"]}))["user_id"], "u9")

    def test_token_for_another_app_refused(self):
        for token in (_jwt({"aud": "nextcloud"}), _jwt({}), "opaque-token", "a.!!.c"):
            with self.subTest(token=token), self.assertRaises(AccessDenied):
                self._validate(token)
