#!/bin/sh
# Download a QuestieDB release and export its merged Forever data. Run from the repository root:
#   sh tools/questie/fetch.sh v1.1.14     (default: the latest release)
# Unpacks to qdb/<tag>/ (ignored by git) and runs QuestieDB's own tools/export-forever.lua, which writes the four
# merged databases (raw data, then corrections, traces and authored fixes) to src/corrections/Forever/combined/.
# QuestieDB's tooling wants Lua 5.1, and LuaJIT cannot load the Forever NPC table (too many constants in one chunk),
# so it runs on Lua 5.4 or later with tools/questie/compat51.lua. Prints the directory on the last line.
set -eu
repo=Questie/QuestieDB
tag=${1:-}
if [ -z "$tag" ]; then
  tag=$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)
  [ -n "$tag" ] || { echo "fetch: could not read the latest release tag" >&2; exit 1; }
fi
lua_bin=${LUA54:-}
if [ -z "$lua_bin" ]; then
  for c in lua5.4 lua5.5 lua; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -e 'os.exit(_VERSION >= "Lua 5.4" and 0 or 1)' 2>/dev/null; then lua_bin=$c; break; fi
  done
fi
[ -n "$lua_bin" ] || { echo "fetch: needs Lua 5.4 or later (set LUA54)" >&2; exit 1; }
dir=qdb/$tag
if [ ! -f "$dir/src/corrections/Forever/combined/foreverQuestDB.lua" ]; then
  mkdir -p qdb
  tmp=$(mktemp -d "qdb/.fetch.XXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  echo "fetch: downloading QuestieDB $tag" >&2
  curl -fsSL "https://codeload.github.com/$repo/tar.gz/refs/tags/$tag" | tar xz -C "$tmp" --strip-components=1
  root=$(pwd)
  (cd "$tmp" && "$lua_bin" -e "dofile('$root/tools/questie/compat51.lua')" tools/export-forever.lua --include-authored >&2)
  rm -rf "$dir"
  mv "$tmp" "$dir"
  trap - EXIT
fi
echo "$dir"
