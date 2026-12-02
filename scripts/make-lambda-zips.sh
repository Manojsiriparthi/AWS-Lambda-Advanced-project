#!/usr/bin/env bash
# Builds Lambda deployment packages.
# Usage: bash scripts/make-lambda-zips.sh
# Then:  terraform apply  (archive_file zips pkg/ at plan time)

set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

for fn in api_query api_action tx_processor dlq_handler trainer; do
  DIR="$ROOT/lambdas/$fn"
  PKG="$DIR/pkg"
  echo "==> $fn"
  mkdir -p "$PKG"
  if [[ "$fn" == "tx_processor" || "$fn" == "dlq_handler" ]]; then
    cp "$ROOT/lambdas/api_query/pkg/db.py" "$PKG/db.py"
  fi
  pip install --target "$PKG" --upgrade -r "$DIR/requirements.txt" -q
  echo "    done: $PKG"
done

echo "All packages ready."
