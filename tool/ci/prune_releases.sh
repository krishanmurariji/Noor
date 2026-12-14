#!/usr/bin/env bash
# Deletes old releases so the Releases page stays short. Keeps:
#   - the newest $KEEP_BUILDS Android builds (build-<n>)
#   - the newest $KEEP_STABLE stable, signed master builds, wherever they
#     are, so the app's updater (lib/services/updater.dart) always has one
#   - the newest $KEEP_WINDOWS Windows releases (windows-<n>)
#   - everything else (v* versions, ios-*, drafts): never touched
# Tags stay (they are tiny). DRY_RUN=1 only prints what it would delete.
# Needs: gh (GH_TOKEN with contents: write), jq. REPO=owner/name.
set -euo pipefail
KEEP_BUILDS="${KEEP_BUILDS:-10}"
KEEP_STABLE="${KEEP_STABLE:-3}"
KEEP_WINDOWS="${KEEP_WINDOWS:-3}"
: "${REPO:?set REPO=owner/name}"

all=$(gh api --paginate "repos/$REPO/releases?per_page=100" --jq '.[]' | jq -s .)

delete=$(jq -r --argjson kb "$KEEP_BUILDS" --argjson ks "$KEEP_STABLE" \
  --argjson kw "$KEEP_WINDOWS" '
  def num(p): .tag_name | ltrimstr(p) | tonumber? // null;
  [ .[] | select(.draft | not) ] as $r
  | ($r | map(select(.tag_name | test("^build-[0-9]+$")))
        | sort_by(num("build-")) | reverse) as $b
  | ($b[:$kb] | map(.id)) as $newest
  | ($b | map(select((.body // "") | (test("Channel: stable") or test("from `master`"))
                 and test("Signed with the Noor release key")))
        | .[:$ks] | map(.id)) as $stable
  | ($r | map(select(.tag_name | test("^windows-[0-9]+$")))
        | sort_by(num("windows-")) | reverse | .[$kw:]) as $oldwin
  | ($b | map(select(.id as $i | ($newest + $stable | index($i)) | not))) as $oldb
  | ($oldb + $oldwin)[] | "\(.id)\t\(.tag_name)"' <<<"$all")

[ -z "$delete" ] && { echo "Nothing to delete."; exit 0; }
echo "Deleting $(wc -l <<<"$delete") old releases:"
while IFS=$'\t' read -r id tag; do
  if [ "${DRY_RUN:-}" = 1 ]; then echo "  would delete $tag"; continue; fi
  # A release that cannot be deleted (immutable releases) never fails the build.
  gh api -X DELETE "repos/$REPO/releases/$id" >/dev/null \
    && echo "  deleted $tag" || echo "  could not delete $tag (kept)"
done <<<"$delete"
