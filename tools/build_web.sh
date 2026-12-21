#!/bin/sh
# Build from the checkout with the SDK named in .flutter-version.
set -eu
cd "$(dirname "$0")/../apps/lisan"
mode=${1:-debug}
case "$mode" in debug|release) ;; *) exit 2 ;; esac
flutter pub get --enforce-lockfile
if [ "$mode" = debug ]; then
  python3 ../../tools/demo.py --check
fi
plugins=$(python3 -c 'import hashlib; print(hashlib.sha256(open("pubspec.lock","rb").read()).hexdigest())')
flutter build web "--$mode" --no-pub --no-web-resources-cdn "--dart-define=LISAN_LOCK=$plugins"
python3 ../../tools/offline.py
if [ "$mode" = debug ]; then
  python3 ../../tools/portable.py
fi
