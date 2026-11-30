#!/usr/bin/env bash
# Print the directory containing a matched Lore CLI and bridge for committed dispatch.
# Keep this project-scoped so other workflows can upgrade independently.
set -euo pipefail
rev=f3788b8b3ae95fc3bed1c07cbf76f0bd51bfbdaa
cache="${XDG_DATA_HOME:-$HOME/.local/share}/enso-agent"
dest="$cache/lore-$rev"
mkdir -p "$cache"
if [ ! -d "$dest" ]; then
  tmp="$(mktemp -d "$cache/.lore-queue.XXXXXX")"
  trap 'rm -rf "$tmp"' EXIT
  src="$HOME/apps/lore"
  if ! git -C "$src" cat-file -e "$rev^{commit}" 2>/dev/null; then
    git -C "$src" fetch --quiet origin "$rev"
  fi
  git -C "$src" archive "$rev" | tar -x -C "$tmp"
  (cd "$tmp" && npm ci --ignore-scripts --no-audit --no-fund && npm run build) >&2
  chmod 755 "$tmp/dist/cli.js"
  "$tmp/dist/cli.js" work claim --help | grep -- '--queue-label' >/dev/null
  # A second installer may have published the same immutable build.
  mv -T "$tmp" "$dest" 2>/dev/null || [ -d "$dest" ]
fi
printf '%s\n' "$dest"
