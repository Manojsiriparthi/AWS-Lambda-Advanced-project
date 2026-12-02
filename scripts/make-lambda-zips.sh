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
  cp "$DIR"/*.py "$PKG"/ 2>/dev/null || true
  pip install --target "$PKG" --upgrade -r "$DIR/requirements.txt" -q
  echo "    done: $PKG"
done

echo "All packages ready."
