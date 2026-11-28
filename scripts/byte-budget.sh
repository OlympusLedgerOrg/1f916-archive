#!/usr/bin/env bash
# Print the collector's response-byte budget for one capture run.
#
# Every byte the collector receives becomes a packet, and every packet of a run
# lands in ONE commit (scripts/commit-capture.sh), which refuses a base64 payload
# over MAX_PAYLOAD_BYTES. A request budget alone does not bound that payload:
# with a backlog to drain, 400 requests of large threads produced a ~110 MB
# capture that the commit step refused every hour, so nothing landed at all.
#
# The commit also carries the new version's full record index, which is about
# the size of the previous one plus growth. So the packet budget is whatever the
# ceiling leaves after base64 inflation (4/3), the index (plus 10% for growth),
# and fixed headroom for everything else in the commit: one response overshooting
# the budget (it is checked before a request, not during one), the .meta.json
# sidecars, the diff, the bundle, and the collector state file.
#
# If the index alone leaves less than the floor, this fails loudly: the archive
# has outgrown a single-commit capture, and that needs a decision, not a smaller
# number.
#
# Usage: scripts/byte-budget.sh
set -euo pipefail

cd "$(dirname "$0")/.."

COLLECT_BIN="${COLLECT_BIN:-./target/release/f916-collect}"
# Keep in step with the default in scripts/commit-capture.sh.
CEILING="${MAX_PAYLOAD_BYTES:-41943040}"
HEADROOM="${BUDGET_HEADROOM_BYTES:-4194304}"
FLOOR="${BUDGET_FLOOR_BYTES:-1048576}"
LATEST="artifacts/latest.json"

index_bytes=0
if [[ -f "$LATEST" ]]; then
  [[ -x "$COLLECT_BIN" ]] || { echo "byte-budget: '$COLLECT_BIN' not built" >&2; exit 1; }
  index="$("$COLLECT_BIN" json --file "$LATEST" --field index)"
  [[ -f "$index" ]] || { echo "byte-budget: latest index '$index' not found" >&2; exit 1; }
  index_bytes=$(wc -c <"$index")
fi

budget=$((CEILING * 3 / 4 - index_bytes * 11 / 10 - HEADROOM))

if ((budget < FLOOR)); then
  echo "byte-budget: a ${index_bytes}-byte index leaves ${budget} bytes under the" \
    "${CEILING}-byte commit ceiling (floor ${FLOOR}). The archive has outgrown" \
    "single-commit captures; see scripts/commit-capture.sh." >&2
  exit 1
fi

echo "byte-budget: index ${index_bytes} bytes -> packet budget ${budget} bytes" >&2
echo "$budget"
