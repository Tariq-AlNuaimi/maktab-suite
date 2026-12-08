#!/bin/sh
# Fetch optional open-source Odoo Community add-ons and make them available in
# Odoo's Apps screen. From the Odoo Community Association (OCA):
#   - Contracts & subscriptions: recurring invoices, renewals, terminations
#   - Field service: work orders, routes, technicians, equipment, vehicles
#   - Payroll: salary structures and rules, payslips, payslip batches, accounting
# From OpenEduCat (LGPL-3.0):
#   - School / nursery: students, parents, admissions, fees, classes, timetable,
#     attendance, exams, library
# The Thawani payment provider (payment_thawani) ships in this repo; nothing to fetch.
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

# fetch_from <git url> <name> <module>...
fetch_from() {
  url=$1
  repo=$2
  shift 2
  src="$DIR/.src/$repo"
  if [ -d "$src/.git" ]; then
    git -C "$src" pull -q --ff-only
  else
    git clone -q --depth 1 -b "$BRANCH" "$url" "$src"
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

# fetch <OCA repo> <module>...
fetch() {
  repo=$1
  shift
  fetch_from "https://github.com/OCA/$repo.git" "$repo" "$@"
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

fetch payroll \
  payroll payroll_account

fetch_from https://github.com/openeducat/openeducat_erp.git openeducat \
  openeducat_core openeducat_activity openeducat_admission openeducat_assignment \
  openeducat_attendance openeducat_classroom openeducat_erp openeducat_exam \
  openeducat_facility openeducat_fees openeducat_library openeducat_parent \
  openeducat_timetable

echo "Now run: docker compose restart odoo"
