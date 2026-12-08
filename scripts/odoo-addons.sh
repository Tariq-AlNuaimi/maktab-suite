#!/bin/sh
# Fetch optional Odoo Community add-ons from the Odoo Community Association (OCA,
# AGPL-3.0) and make them available in Odoo's Apps screen:
#   - Contracts & subscriptions: recurring invoices, renewals, terminations
#   - Field service: work orders, routes, technicians, equipment, vehicles
#
#   ./scripts/odoo-addons.sh          # fetch or update, then:
#   docker compose restart odoo       # Odoo: Apps > Update Apps List > install
#
# Only modules that install on plain Odoo Community 19 are linked. Re-run the
# script to update them.
set -eu
cd "$(dirname "$0")/.."

BRANCH="${ODOO_ADDONS_BRANCH:-19.0}"
DIR=config/odoo/addons
mkdir -p "$DIR/.src"

fetch() {
  repo=$1
  shift
  src="$DIR/.src/$repo"
  if [ -d "$src/.git" ]; then
    git -C "$src" pull -q --ff-only
  else
    git clone -q --depth 1 -b "$BRANCH" "https://github.com/OCA/$repo.git" "$src"
  fi
  for m in "$@"; do
    if [ -f "$src/$m/__manifest__.py" ]; then
      ln -sfn ".src/$repo/$m" "$DIR/$m"
    else
      echo "skip $m (not in $repo $BRANCH)"
    fi
  done
  echo "ok   $repo"
}

fetch contract \
  contract contract_invoice_auto_validate contract_line_successor \
  contract_refund_on_stop contract_sale contract_sale_invoicing contract_termination \
  contract_update_last_date_invoiced contract_variable_qty_prorated \
  contract_variable_quantity product_contract subscription_oca subscription_oca_rating

fetch field-service \
  base_territory fieldservice fieldservice_account fieldservice_activity \
  fieldservice_availability fieldservice_calendar fieldservice_crm \
  fieldservice_equipment_stock fieldservice_expense fieldservice_kanban_info \
  fieldservice_portal fieldservice_project fieldservice_purchase fieldservice_recurring \
  fieldservice_repair fieldservice_route fieldservice_route_availability \
  fieldservice_sale fieldservice_sale_recurring fieldservice_sale_stock fieldservice_size \
  fieldservice_skill fieldservice_stage_server_action fieldservice_stage_validation \
  fieldservice_stock fieldservice_timesheet fieldservice_vehicle

echo "Now run: docker compose restart odoo"
