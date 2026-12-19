#!/bin/sh
# Update the vendored nbfc-lib client library sources in src/.
#
# Usage: ./update_nbfc_lib.sh [path-to-nbfc-lib-checkout]
#
# Defaults to the nbfc-lib checkout inside the project directory
# (./nbfc-lib), which is gitignored on purpose.

set -e

root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
src=${1:-$root/nbfc-lib}

[ -d "$src" ] || { echo "error: no nbfc-lib checkout at $src" >&2; exit 1; }

files="nbfc.h nbfc.c nxjson.c nxjson.h"

for f in $files; do
  [ -f "$src/$f" ] || { echo "error: $src/$f missing" >&2; exit 1; }
done

for f in $files; do
  cp "$src/$f" "$root/src/$f"
  echo "updated src/$f"
done