#!/usr/bin/env bash
# Uploads the raw ERP/CRM CSVs (data/erp, data/crm at the repo root -- not
# inside aroma_lake/) to the bronze.raw Volume created by resources/catalog.yml.
#
# Usage: scripts/subir-raw.sh <profile> <catalog>
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "Usage: $0 <profile> <catalog>" >&2
  exit 1
fi

profile="$1"
catalog="$2"

repo_root=$(git rev-parse --show-toplevel)
volume="dbfs:/Volumes/${catalog}/bronze/raw"

for sistema in erp crm; do
  src="${repo_root}/data/${sistema}"
  if [[ ! -d "$src" ]]; then
    echo "Missing ${src} -- nothing to upload for ${sistema}." >&2
    exit 1
  fi
  databricks fs cp --recursive --overwrite --profile "$profile" "$src" "${volume}/${sistema}"
done

echo "Raw CSVs uploaded to ${volume}."
