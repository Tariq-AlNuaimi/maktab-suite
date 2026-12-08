{
    "name": "Payment Provider: Thawani",
    "version": "19.0.1.0.0",
    "category": "Accounting/Payment Providers",
    "summary": "Thawani Pay, the Omani payment gateway (cards and OmanNet), for Odoo Community.",
    "description": " ",
    "depends": ["payment"],
    "data": [
        "views/payment_thawani_templates.xml",
        "views/payment_provider_views.xml",
        "data/payment_provider_data.xml",
    ],
    "post_init_hook": "post_init_hook",
    "uninstall_hook": "uninstall_hook",
    "author": "Maktab Suite contributors",
    "website": "https://github.com/Tariq-AlNuaimi/maktab-suite",
    "license": "LGPL-3",
    "installable": True,
}
