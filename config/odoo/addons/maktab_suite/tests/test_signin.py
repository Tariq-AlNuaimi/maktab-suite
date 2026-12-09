from unittest.mock import patch

from odoo.exceptions import AccessDenied
from odoo.tests import TransactionCase, tagged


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
