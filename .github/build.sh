#!/usr/bin/env bash
# خطوات بناء «عالم الدول» في GitHub: ويندوز وأندرويد والآيفون. الملف .github/workflows/build.yml يشغّلها خطوة خطوة.
# The build steps of "World of Nations" on GitHub (one command per step of .github/workflows/build.yml):
#   project          unzip the newest *_Godot_Project.zip of the repository into game/ (sets PROJ, WON_VERSION, WON_FILEVER)
#   godot <t>...     Godot for Linux and the named export templates: windows | android | ios | web
#   import           the first import of the project (headless)
#   windows          out/World_of_Nations_<ver>_Windows.zip: one .exe with the game packed inside it
#   android          out/World_of_Nations_<ver>_Android.apk, signed with the player's own key (the same key every
#                    time, so the phone takes it as an update and keeps its worlds). The key comes from the
#                    repository's hidden Secrets WON_KEYSTORE_B64 (release.keystore in base64) and WON_KEY_PASSWORD
#                    (WON_KEY_ALIAS too if it is not "won"): that way a public repository never holds it. Without
#                    them, the project's android/ folder (fine in a private repository only); with neither, no APK.
#   xcode            out/xcode_project.tar.gz: the Xcode project of the iPhone/iPad app (made on Linux)
#   web              out/web/: the browser version (index.html and its files), put on the repository's GitHub Pages site
#                    by the workflow, so it plays from a link: https://<owner>.github.io/<repository>/
#   ipa              (on a Mac) out/World_of_Nations_<ver>_iOS.ipa from out/xcode_project.tar.gz, not signed:
#                    Sideloadly signs it with the player's Apple ID when it installs it
#   release <file>   put the file on the Releases page of this version (the first one makes the page)
# Outside GitHub (a test run): WON_GODOT=<godot binary> and WON_TEMPLATES=<folder with the templates> skip the
# downloads, WON_GODOT_BASE=<address> takes Godot from another place, and the settings go to ./.won_env.
# Written for bash 3.2 too (the bash of macOS).
set -euo pipefail

GODOT_VERSION="${GODOT_VERSION:-4.7.2}"
GODOT_BASE="${WON_GODOT_BASE:-https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable}"
ROOT="${GITHUB_WORKSPACE:-$PWD}"
OUT="$ROOT/out"
if [ -n "${GITHUB_ENV:-}" ]; then
  ENV_FILE="$GITHUB_ENV"
else
  ENV_FILE="$ROOT/.won_env"
  # shellcheck source=/dev/null
  if [ -f "$ENV_FILE" ]; then . "$ENV_FILE"; fi
fi

# a message for the person who opens the build page: Arabic first, then English
fail() {
  if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::error title=عالم الدول::$1 ($2)"; fi
  echo "ERROR: $1"
  echo "ERROR: $2"
  exit 1
}

say() {
  echo "$1"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$1" >> "$GITHUB_STEP_SUMMARY"; fi
}

setenv() {
  echo "$1=$2" >> "$ENV_FILE"
  export "$1=$2"
}

need_project() {
  if [ -z "${PROJ:-}" ] || [ ! -f "$PROJ/project.godot" ]; then
    fail "خطوة «مشروع اللعبة» ما اشتغلت قبل هذي" "run 'project' first"
  fi
}

need_godot() {
  if [ -z "${GODOT:-}" ] || [ ! -x "$GODOT" ]; then
    fail "خطوة Godot ما اشتغلت قبل هذي" "run 'godot' first"
  fi
}

fetch() {  # <address> <file>
  echo "download: $1"
  curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o "$2" "$1"
}

newest() {  # the line with the highest version numbers in it (0_0_13v after 0_0_9v)
  python3 -c 'import re, sys
a = [l.strip() for l in sys.stdin if l.strip()]
k = lambda p: [int(x) for x in re.findall(r"\d+", p)] or [0]
print(max(a, key=k) if a else "")'
}

cmd_project() {
  cd "$ROOT"
  local zip pg proj ver
  zip=$( (ls -1 ./*_Godot_Project.zip 2>/dev/null || true) | sed 's|^\./||' | newest)
  if [ -z "$zip" ]; then
    fail "ما لقيت ملف المشروع في المستودع. ارفع الملف World_of_Nations_..._Godot_Project.zip مثل ما هو (بدون فك ضغط) جنب المجلد .github" \
         "no *_Godot_Project.zip in the top folder of the repository"
  fi
  echo "project zip: $zip"
  rm -rf game
  mkdir -p game
  unzip -q "$zip" -d game
  pg=$(find game -maxdepth 3 -name project.godot | head -1)
  if [ -z "$pg" ]; then
    fail "الملف $zip ما فيه مشروع Godot (project.godot)" "no project.godot inside $zip"
  fi
  proj="$ROOT/$(dirname "$pg")"
  ver=$(sed -n 's/^const VERSION_TEXT := "\([^"]*\)".*/\1/p' "$proj/scripts/defs.gd" 2>/dev/null | head -1)
  if [ -z "$ver" ]; then
    ver=$(echo "$zip" | sed -n 's/^World_of_Nations_\(.*\)_Godot_Project\.zip$/\1/p' | tr _ .)
  fi
  if [ -z "$ver" ]; then ver="0.0.0v"; fi
  setenv PROJ "$proj"
  setenv WON_VERSION "$ver"
  setenv WON_FILEVER "$(echo "$ver" | tr . _)"
  echo "version: $ver"
}

cmd_godot() {
  local tpl dir names t n bin
  tpl="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${GODOT_VERSION}.stable"
  mkdir -p "$tpl"
  if [ -n "${WON_GODOT:-}" ]; then
    bin="$WON_GODOT"
  else
    dir="$ROOT/.godot_bin"
    mkdir -p "$dir"
    fetch "$GODOT_BASE/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip" "$dir/godot.zip"
    unzip -q -o "$dir/godot.zip" -d "$dir"
    rm -f "$dir/godot.zip"
    bin="$dir/Godot_v${GODOT_VERSION}-stable_linux.x86_64"
    chmod +x "$bin"
  fi
  names="templates/version.txt"
  for t in "$@"; do
    case "$t" in
      windows) names="$names templates/windows_release_x86_64.exe" ;;
      android) names="$names templates/android_release.apk" ;;
      ios) names="$names templates/ios.zip" ;;
      web) names="$names templates/web_nothreads_release.zip" ;;
      *) fail "قالب غير معروف: $t" "unknown template: $t" ;;
    esac
  done
  if [ -n "${WON_TEMPLATES:-}" ]; then
    for n in $names; do cp "$WON_TEMPLATES/$(basename "$n")" "$tpl/"; done
  else
    fetch "$GODOT_BASE/Godot_v${GODOT_VERSION}-stable_export_templates.tpz" "$ROOT/templates.tpz"
    # shellcheck disable=SC2086  # the names are separate words on purpose
    unzip -q -o -j "$ROOT/templates.tpz" $names -d "$tpl"
    rm -f "$ROOT/templates.tpz"
  fi
  ls -la "$tpl"
  setenv GODOT "$bin"
  "$bin" --headless --version
}

cmd_import() {
  need_project
  need_godot
  if ! "$GODOT" --headless --path "$PROJ" --import; then
    echo "import: a second try"
    "$GODOT" --headless --path "$PROJ" --import || true
  fi
  if [ ! -d "$PROJ/.godot/imported" ]; then
    fail "Godot ما قدر يستورد المشروع" "the import did not make .godot/imported"
  fi
}

run_export() {  # <preset> <export path> <file or folder that must exist afterwards>
  local log rc
  log="$OUT/export_$(echo "$1" | tr -c 'A-Za-z0-9\n' _).log"
  mkdir -p "$OUT" "$(dirname "$2")"
  set +e
  "$GODOT" --headless --path "$PROJ" --export-release "$1" "$2" > "$log" 2>&1
  rc=$?
  set -e
  grep -E "ERROR|WARNING" "$log" | head -40 || true
  if [ $rc -ne 0 ] || [ ! -e "$3" ]; then
    tail -80 "$log"
    fail "التصدير «$1» ما نجح، التفاصيل فوق" "export '$1' failed (exit $rc)"
  fi
}

cmd_windows() {
  need_project
  need_godot
  local dir="$OUT/windows" zip
  zip="$OUT/World_of_Nations_${WON_FILEVER}_Windows.zip"
  rm -rf "$dir" "$zip"
  run_export "Windows Desktop" "$dir/World_of_Nations.exe" "$dir/World_of_Nations.exe"
  (cd "$dir" && zip -q -9 -r "$zip" .)
  ls -la "$dir" "$zip"
  setenv WON_FILE "$zip"
  say "ويندوز: $(basename "$zip") (Windows)"
}

cmd_android() {
  need_project
  need_godot
  local ks note="$PROJ/android/KEY_AR.txt" alias pass sdk java cfg es apk signer
  if [ -n "${WON_KEYSTORE_B64:-}" ] && [ -n "${WON_KEY_PASSWORD:-}" ]; then
    # the key from the repository's Secrets: nobody sees it, even in a public repository
    ks="${RUNNER_TEMP:-$ROOT/.won_tmp}/won_release.keystore"
    mkdir -p "$(dirname "$ks")"
    if ! printf '%s' "$WON_KEYSTORE_B64" | tr -d ' \r\n' | base64 -d > "$ks" 2> /dev/null || [ ! -s "$ks" ]; then
      fail "القيمة WON_KEYSTORE_B64 في Secrets مو صحيحة. انسخ الملف WON_KEYSTORE_B64.txt كله من جديد" \
           "the secret WON_KEYSTORE_B64 is not valid base64"
    fi
    alias="${WON_KEY_ALIAS:-won}"
    pass="$WON_KEY_PASSWORD"
    echo "signing key: from the repository's Secrets"
  elif [ -f "$PROJ/android/release.keystore" ] && [ -f "$note" ]; then
    ks="$PROJ/android/release.keystore"
    alias=$(sed -n 's/^Alias:[[:space:]]*//p' "$note" | tr -d '\r' | head -1)
    pass=$(sed -n 's/^Password:[[:space:]]*//p' "$note" | tr -d '\r' | head -1)
    if [ -z "$alias" ] || [ -z "$pass" ]; then
      fail "الملف android/KEY_AR.txt ما فيه سطر Alias أو Password" "android/KEY_AR.txt has no Alias or Password line"
    fi
    echo "signing key: android/ folder of the project"
  else
    # no key anywhere: Windows and iPhone still build; the phone file waits for the key (no red mark for this)
    if [ -n "${GITHUB_ACTIONS:-}" ]; then
      echo "::notice title=أندرويد::ملف الجوال ما انبنى لأن مفتاح الجوال مو في Secrets. حطه مرة وحدة (WON_KEYSTORE_B64 وWON_KEY_PASSWORD) وأعد البناء (the Android build needs the signing key in the repository Secrets)"
    fi
    say "أندرويد: يحتاج مفتاح الجوال في Secrets (WON_KEYSTORE_B64 وWON_KEY_PASSWORD)، فما انبنى هالمرة"
    setenv WON_FILE ""
    return 0
  fi
  if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::add-mask::$pass"; fi

  # where the Android tools are (GitHub's Linux machines come with them)
  sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
  java="${JAVA_HOME_17_X64:-${JAVA_HOME:-}}"
  if [ ! -d "$sdk/build-tools" ]; then
    fail "ما لقيت أدوات أندرويد في $sdk" "no Android SDK build-tools in $sdk"
  fi
  cfg="${XDG_CONFIG_HOME:-$HOME/.config}/godot"
  es="$cfg/editor_settings-${GODOT_VERSION%.*}.tres"
  mkdir -p "$cfg"
  python3 - "$es" "$sdk" "$java" <<'PY'
import os, sys
path, sdk, java = sys.argv[1:4]
keys = {"export/android/android_sdk_path": sdk}
if java:
    keys["export/android/java_sdk_path"] = java
if os.path.exists(path):
    lines = open(path, encoding="utf-8").read().splitlines()
else:
    lines = ['[gd_resource type="EditorSettings" format=3]', "", "[resource]"]
lines = [l for l in lines if l.split(" = ")[0].strip() not in keys]
lines += ['%s = "%s"' % (k, v) for k, v in keys.items()]
open(path, "w", encoding="utf-8").write("\n".join(lines) + "\n")
PY
  echo "editor settings: $es"
  grep -n "export/android/" "$es" || true

  apk="$OUT/World_of_Nations_${WON_FILEVER}_Android.apk"
  rm -f "$apk"
  export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$ks"
  export GODOT_ANDROID_KEYSTORE_RELEASE_USER="$alias"
  export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$pass"
  run_export "Android" "$apk" "$apk"
  unset GODOT_ANDROID_KEYSTORE_RELEASE_PATH GODOT_ANDROID_KEYSTORE_RELEASE_USER GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD

  # shellcheck disable=SC2012  # the folders are version numbers
  signer="$(ls -d "$sdk"/build-tools/*/ | sort -V | tail -1)apksigner"
  echo "signature check: $signer"
  if ! "$signer" verify --print-certs "$apk" > "$OUT/apk_signature.txt" 2>&1; then
    cat "$OUT/apk_signature.txt"
    fail "ملف الجوال طلع بدون توقيع صحيح" "apksigner verify failed"
  fi
  grep -E "certificate (DN|SHA-256)" "$OUT/apk_signature.txt" || cat "$OUT/apk_signature.txt"
  ls -la "$apk"
  setenv WON_FILE "$apk"
  say "أندرويد: $(basename "$apk") (Android)"
}

cmd_xcode() {
  need_project
  need_godot
  local dir="$OUT/ios_project" tgz="$OUT/xcode_project.tar.gz"
  rm -rf "$dir" "$tgz"
  # the iOS preset makes the Xcode project only: the app itself is built on a Mac (step 'ipa')
  run_export "iOS" "$dir/WorldOfNations.ipa" "$dir/WorldOfNations.xcodeproj/project.pbxproj"
  if [ ! -f "$dir/WorldOfNations.pck" ]; then
    fail "مشروع Xcode طلع بدون ملف اللعبة (WorldOfNations.pck)" "the Xcode project has no WorldOfNations.pck"
  fi
  tar -C "$dir" -czf "$tgz" .
  rm -rf "$dir"
  ls -la "$tgz"
}

pages_url() {  # the address of this repository's GitHub Pages site
  local owner repo
  owner=$(echo "${GITHUB_REPOSITORY_OWNER:-${GITHUB_REPOSITORY%%/*}}" | tr '[:upper:]' '[:lower:]')
  repo="${GITHUB_REPOSITORY#*/}"
  echo "https://${owner}.github.io/${repo}/"
}

cmd_web() {
  need_project
  need_godot
  local dir="$OUT/web"
  rm -rf "$dir"
  # no threads in the page (the "nothreads" template): it needs no special server headers, so GitHub Pages can serve it
  run_export "Web" "$dir/index.html" "$dir/index.html"
  for f in index.js index.wasm index.pck; do
    if [ ! -s "$dir/$f" ]; then
      fail "نسخة المتصفح طلعت بدون الملف $f" "the web export has no $f"
    fi
  done
  ls -la "$dir"
  if [ -n "${GITHUB_REPOSITORY:-}" ]; then
    say "المتصفح: $(pages_url)"
  fi
}

cmd_ipa() {
  need_project
  local tgz="$OUT/xcode_project.tar.gz" dir="$OUT/ios_project" xc app ipa log="$OUT/xcodebuild.log"
  if [ "$(uname)" != "Darwin" ]; then
    fail "خطوة الآيفون تشتغل على جهاز ماك بس" "the 'ipa' step needs macOS"
  fi
  if [ ! -f "$tgz" ]; then
    fail "ما وصل مشروع Xcode من خطوة «آيفون: مشروع Xcode»" "out/xcode_project.tar.gz is missing"
  fi
  rm -rf "$dir"
  mkdir -p "$dir"
  tar -C "$dir" -xzf "$tgz"

  # the newest Xcode of this machine that is not a test version
  xc=$( (ls -d /Applications/Xcode*.app 2>/dev/null || true) | (grep -viE 'beta|release.?candidate|[_ ]rc[0-9]*' || true) | newest)
  if [ -n "$xc" ]; then
    echo "Xcode: $xc"
    sudo xcode-select -s "$xc/Contents/Developer" || true
  fi
  xcodebuild -version

  if ! (cd "$dir" && xcodebuild -project WorldOfNations.xcodeproj -scheme WorldOfNations -configuration Release \
        -sdk iphoneos -destination "generic/platform=iOS" -archivePath "$dir/WorldOfNations.xcarchive" archive \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" CODE_SIGN_ENTITLEMENTS="" \
        DEVELOPMENT_TEAM="" PROVISIONING_PROFILE_SPECIFIER="" > "$log" 2>&1); then
    grep -n "error:" "$log" | head -40 || true
    tail -150 "$log"
    fail "Xcode ما قدر يبني نسخة الآيفون، التفاصيل فوق" "xcodebuild archive failed"
  fi
  tail -15 "$log"
  app=$( (ls -d "$dir"/WorldOfNations.xcarchive/Products/Applications/*.app 2>/dev/null || true) | head -1)
  if [ -z "$app" ]; then
    fail "Xcode خلص بس ما طلع التطبيق (.app)" "no .app in the archive"
  fi
  rm -rf "$dir/Payload"
  mkdir -p "$dir/Payload"
  cp -R "$app" "$dir/Payload/"
  ipa="$OUT/World_of_Nations_${WON_FILEVER}_iOS.ipa"
  rm -f "$ipa"
  (cd "$dir" && zip -q -r -y "$ipa" Payload)
  ls -la "$ipa"
  setenv WON_FILE "$ipa"
  say "آيفون وآيباد: $(basename "$ipa") (iOS, install it with Sideloadly)"
}

release_notes() {
  cat <<EOF
عالم الدول ${WON_VERSION}

- ويندوز: World_of_Nations_${WON_FILEVER}_Windows.zip — فك الضغط وشغّل World_of_Nations.exe
- أندرويد: World_of_Nations_${WON_FILEVER}_Android.apk — حمّله من الجوال وثبّته (ينزل فوق النسخة القديمة وتبقى عوالمك)
- آيفون وآيباد: World_of_Nations_${WON_FILEVER}_iOS.ipa — حمّله على الكمبيوتر وثبّته ببرنامج Sideloadly
- المتصفح (بدون تثبيت، من الكمبيوتر أو الجوال): $(pages_url)

كل ملف ينضاف هنا أول ما يخلص، والآيفون آخر واحد. وملف أندرويد يحتاج مفتاح الجوال في Secrets المستودع.
EOF
}

cmd_release() {
  need_project
  local file="${1:-}" tag="$WON_VERSION" i=0 done_ok=0 notes
  if [ -z "$file" ] || [ ! -f "$file" ]; then
    fail "ما فيه ملف أرفعه لصفحة Releases" "no file to put on the release page: '$file'"
  fi
  if [ -z "${GITHUB_REPOSITORY:-}" ]; then
    echo "not on GitHub: no release page for $file"
    return 0
  fi
  notes=$(release_notes)
  while [ $i -lt 6 ]; do
    i=$((i + 1))
    if gh release view "$tag" --repo "$GITHUB_REPOSITORY" > /dev/null 2>&1; then
      if gh release upload "$tag" "$file" --clobber --repo "$GITHUB_REPOSITORY"; then done_ok=1; break; fi
    else
      # two builds can finish together: if the other one just made the page, the next round adds the file to it
      if gh release create "$tag" "$file" --repo "$GITHUB_REPOSITORY" --target "${GITHUB_SHA:-}" \
           --title "عالم الدول $tag" --notes "$notes"; then done_ok=1; break; fi
    fi
    sleep $((i * 5))
  done
  if [ $done_ok -ne 1 ]; then
    fail "ما قدرت أرفع $(basename "$file") لصفحة Releases. الملف موجود تحت «Artifacts» في صفحة هذا البناء" \
         "could not put $(basename "$file") on release $tag"
  fi
  say "صفحة Releases ← عالم الدول $tag ← $(basename "$file")"
}

step="${1:-}"
if [ -n "$step" ]; then shift; fi
case "$step" in
  project) cmd_project ;;
  godot) cmd_godot "$@" ;;
  import) cmd_import ;;
  windows) cmd_windows ;;
  android) cmd_android ;;
  xcode) cmd_xcode ;;
  web) cmd_web ;;
  ipa) cmd_ipa ;;
  release) cmd_release "$@" ;;
  *) echo "usage: build.sh project | godot <windows|android|ios|web>... | import | windows | android | xcode | web | ipa | release <file>"; exit 2 ;;
esac
