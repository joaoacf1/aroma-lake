#!/usr/bin/env bash
# Creates the Unity Catalog catalog this bundle deploys into.
#
# Not a bundle resource (Declarative Automation Bundles don't support a
# "catalogs" resource type) and deliberately created via SQL rather than the
# `databricks catalogs create` API: on Databricks Free Edition, that API
# rejects catalog creation without a metastore-level managed location
# ("Metastore storage root URL does not exist. Default Storage is enabled in
# your account."). The SQL form works regardless of edition.
#
# Usage: scripts/criar-catalogo.sh <profile> <catalog>
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "Usage: $0 <profile> <catalog>" >&2
  exit 1
fi

profile="$1"
catalog="$2"

python_bin=$(command -v python3 || command -v python)
if [[ -z "$python_bin" ]]; then
  echo "No python3/python on PATH; needed to parse the warehouse lookup JSON." >&2
  exit 1
fi

warehouse_id=$(
  databricks experimental aitools tools get-default-warehouse --profile "$profile" --output json \
    | "$python_bin" -c "import json,sys; print(json.load(sys.stdin)['id'])"
)

databricks experimental aitools tools query \
  --profile "$profile" \
  --warehouse "$warehouse_id" \
  "CREATE CATALOG IF NOT EXISTS \`${catalog}\`"

echo "Catalog '${catalog}' ready (warehouse ${warehouse_id})."
