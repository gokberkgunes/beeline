#!/usr/bin/env bash
# Build the local starter plans without touching the working tree or older ZIPs.
set -euo pipefail
cd "$(dirname "$0")"
command -v node >/dev/null || { echo "Install Node.js and try again." >&2; exit 1; }
command -v zip >/dev/null || { echo "Install zip and try again." >&2; exit 1; }
# package.sh resets its dist directory and regenerates News.lua. Isolate both.
work=$(mktemp -d "${TMPDIR:-/tmp}/beeline-build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/tools"
cp -R addon LICENSE LICENSES NOTICE CHANGELOG.md "$work/"
cp tools/{package.sh,gen-news.js,bundle-plans.js} "$work/tools/"
plans=("$work"/addon/Beeline_Starter_*/Plan.lua)
if (( ${#plans[@]} != 56 )); then
  echo "Expected 56 starter plans. Check that the addon folder was copied completely." >&2
  exit 1
fi
version="dev-$(date +%Y%m%d-%H%M%S)"
bash "$work/tools/package.sh" "$version"
mkdir -p dist
file="dist/Beeline-$version.zip"
mv "$work/$file" "$file"
echo "Ready to install: $PWD/$file"
