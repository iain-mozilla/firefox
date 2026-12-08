#!/bin/zsh
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.

# Makes a PWA app for a website from the PWA.app inside a prototype Firefox.
# Open it from Finder, the Dock or `open`. On its first launch, Firefox creates
# a Taskbar Tab for it.
#
# Usage: make-pwa.sh [options] <url>
#   --firefox PATH   A prototype Firefox app, such as a try build. The app goes
#                    in ~/Applications. Without this, the script uses the local
#                    build ($MOZ_OBJDIR, else asks mach) and puts the app next
#                    to it.
#   --name NAME      App name. Default: the manifest's name, or the page title.
#   --profile PATH   Profile that Firefox uses if the app has to start it.
#                    Default: artifacts/pwa-profile for the local build, else
#                    Firefox's default profile.
#   --no-profile     Let Firefox pick its default profile instead.
#   --no-icon        Keep the generic icon.
set -e
TOOLS="${0:A:h}"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

firefox=""
name=""
profile=""
profile_set=0
want_icon=1
url=""
while [ $# -gt 0 ]; do
  case "$1" in
    --firefox) firefox="${2:A}"; shift 2 ;;
    --name) name="$2"; shift 2 ;;
    --profile) profile="${2:A}"; profile_set=1; shift 2 ;;
    --no-profile) profile=""; profile_set=1; shift ;;
    --no-icon) want_icon=0; shift ;;
    -*) echo "Unknown option $1" >&2; exit 1 ;;
    *) url="$1"; shift ;;
  esac
done

if [ -z "$url" ]; then
  echo "Usage: $0 [--firefox PATH] [--name NAME] [--profile PATH | --no-profile] [--no-icon] <url>" >&2
  exit 1
fi
case "$url" in
  http://*|https://*) ;;
  *) echo "The URL must start with http:// or https://" >&2; exit 1 ;;
esac

if [ -n "$firefox" ]; then
  dest="$HOME/Applications"
else
  topsrcdir="${TOOLS:h:h:h:h:h}"
  if [ -n "$MOZ_OBJDIR" ]; then
    objdir="${MOZ_OBJDIR:A}"
  else
    objdir=$(cd "$topsrcdir" && ./mach environment --format json 2>/dev/null |
      python3 -I -c 'import json, sys; print(json.load(sys.stdin)["topobjdir"])') || true
  fi
  if [ -z "$objdir" ]; then
    echo "Couldn't find the object directory; set MOZ_OBJDIR or use --firefox." >&2
    exit 1
  fi
  dest="$objdir/dist"
  for candidate in "$dest"/*.app(N); do
    if [ -d "$candidate/Contents/MacOS/PWA.app" ]; then
      firefox="$candidate"
      break
    fi
  done
  if [ -z "$firefox" ]; then
    echo "No Firefox with PWA.app in $dest; run ./mach build first." >&2
    exit 1
  fi
  [ "$profile_set" = 1 ] || profile="$topsrcdir/artifacts/pwa-profile"
fi

template="$firefox/Contents/MacOS/PWA.app"
if [ ! -d "$template" ]; then
  echo "$firefox doesn't contain PWA.app, so it isn't a PWA prototype build." >&2
  exit 1
fi

# Downloaded files are untrusted, so they go in their own directory.
downloads=$(mktemp -d /tmp/make-pwa.XXXXXX)
trap 'rm -rf "$downloads"' EXIT

info=$(python3 -I "$TOOLS/fetch-app-info.py" "$url" "$downloads")
field() {
  python3 -I -c 'import json, sys; print(json.loads(sys.argv[1]).get(sys.argv[2]) or "")' "$info" "$1"
}
[ -n "$name" ] || name=$(field name)
start_url=$(field start_url)
icon_file=$(field icon)

host=$(python3 -I -c 'import sys, urllib.parse; print(urllib.parse.urlsplit(sys.argv[1]).hostname)' "$start_url")
bundle_id="org.mozilla.pwa.$host"
mkdir -p "$dest"
app="$dest/${name//[\/:]/-}.app"

if [ -e "$app" ]; then
  if ! plutil -extract MozPWAURL raw "$app/Contents/Info.plist" >/dev/null 2>&1; then
    echo "$app exists and isn't a PWA app, so it wasn't replaced." >&2
    exit 1
  fi
  rm -rf "$app"
fi
ditto "$template" "$app"
cp "$firefox/Contents/MacOS/libmozglue.dylib" "$app/Contents/MacOS/"
xattr -dr com.apple.quarantine "$app" 2>/dev/null || true

info_plist="$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$bundle_id" "$info_plist"
plutil -replace CFBundleName -string "$name" "$info_plist"
plutil -replace CFBundleDisplayName -string "$name" "$info_plist"
plutil -replace MozPWAURL -string "$start_url" "$info_plist"
plutil -replace MozFirefoxPath -string "$firefox" "$info_plist"
if [ -n "$profile" ]; then
  plutil -replace MozProfilePath -string "$profile" "$info_plist"
fi

icon_note="generic"
if [ "$want_icon" = 1 ] && [ -n "$icon_file" ]; then
  png="$downloads/icon.png"
  if sips -s format png "$icon_file" --out "$png" >/dev/null 2>&1 &&
     sips -Z 512 "$png" >/dev/null 2>&1 &&
     sips --padToHeightWidth 512 512 "$png" >/dev/null 2>&1 &&
     mkdir -p "$app/Contents/Resources" &&
     sips -s format icns "$png" --out "$app/Contents/Resources/AppIcon.icns" >/dev/null 2>&1; then
    plutil -replace CFBundleIconFile -string AppIcon "$info_plist"
    icon_note="from the site"
  else
    echo "Couldn't convert the site's icon, so the app keeps the generic one." >&2
  fi
fi

# Sign the whole bundle, so its Info.plist and icon are sealed too.
codesign --force --sign - "$app" >/dev/null 2>&1
"$LSREGISTER" -f "$app"

echo "Made $app"
echo "  Name:      $name"
echo "  Start URL: $start_url"
echo "  Bundle ID: $bundle_id"
echo "  Firefox:   $firefox"
echo "  Profile:   ${profile:-Firefox's default}"
echo "  Icon:      $icon_note"
echo "Open it with: open \"$app\""
