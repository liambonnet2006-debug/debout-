#!/usr/bin/env bash
# Gestion de version (Config/Version.xcconfig).
#   tools/bump_version.sh patch|minor|major   → 1.2.3 → 1.2.4 | 1.3.0 | 2.0.0 (build remis à 1)
#   tools/bump_version.sh build [N]            → numéro de build +1 (ou = N)
#   tools/bump_version.sh show
set -euo pipefail
f="$(cd "$(dirname "$0")/.." && pwd)/Config/Version.xcconfig"
ver=$(sed -n 's/^MARKETING_VERSION = //p' "$f"); build=$(sed -n 's/^CURRENT_PROJECT_VERSION = //p' "$f")
IFS=. read -r ma mi pa <<<"$ver"
case "${1:-show}" in
  major) ma=$((ma + 1)); mi=0; pa=0; build=1 ;;
  minor) mi=$((mi + 1)); pa=0; build=1 ;;
  patch) pa=$((pa + 1)); build=1 ;;
  build) build="${2:-$((build + 1))}" ;;
  show) echo "$ver ($build)"; exit 0 ;;
  *) echo "usage: $0 patch|minor|major|build [N]|show" >&2; exit 2 ;;
esac
sed -i.bak -e "s/^MARKETING_VERSION = .*/MARKETING_VERSION = $ma.$mi.$pa/" -e "s/^CURRENT_PROJECT_VERSION = .*/CURRENT_PROJECT_VERSION = $build/" "$f" && rm -f "$f.bak"
echo "$ma.$mi.$pa ($build)"
