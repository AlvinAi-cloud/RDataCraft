#!/bin/bash
set -euo pipefail
RDATACRAFT_ROOT="$(cd "$(dirname "$0")" && pwd)"
# Keep the launcher pointed at the installed release across in-place updates.
for RDATACRAFT_APP in "/Applications/RDataCraft.app" "$HOME/Applications/RDataCraft.app"; do
  if [[ -x "$RDATACRAFT_APP/Contents/MacOS/RDataCraft" ]]; then
    exec /usr/bin/open -a "$RDATACRAFT_APP" "$@"
  fi
done
RDATACRAFT_CANDIDATES=("RDataCraft.app" "RDataCraft Local Preview.app")
for RDATACRAFT_NAME in "${RDATACRAFT_CANDIDATES[@]}"; do
  RDATACRAFT_APP="$RDATACRAFT_ROOT/dist/$RDATACRAFT_NAME"
  if [[ -d "$RDATACRAFT_APP" ]]; then
    exec /usr/bin/open -a "$RDATACRAFT_APP" "$@"
  fi
done
printf 'Extract the matching Mac ZIP in dist/ or build the native app as described in PLATFORM_SUPPORT.md.\n' >&2
exit 1
