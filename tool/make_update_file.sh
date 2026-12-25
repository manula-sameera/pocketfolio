#!/usr/bin/env bash
# Writes update.json, which the app reads to find its newest version. Usage: make_update_file.sh <version> <folder>
set -euo pipefail
version=$1
folder=$2
files='{}'
add() {
  local name="PocketFolio-$version-$2"
  files=$(jq --arg target "$1" --arg name "$name" --argjson bytes "$(stat -c %s "$folder/$name")" \
    --arg sha256 "$(sha256sum "$folder/$name" | cut -d ' ' -f 1)" \
    '.[$target] = {name: $name, bytes: $bytes, sha256: $sha256}' <<< "$files")
}
add android-arm64-v8a android-arm64-v8a.apk
add android-armeabi-v7a android-armeabi-v7a.apk
add windows-x64 windows-x64-setup.exe
jq --arg version "$version" '{version: $version, files: .}' <<< "$files" > "$folder/update.json"
