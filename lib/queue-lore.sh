#!/usr/bin/env bash
# Return the package directory of the installed Lore CLI and its matching Enso bridge.
set -euo pipefail
cli="$(command -v lore)" || { echo "Install Lore 0.5.7 or later for committed queues." >&2; exit 1; }
cli="$(readlink -f "$cli")"
package="$(dirname "$(dirname "$cli")")"
if [ ! -r "$package/integrations/enso/lore_bridge.py" ] ||
   ! "$cli" work claim --help | grep -- '--queue-label' >/dev/null; then
  echo "Install the standard Lore package with committed queue support (0.5.7 or later)." >&2
  exit 1
fi
printf '%s\n' "$package"
