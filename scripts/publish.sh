#!/usr/bin/env bash
# Fernweh im eigenen F-Droid-Repo veröffentlichen.
#
# Ablauf:
#   1. Metadaten frisch aus dem App-Repo ziehen (einzige Pflegequelle:
#      docs/store/fdroid/*.yml + fastlane/metadata/android/<locale>/)
#   2. Release-APK von GitHub holen (Version steht in der yml)
#   3. config.yml aus Template + lokalen Secrets generieren
#   4. fdroid update  ->  repo/ (Index signiert mit dem Repo-Key)
#
# Danach: git add repo && git commit && git push
#         -> Cloudflare Pages (Git-Integration, Output "repo") deployed automatisch.
#
# Voraussetzungen: fdroidserver (fdroid), gh (angemeldet), curl, Android SDK.
# Secrets liegen NICHT in diesem Repo, sondern unter
#   $FERNWEH_FDROID_SECRETS (Default: ~/.fernweh-fdroid)
#     repo.jks   Repo-Signing-Keystore
#     repo.pass  Passwort (hex)
# extern sichern! Verlust = Index-Signatur wechselt, Nutzer müssen das Repo neu hinzufügen.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SECRETS="${FERNWEH_FDROID_SECRETS:-$HOME/.fernweh-fdroid}"
APP_REPO="${FERNWEH_APP_REPO:-susertux/fernweh}"
APP_BRANCH="${FERNWEH_APP_BRANCH:-main}"
PKG="dev.susertux.fernweh"

cd "$ROOT"

# repo/ ist nur lokaler Arbeitsstand; die committed Wahrheit liegt in public/repo/
# (Pages-Output). Alte APKs von dort übernehmen, damit sie im Index bleiben.
if [ -d public/repo ]; then
  mkdir -p repo
  cp -rn public/repo/. repo/ 2>/dev/null || true
fi

for cmd in fdroid gh curl; do
  command -v "$cmd" >/dev/null || { echo "FEHLT: $cmd"; exit 1; }
done
[ -f "$SECRETS/repo.jks" ] && [ -f "$SECRETS/repo.pass" ] || {
  echo "FEHLT: Repo-Keystore unter $SECRETS (repo.jks + repo.pass)"; exit 1; }

# Datei aus dem App-Repo holen (roh, auch für Binärdateien > 1 MB)
fetch() { # fetch <pfad-im-app-repo> <ziel>
  mkdir -p "$(dirname "$2")"
  gh api -H "Accept: application/vnd.github.raw" \
    "repos/$APP_REPO/contents/$1?ref=$APP_BRANCH" > "$2"
}

echo "== 1/5 Metadaten aus $APP_REPO@$APP_BRANCH ziehen"
fetch "docs/store/fdroid/$PKG.yml" "metadata/$PKG.yml"

for LOC in de-DE en-US; do
  SRC="fastlane/metadata/android/$LOC"
  DST="metadata/$PKG/$LOC"
  fetch "$SRC/title.txt" "$DST/title.txt"
  fetch "$SRC/short_description.txt" "$DST/summary.txt"
  fetch "$SRC/full_description.txt" "$DST/description.txt"
  fetch "$SRC/images/icon.png" "$DST/images/icon.png"
  fetch "$SRC/images/featureGraphic.png" "$DST/images/featureGraphic.png"
  gh api "repos/$APP_REPO/contents/$SRC/images/phoneScreenshots?ref=$APP_BRANCH" \
    --jq '.[].name' | while read -r f; do
      fetch "$SRC/images/phoneScreenshots/$f" "$DST/images/phoneScreenshots/$f"
    done
done
cp "metadata/$PKG/en-US/images/icon.png" repo-icon.png

# Kategorien-Definitionen von fdroiddata (u. a. Kategorie "Timer") inkl. Icon-PNGs,
# die die aktuelle categories.yml referenziert
mkdir -p config
curl -fsSL "https://gitlab.com/fdroid/fdroiddata/-/raw/master/config/categories.yml" \
  -o config/categories.yml
grep -oE 'icon: [^ ]+\.png' config/categories.yml | awk '{print $2}' | sort -u | while read -r icon; do
  curl -fsSL "https://gitlab.com/fdroid/fdroiddata/-/raw/master/config/$icon" -o "config/$icon"
done

echo "== 2/5 Release-APK holen"
VERSION=$(grep -E '^CurrentVersion:' "metadata/$PKG.yml" | head -1 | awk '{print $2}' | tr -d "\"'")
VC=$(grep -E '^CurrentVersionCode:' "metadata/$PKG.yml" | head -1 | awk '{print $2}' | tr -d "\"'")
[ -n "$VERSION" ] && [ -n "$VC" ] || { echo "FEHLT: CurrentVersion/Code in der yml"; exit 1; }
APK="repo/${PKG}_${VC}.apk"
if [ ! -f "$APK" ]; then
  mkdir -p repo
  curl -fsSL "https://github.com/$APP_REPO/releases/download/v${VERSION}/app-release.apk" -o "$APK"
fi
echo "   $PKG $VERSION (versionCode $VC) -> $APK"

echo "== 3/5 config.yml generieren"
SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Android/Sdk}}"
if [ ! -d "$SDK" ] && [ -f "$ROOT/../fernweh/local.properties" ]; then
  SDK=$(grep -m1 '^sdk.dir' "$ROOT/../fernweh/local.properties" | cut -d= -f2)
fi
[ -d "$SDK" ] || { echo "FEHLT: Android SDK nicht gefunden (ANDROID_SDK_ROOT setzen)"; exit 1; }
PASS=$(cat "$SECRETS/repo.pass")
sed -e "s|__SDK_PATH__|$SDK|" \
    -e "s|__KEYSTORE__|$SECRETS/repo.jks|" \
    -e "s|__KEYSTORE_PASS__|$PASS|" \
    -e "s|__KEY_PASS__|$PASS|" \
    config.yml.template > config.yml
chmod 600 config.yml

echo "== 4/5 fdroid update (Index bauen + signieren)"
fdroid update

# Diagnose-Status enthält lokale Metadaten und wird nicht veröffentlicht.
rm -rf repo/status

echo "== 4b/5 Nach public/repo/ spiegeln (Pages-Output)"
# Repo-Icon an den Pfad kopieren, den der Index referenziert (repo-icon.png)
[ -f repo/icons/repo-icon.png ] && cp repo/icons/repo-icon.png repo/repo-icon.png
mkdir -p public
rm -rf public/repo
cp -r repo public/repo

echo "== 5/5 Fertig: $PKG $VERSION ($VC) im Index"
echo "Nächste Schritte:"
echo "  git add public && git commit -m \"repo: $PKG $VERSION ($VC)\" && git push"
echo "  (Cloudflare Pages deployed bei Push automatisch, sobald das Projekt verbunden ist)"
