# Thawani checkout API: https://thawani-technologies.stoplight.io/docs/thawani-ecommerce-api
API_URLS = {
    "test": "https://uatcheckout.thawani.om/",
    "enabled": "https://checkout.thawani.om/",
}

# Thawani only settles in Omani rial. Amounts are sent in baisa (1 OMR = 1000 baisa).
SUPPORTED_CURRENCIES = ["OMR"]

DEFAULT_PAYMENT_METHOD_CODES = {"card", "visa", "mastercard", "omannet"}

# Thawani session payment_status -> Odoo transaction state
PAYMENT_STATUS_MAPPING = {
    "pending": ["unpaid"],
    "done": ["paid"],
    "cancel": ["cancelled", "canceled", "expired"],
}

# Thawani rejects long product names.
MAX_PRODUCT_NAME = 40

# Webhooks older than this are rejected (seconds).
WEBHOOK_MAX_AGE = 600
