#!/usr/bin/env bash
# render-init.sh — Render db/init.sql into plain SQL with a fixed EMBED_DIMS value.
# Usage: ./scripts/render-init.sh [EMBED_DIMS] > init-768.sql
set -euo pipefail

DIMS="${1:-${EMBED_DIMS:-768}}"
if ! [[ "$DIMS" =~ ^[1-9][0-9]*$ ]]; then
  echo "Error: EMBED_DIMS must be a positive integer, got: $DIMS" >&2
  exit 2
fi

if [ "$DIMS" -gt 2000 ]; then
  echo "Warning: pgvector HNSW indexes on vector columns support up to 2000 dimensions (got $DIMS)." >&2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INIT_SQL="${SCRIPT_DIR}/../db/init.sql"

awk -v dims="$DIMS" '
  BEGIN { q = sprintf("%c", 39) }
  /^\\set / { next }
  /^\\echo / { next }
  /^\\if / {
    if ($0 ~ /EMBED_DIMS/) { skip_embed = 1 } else { skip_block = 1 }
    next
  }
  /^\\else/ { next }
  /^\\endif/ {
    skip_embed = 0
    skip_block = 0
    next
  }
  skip_embed || skip_block { next }
  {
    gsub(":" q "EMBED_DIMS" q, q dims q)
    gsub(":EMBED_DIMS", dims)
    print
  }
' "$INIT_SQL"
