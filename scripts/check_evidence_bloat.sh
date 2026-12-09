#!/usr/bin/env bash
# Evidence bloat guard: fail on committed PNG captures under .github/evidence/.
# Historical PNG evidence lives in git history or CI artifacts (shell#798).
# Run: ./scripts/check_evidence_bloat.sh
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -d ".github/evidence" ]; then
    echo "evidence-bloat guard: PASS (no .github/evidence directory)"
    exit 0
fi

hits="$(find .github/evidence -type f \( -iname '*.png' -o -iname '*.webp' -o -iname '*.jpg' -o -iname '*.jpeg' \) | sort)"
if [ -n "$hits" ]; then
    echo "evidence-bloat guard: FAIL — raster captures must not be committed under .github/evidence/:" >&2
    printf '  %s\n' "$hits" >&2
    exit 1
fi

echo "evidence-bloat guard: PASS (zero raster captures under .github/evidence/)"
