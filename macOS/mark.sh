#!/bin/bash
set -eu
# Use the Codex glyph installed locally, like the Omarchy asset lookup.
for icon in "${CODEX_HOME:-$HOME/.codex}"/plugins/cache/openai-curated-remote/cloud-environment/*/assets/codex.svg; do
    if [[ -f "$icon" ]]; then cp "$icon" "$1/codex.svg"; fi
done
