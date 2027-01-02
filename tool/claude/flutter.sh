#!/usr/bin/env bash
# Puts the Flutter version Noor is built with into a Claude Code cloud
# session, then fetches the packages. Only for the cloud: on your own
# computer install Flutter the usual way.
set -euo pipefail

version=3.47.9 # the same as in .github/workflows
place=/opt/flutter

if [ "${CLAUDE_CODE_REMOTE:-}" != "true" ]; then
  echo "This script is for cloud sessions. Here, install Flutter $version yourself."
  exit 1
fi

if ! "$place/bin/flutter" --version 2>/dev/null | grep -q "Flutter $version "; then
  rm -rf "$place"
  git clone --quiet --depth 1 --branch "$version" \
    https://github.com/flutter/flutter.git "$place"
fi
git config --global --add safe.directory "$place"
ln -sf "$place/bin/flutter" "$place/bin/dart" /usr/local/bin/

flutter config --no-analytics >/dev/null
cd "$(dirname "$0")/../.."
flutter pub get
flutter --version
