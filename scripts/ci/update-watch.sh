#!/usr/bin/env bash
# Fail when image updates have silently stopped (0014). GitHub emails the owner about a failed scheduled run.
# Two independent checks: Renovate's dashboard issue exists, and no internet-facing pin trails an upstream release
# that has been out for more than MAX_AGE_DAYS. Needs gh, jq and GH_TOKEN.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."
cutoff="$(date -u -d "${MAX_AGE_DAYS:-10} days ago" +%Y-%m-%dT%H:%M:%SZ)"
failed=0
problem() { echo "::error::$1"; failed=1; }

dashboards="$(gh api "repos/${GITHUB_REPOSITORY}/issues?state=open&creator=renovate%5Bbot%5D" --jq 'length')"
[[ "$dashboards" -gt 0 ]] || problem "Renovate has no open dashboard issue: it is not running, or is in silent mode"

# module file | image | upstream repository
while IFS='|' read -r module image upstream; do
  pin="$(sed -nE "s#^ *image: .*${image}:v?([0-9][0-9.]*)@.*#\1#p" "$module")"
  [[ -n "$pin" ]] || { problem "$module: no version pin found for $image"; continue; }
  releases="$(gh api "repos/$upstream/releases?per_page=50" |
    jq -r --arg cutoff "$cutoff" '.[] | select((.draft or .prerelease | not) and .published_at < $cutoff) | .tag_name')"
  newest="$(sed -E 's#^(version/)?v?##' <<<"$releases" | grep -E '^[0-9]+(\.[0-9]+)+$' | sort -V | tail -n 1)"
  if [[ -n "$newest" && "$newest" != "$pin" && "$(printf '%s\n' "$pin" "$newest" | sort -V | tail -n 1)" == "$newest" ]]; then
    problem "$image $pin trails $newest, released more than ${MAX_AGE_DAYS:-10} days ago"
  else
    echo "ok: $image $pin"
  fi
done <<'IMAGES'
modules/edge/traefik.compose.yml|traefik|traefik/traefik
modules/edge/cloudflared.compose.yml|cloudflared|cloudflare/cloudflared
modules/app/authentik-server.compose.yml|goauthentik/server|goauthentik/authentik
modules/app/navidrome.compose.yml|navidrome|navidrome/navidrome
IMAGES
exit "$failed"
