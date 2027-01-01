#!/usr/bin/env bash
# Captures the screens of the App Store campaign from the running app.
#
#   tool/store_shots.sh iphone              build the app, capture every scene
#   tool/store_shots.sh ipad                the same on an iPad
#   tool/store_shots.sh iphone home report  capture only these scenes
#   SKIP_BUILD=1 tool/store_shots.sh iphone use the last build
#
# The app walks through itself (tool/store_shots.dart) and asks this script for
# a picture at each stop. The pictures go to marketing/raw/<device>.
set -euo pipefail
cd "$(dirname "$0")/.."

readonly SHARED=/tmp/parkiwell-shots
readonly DAY=2026-12-30
readonly START=09:41:00
readonly APP=build/ios/iphonesimulator/Runner.app
readonly PYTHON=${PYTHON:-python3}

fail() { echo "store_shots: $1" >&2; exit 1; }

"$PYTHON" -c 'import PIL' 2>/dev/null ||
  fail 'install the packages in marketing/campaign/requirements.txt, and set PYTHON to that interpreter'
case ${1:-} in
  iphone) model='iPhone 17 Pro Max' size=1320,2868 ;;
  ipad) model='iPad Pro 13-inch (M5)' size=2064,2752 ;;
  *) fail 'name a device: iphone or ipad' ;;
esac
readonly NAME=parkiwell-store-$1 OUT=marketing/raw/$1
shift
mkdir -p "$SHARED" "$OUT"
[[ $# -gt 0 ]] && scenes=("$@") || scenes=(home health practice session report profile)

[[ -n ${SKIP_BUILD:-} ]] ||
  flutter build ios --simulator --debug -t tool/store_shots.dart
[[ -d $APP ]] || fail "there is no build at $APP"
xcrun --sdk iphonesimulator clang -target arm64-apple-ios16.0-simulator \
  -dynamiclib -o "$SHARED/clock_shift.dylib" tool/clock_shift.c

[[ $(xcrun simctl list devices booted) != *Booted* ]] ||
  fail 'shut down the running simulator first'
device=$(xcrun simctl list devices available |
  sed -n "s/^ *$NAME (\([0-9A-F-]*\)).*/\1/p" | head -1)
is_new=
[[ -n $device ]] || { is_new=1; device=$(xcrun simctl create "$NAME" "$model"); }
trap 'xcrun simctl shutdown "$device" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" >/dev/null
# iOS greets a new device with notifications during its first two minutes.
[[ -z $is_new ]] || { echo 'Waiting for the new simulator to settle.'; sleep 120; }
xcrun simctl status_bar "$device" override --time 9:41 \
  --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --operatorName '' \
  --batteryState discharging --batteryLevel 100
BUNDLE=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")
readonly BUNDLE

# Takes a picture. The simulator draws the Dynamic Island into some pictures and
# not into others, so this repeats until the top of the screen is clear.
snap() {
  local file=$SHARED/$1.png
  for _ in $(seq 15); do
    xcrun simctl io "$device" screenshot --type=png --mask=ignored "$file" 2>/dev/null ||
      fail "the simulator did not take the picture $1"
    "$PYTHON" - "$file" "$size" <<'PY' && { mv "$file" "$OUT/$1.png"; return 0; }
import sys
from PIL import Image
picture = Image.open(sys.argv[1]).convert("RGB")
width, height = map(int, sys.argv[2].split(","))
if picture.size != (width, height):
    sys.exit(f"{sys.argv[1]} has the size {picture.size}")
island = [(width // 2 + x, 97) for x in (-100, 0, 100)]
sys.exit(all(picture.getpixel(point) == (0, 0, 0) for point in island))
PY
  done
  fail "$1 has the wrong size or always shows the Dynamic Island"
}

for scene in "${scenes[@]}"; do
  echo "== $scene"
  rm -f "$SHARED/ask" "$SHARED/ask.part"
  echo "$scene" >"$SHARED/scene"
  xcrun simctl ui "$device" appearance light
  xcrun simctl ui "$device" increase_contrast disabled
  xcrun simctl ui "$device" content_size large
  # A fresh install gives every scene the same records and the same minute.
  xcrun simctl uninstall "$device" "$BUNDLE" 2>/dev/null || true
  xcrun simctl install "$device" "$APP"
  SIMCTL_CHILD_DYLD_INSERT_LIBRARIES="$SHARED/clock_shift.dylib" \
    SIMCTL_CHILD_SHOT_EPOCH=$(date -j -f '%Y-%m-%d %H:%M:%S' "$DAY $START" +%s) \
    xcrun simctl launch "$device" "$BUNDLE" \
    -AppleLanguages '(en)' -AppleLocale en_US >/dev/null
  end=$((SECONDS + 180))
  while :; do
    ((SECONDS < end)) || fail "$scene took longer than 3 minutes"
    if [[ -f $SHARED/ask ]]; then
      read -r verb first rest <"$SHARED/ask" || true
      case $verb in
        shot) snap "$first"; echo "   $first" ;;
        ui) xcrun simctl ui "$device" "$first" "$rest" ;;
        done) rm "$SHARED/ask"; break ;;
        *) fail "$verb $first $rest" ;;
      esac
      rm "$SHARED/ask"
    fi
    sleep 0.05
  done
  xcrun simctl terminate "$device" "$BUNDLE" || true
done
echo "The screens are in $OUT."
