#!/usr/bin/env bash
# Builds Lambda deployment packages.
# Usage: bash scripts/make-lambda-zips.sh
# Then:  terraform apply  (archive_file zips pkg/ at plan time)

set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE_ROOT="$ROOT/lambdas"
BUILD_ROOT="${LAMBDA_BUILD_ROOT:-$SOURCE_ROOT}"

for fn in api_query api_action tx_processor dlq_handler trainer; do
  DIR="$SOURCE_ROOT/$fn"
  PKG="$BUILD_ROOT/$fn/pkg"
  echo "==> $fn"
  mkdir -p "$PKG"
  if [[ "$PKG" != "$DIR/pkg" ]]; then
    cp -R "$DIR/pkg/." "$PKG/"
  fi
  if [[ "$fn" == "tx_processor" || "$fn" == "dlq_handler" ]]; then
    cp "$SOURCE_ROOT/api_query/pkg/db.py" "$PKG/db.py"
  fi
  python3 -m pip install --target "$PKG" --upgrade -r "$DIR/requirements.txt" -q
  echo "    done: $PKG"
done

echo "All packages ready."
