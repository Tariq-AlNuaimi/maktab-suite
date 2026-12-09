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
# Only modules that install on plain Odoo Community 19 are linked.
set -eu
cd "$(dirname "$0")/.."

DIR=config/odoo/addons
mkdir -p "$DIR/.src"

# Each source is pinned to an exact commit of its 19.0 branch, so every install
# gets the same reviewed code. To update: check the new commit, change it here.
# fetch_from <git url> <name> <commit> <module>...
fetch_from() {
  url=$1
  repo=$2
  sha=$3
  shift 3
  src="$DIR/.src/$repo"
  if [ ! -d "$src/.git" ]; then
    git init -q "$src"
    git -C "$src" remote add origin "$url"
  fi
  git -C "$src" fetch -q --depth 1 origin "$sha"
  git -C "$src" checkout -q --detach FETCH_HEAD
  [ "$(git -C "$src" rev-parse HEAD)" = "$sha" ] || { echo "fail $repo: not at $sha" >&2; exit 1; }
  for m in "$@"; do
    if [ -f "$src/$m/__manifest__.py" ]; then
      ln -sfn ".src/$repo/$m" "$DIR/$m"
    else
      echo "skip $m (not in $repo)"
    fi
  done
  echo "ok   $repo $sha"
}

# fetch <OCA repo> <commit> <module>...
fetch() {
  repo=$1
  shift
  fetch_from "https://github.com/OCA/$repo.git" "$repo" "$@"
}

fetch contract 07aee60fec6515918d45690b375a7cae24e0b96f \
  contract contract_invoice_auto_validate contract_line_successor \
  contract_refund_on_stop contract_sale contract_sale_invoicing contract_termination \
  contract_update_last_date_invoiced contract_variable_qty_prorated \
  contract_variable_quantity product_contract subscription_oca subscription_oca_rating

fetch field-service a24a071f83b13836d6a150d39c5ef873fa4099b2 \
  base_territory fieldservice fieldservice_account fieldservice_activity \
  fieldservice_availability fieldservice_calendar fieldservice_crm \
  fieldservice_equipment_stock fieldservice_expense fieldservice_kanban_info \
  fieldservice_portal fieldservice_project fieldservice_purchase fieldservice_recurring \
  fieldservice_repair fieldservice_route fieldservice_route_availability \
  fieldservice_sale fieldservice_sale_recurring fieldservice_sale_stock fieldservice_size \
  fieldservice_skill fieldservice_stage_server_action fieldservice_stage_validation \
  fieldservice_stock fieldservice_timesheet fieldservice_vehicle

fetch payroll 29747b30e9af4405741f19a59595e44f35af47f0 \
  payroll payroll_account

fetch_from https://github.com/openeducat/openeducat_erp.git openeducat 0c4fe108693682d57d8bd970e2b1055620dacb64 \
  openeducat_core openeducat_activity openeducat_admission openeducat_assignment \
  openeducat_attendance openeducat_classroom openeducat_erp openeducat_exam \
  openeducat_facility openeducat_fees openeducat_library openeducat_parent \
  openeducat_timetable

echo "Now run: docker compose restart odoo"
