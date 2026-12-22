#!/bin/sh
# Builds the student download, dist/MUS109-Mix-Diagrams-<version>.zip, from the last
# commit. It packs the script's .lua files, the dynamic contour's JSFX, the README,
# LICENSE, CHANGELOG, guides and demo project. Tests, tools and beads files are left out. ReaImGui (and its imgui.lua shim)
# is not bundled: docs/INSTALL.md installs it with ReaPack or tells where to get it.
set -eu

cd "$(dirname "$0")/.."

version=$(sed -n "s/^local VERSION = '\(.*\)'.*/\1/p" MUS109_Mix_Diagrams.lua)
[ -n "$version" ] || { echo "No VERSION found in MUS109_Mix_Diagrams.lua" >&2; exit 1; }

if [ -n "$(git status --porcelain)" ]; then
  echo "Warning: uncommitted changes are NOT in the ZIP (it is built from HEAD)." >&2
fi

mkdir -p dist
zip="dist/MUS109-Mix-Diagrams-$version.zip"
rm -f "$zip"
git archive --format=zip --prefix="MUS109 Mix Diagrams/" -o "$zip" HEAD -- \
  ':(glob)*.lua' ':(glob)*.jsfx' README.md LICENSE CHANGELOG.md docs 'demo/Fire demo.rpp'

echo "Built $zip"
unzip -l "$zip"
