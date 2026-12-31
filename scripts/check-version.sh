#!/bin/bash
# check-version — the plugin, the program, the README and the CHANGELOG name the same version.
#
# The launcher of the plugin downloads the release of its own version, so a plugin that names a version of its own
# cannot start. The marketplace takes this plugin at a release tag, which is why a change under plugin/ does not have
# to raise the version by itself, as it does for the tools whose marketplace entry follows main.
#
# Usage: scripts/check-version.sh        (from anywhere in the repo)

set -u

cd "$(dirname "$0")/.." || exit 2

plugin="$(/usr/bin/python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' plugin/.claude-plugin/plugin.json)"
program="$(sed -nE 's/^package let cheVPNVersion = "([0-9]+\.[0-9]+\.[0-9]+)"$/\1/p' Sources/Version/Version.swift)"
readme="$(sed -nE 's/^目前的版本是 \*\*([0-9]+\.[0-9]+\.[0-9]+)\*\*.*/\1/p' README.md)"
changelog="$(sed -nE 's/^## ([0-9]+\.[0-9]+\.[0-9]+)（.*/\1/p' CHANGELOG.md | sed -n 1p)"

printf 'plugin %s, program %s, README %s, CHANGELOG %s\n' "$plugin" "$program" "$readme" "$changelog"
if [ -z "$plugin" ] || [ "$plugin" != "$program" ] || [ "$plugin" != "$readme" ] || [ "$plugin" != "$changelog" ]; then
  echo "the four versions must be there and be the same" >&2
  exit 1
fi
