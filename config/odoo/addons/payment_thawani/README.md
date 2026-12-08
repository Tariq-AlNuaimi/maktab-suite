# Payment Provider: Thawani (Odoo 19 Community)

Accept online payments in Omani rial through [Thawani Pay](https://thawani.om)
(cards and OmanNet) on Odoo invoices, quotations, the website shop and
anywhere else Odoo shows a **Pay now** button. Part of
[Maktab Suite](https://github.com/Tariq-AlNuaimi/maktab-suite). Licence: LGPL-3.0.

## How it works

1. The customer clicks **Pay now**. Odoo creates a Thawani checkout session
   (amount in baisa) and sends the customer to Thawani's hosted payment page.
   Card details never touch your server.
2. After paying (or cancelling), Thawani returns the customer to
   `/payment/thawani/return`. Odoo reads the session back from Thawani and
   marks the payment as done, pending or cancelled. The status is never
   taken from the browser.
3. Optional: Thawani's webhook (`/payment/thawani/webhook`) confirms payments
   even if the customer closes the browser. Each notification is checked with
   the webhook secret (HMAC-SHA256, 10-minute window) and then re-read from
   Thawani.

## Setup

1. In Odoo: **Apps** → search _Thawani_ → **Activate** _Payment Provider: Thawani_.
2. **Invoicing/Website → Configuration → Payment Providers → Thawani**.
3. Enter the **Publishable Key** and **Secret Key** from the Thawani merchant
   portal. For a webhook, set its URL to
   `https://erp.<your domain>/payment/thawani/webhook` in the portal and copy
   the **Webhook Secret** here.
4. Set **State** to _Test Mode_ (Thawani's UAT environment, test cards) or
   _Enabled_ (live payments), and publish the provider.

Thawani settles only in OMR, so the provider appears only for OMR amounts.
Zero-amount card validation and saved cards are not supported.

## Tests

```sh
odoo -d <test db> -i payment_thawani --test-tags /payment_thawani --stop-after-init
```
