#!/bin/bash
set -euo pipefail

SHARE="$PREFIX/share/coble"
mkdir -p "$PREFIX/bin" "$SHARE"

cp code/coble code/coble-*.sh code/coble-*.R code/coble.Dockerfile code/coble.def code/coble.steps.sh code/tml_*.cbl "$SHARE/"
chmod +x "$SHARE/coble" "$SHARE"/coble-*.sh "$SHARE"/coble-*.R

# Launcher on the PATH
cat > "$PREFIX/bin/coble" <<'LAUNCHER'
#!/usr/bin/env bash
bin_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "$bin_dir/../share/coble/coble" "$@"
LAUNCHER
chmod +x "$PREFIX/bin/coble"
