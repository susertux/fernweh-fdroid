#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 susertux
#
# Fernweh im eigenen F-Droid-Repo BAUEN (Build + manuelle Promotion).
#
# WICHTIG: Dieses Skript veraendert public/repo/ NICHT. Es baut und prueft ausschliesslich
# das lokale, gitignorierte repo/. Die Promotion nach public/repo/ erfolgt manuell
# (siehe README) — erst nach gruenem Release und gesonderter exakter Freigabe.
#
# Ablauf:
#   0.  public/repo muss als Verzeichnis vorhanden sein (sonst Exit vor dem Build).
#   0a. Legal-Preflight VOR Netzwerk: Fail-closed gegen Symlinks/Nicht-Regular-Dateien
#       (public/repo, assets, licenses, LICENSE, NOTICE), Root-LICENSE/-NOTICE nichtleer,
#       Manifest vorhanden + sha256sum -c + exakte Inventur (auch nicht aufgeführte
#       Dateien wie licenses/unlisted.txt oder licenses/sub/manifest.sha256 brechen ab).
#   0b. Anfangsbestand: nur das lokale repo/ neu aus public/repo/ aufbauen (cp -a, set -e),
#       danach repo/ auf Nicht-Regular-Dateien prüfen.
#   1.  Metadaten frisch aus dem App-Repo ziehen (Netzwerk)
#   2.  Release-APK von GitHub holen (Netzwerk); VC nur als ^[0-9]+$ validiert
#   3.  config.yml aus Template + lokalen Secrets generieren
#   4.  fdroid update  ->  repo/ (Index signiert mit dem Repo-Key)
#       Vor eigenen Schreibzugriffen (4a/4b): repo/ und Quellen auf Nicht-Regular-Dateien prüfen.
#   4a. Eigene index.html/index.css aus assets/ nach repo/ installieren
#       (cp --remove-destination, Hash-Prüfung)
#   4b. Legal-Dateien nach repo/ spiegeln (repo/licenses leeren, LICENSE/NOTICE mit
#       cp --remove-destination kopieren)
#   4c. Finale Prüfung im lokalen repo/: Legal-Inventur + Manifest + eigene Index-Hashes
#   5.  Fertig: lokales repo/ geprüft, public/repo unverändert, manuelle Promotion nötig
#
# Voraussetzungen: fdroidserver (fdroid), gh (angemeldet), curl, Android SDK.
# Secrets unter $FERNWEH_FDROID_SECRETS (Default: ~/.fernweh-fdroid): repo.jks, repo.pass.
#
# Pflicht-Legaldateien (zentral gepflegt): LICENSE, NOTICE, licenses/manifest.sha256
# (+ licenses/<datei>). Das Manifest enthält relative Pfade und nicht sich selbst.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SECRETS="${FERNWEH_FDROID_SECRETS:-$HOME/.fernweh-fdroid}"
APP_REPO="${FERNWEH_APP_REPO:-susertux/fernweh}"
APP_BRANCH="${FERNWEH_APP_BRANCH:-main}"
PKG="dev.susertux.fernweh"

cd "$ROOT"

# Fail-closed: bricht ab (return 1), wenn unter $1 etwas liegt, das weder Verzeichnis
# noch reguläre Datei ist (Symlink, FIFO, Socket, Device, ...). Existiert $1 nicht,
# wird hier nichts geprüft (Existenz wird andernorts geprüft).
check_no_special() {
  local path="$1" bad
  { [ -e "$path" ] || [ -L "$path" ]; } || return 0
  # find-Status EXPLIZIT prüfen (kein 2>/dev/null, stderr bleibt sichtbar): ein
  # find-Fehler darf nicht als "leer" und damit fail-open enden. Erst danach bad prüfen.
  if ! bad=$(find "$path" ! -type d ! -type f -print -quit); then
    echo "FEHLER: find auf '$path' fehlgeschlagen - fail-closed Abbruch" >&2
    return 1
  fi
  if [ -n "$bad" ]; then
    echo "FEHLER: '$path' enthält nicht-reguläre Einträge (Symlink/FIFO/...): $bad" >&2
    return 1
  fi
  return 0
}

# Prüft in Verzeichnis $1: keine Nicht-Regular-Dateien in licenses/, LICENSE, NOTICE;
# Manifest-Integrität (sha256sum -c) und exakte Legal-Inventur.
check_legal() {
  local dir="$1" out
  check_no_special "$dir/licenses" || return 1
  check_no_special "$dir/LICENSE" || return 1
  check_no_special "$dir/NOTICE" || return 1
  if ! out=$( cd "$dir" && sha256sum -c licenses/manifest.sha256 2>&1 ); then
    echo "FEHLER: Manifest-Prüfung fehlgeschlagen in '$dir':" >&2
    printf '%s\n' "$out" | grep -E 'FAILED|WARNING|No such file' >&2 || printf '%s\n' "$out" >&2
    return 1
  fi
  local m_list a_list
  # Command-Substitutionen EXPLIZIT absichern (if !), damit sed/find/sort-Fehler auch in
  # ||-Kontexten nicht fail-open werden (pipefail ist via "set -euo pipefail" aktiv).
  if ! m_list=$(sed -E 's/^[0-9a-f]{64} [ *]//' "$dir/licenses/manifest.sha256" | sort); then
    echo "FEHLER: Manifest-Pfade in '$dir' nicht lesbar (sed/sort) - fail-closed Abbruch" >&2
    return 1
  fi
  # Inventur: alle Nicht-Verzeichnisse außer dem WURZEL-Manifest. Nicht-reguläre
  # Dateien (Symlinks/FIFOs) erscheinen so ebenfalls und fallen als nicht aufgeführt auf;
  # licenses/sub/manifest.sha256 wird NICHT ausgenommen und damit als nicht aufgeführt erkannt.
  if ! a_list=$( cd "$dir" && {
    for f in LICENSE NOTICE; do { [ -e "$f" ] || [ -L "$f" ]; } && printf '%s\n' "$f"; done
    find licenses ! -type d ! -path 'licenses/manifest.sha256'
  } | sort ); then
    echo "FEHLER: Legal-Inventur in '$dir' nicht ermittelbar (find/sort) - fail-closed Abbruch" >&2
    return 1
  fi
  if [ "$m_list" != "$a_list" ]; then
    echo "FEHLER: Legal-Inventur in '$dir' weicht vom Manifest ab (< Manifest, > tatsächlich):" >&2
    diff <(printf '%s\n' "$m_list") <(printf '%s\n' "$a_list") >&2 || true
    return 1
  fi
  return 0
}

echo "== 0/5 Voraussetzungen"
[ -d public/repo ] || { echo "FEHLER: public/repo fehlt als Verzeichnis - Abbruch vor dem Build" >&2; exit 1; }

echo "== 0a/5 Legal-Preflight (vor Netzwerk, fail-closed gegen Symlinks)"
# Vor dem initialen cp: public/repo und assets auf Nicht-Regular-Dateien prüfen.
check_no_special public/repo || exit 1
check_no_special assets || exit 1
[ -s LICENSE ] || { echo "FEHLER: Root-LICENSE fehlt oder ist leer" >&2; exit 1; }
[ -s NOTICE ] || { echo "FEHLER: Root-NOTICE fehlt oder ist leer" >&2; exit 1; }
[ -s licenses/manifest.sha256 ] || { echo "FEHLER: licenses/manifest.sha256 fehlt oder ist leer" >&2; exit 1; }
check_legal "$ROOT"   # prüft auch licenses/, LICENSE, NOTICE auf Nicht-Regular-Dateien
echo "   Legal-Preflight OK (Manifest + exakte Inventur + keine Symlinks)"

echo "== 0b/5 Bereinigung lokaler Arbeitsstände & Anfangsbestand"
# Nur lokale, gitignorierte Arbeitsstände bereinigen, damit Symlinks aus früheren
# Läufen keine fetch-/sed-/cp-Ziele umleiten können. public/repo und die geprüften
# Quellen bleiben unangetastet; config.yml.template bleibt erhalten.
rm -rf repo metadata config
rm -f config.yml repo-icon.png
mkdir -p repo
cp -a public/repo/. repo/
check_no_special repo || exit 1   # nach dem initialen Copy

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

# Kategorien werden aus den App-Metadaten auto-definiert; keine fdroiddata-Dateien.
rm -f config/categories.yml config/category_*.png
rmdir config 2>/dev/null || true
rm -f repo/icons/category_*.png

echo "== 2/5 Release-APK holen"
VERSION=$(grep -E '^CurrentVersion:' "metadata/$PKG.yml" | head -1 | awk '{print $2}' | tr -d "\"'")
VC=$(grep -E '^CurrentVersionCode:' "metadata/$PKG.yml" | head -1 | awk '{print $2}' | tr -d "\"'")
[ -n "$VERSION" ] || { echo "FEHLT: CurrentVersion in der yml"; exit 1; }
# VC nur als numerisch validieren (kein numerischer Vergleich, kein Guard).
[[ "$VC" =~ ^[0-9]+$ ]] || { echo "FEHLER: CurrentVersionCode '$VC' ist nicht numerisch (^[0-9]+$)" >&2; exit 1; }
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

# Fail-closed UNMITTELBAR nach fdroid update und VOR der Status-Löschung: ein
# injizierter repo/status-Pfad (Symlink/FIFO) wird erkannt, statt still gelöscht zu werden.
check_no_special repo || exit 1
# Diagnose-Status enthält lokale Metadaten und wird nicht veröffentlicht.
rm -rf repo/status

# Vor eigenen Schreibzugriffen (4a/4b): Quellen auf Nicht-Regular-Dateien prüfen
# (repo/ wurde oben bereits direkt nach fdroid update geprüft).
check_no_special assets || exit 1
check_no_special licenses || exit 1
check_no_special LICENSE || exit 1
check_no_special NOTICE || exit 1

echo "== 4a/5 Eigene Index-Seite (assets/) nach repo/ installieren"
# cp --remove-destination: ein Destination-Symlink wird entfernt statt verfolgt.
for f in index.html index.css; do
  [ -f "assets/$f" ] || { echo "FEHLT: assets/$f"; exit 1; }
  cp --remove-destination "assets/$f" "repo/$f"
  src_sum=$(sha256sum "assets/$f" | awk '{print $1}')
  dst_sum=$(sha256sum "repo/$f"  | awk '{print $1}')
  [ "$src_sum" = "$dst_sum" ] || { echo "FEHLER: Hash-Mismatch bei $f"; exit 1; }
  echo "   assets/$f -> repo/$f  sha256:$dst_sum"
done

echo "== 4b/5 Legal-Dateien nach repo/ spiegeln"
# repo/licenses leeren (verwaiste Zieldateien entfernen), dann Root licenses/.
# inklusive Manifest kopieren; Root-LICENSE und Root-NOTICE mit --remove-destination.
rm -rf repo/licenses
mkdir -p repo/licenses
cp -a licenses/. repo/licenses/
cp --remove-destination LICENSE repo/LICENSE
cp --remove-destination NOTICE repo/NOTICE

echo "== 4c/5 Finale Prüfung im lokalen repo/"
check_legal "$ROOT/repo"
for f in index.html index.css; do
  a_sum=$(sha256sum "assets/$f" | awk '{print $1}')
  b_sum=$(sha256sum "repo/$f" | awk '{print $1}')
  [ "$a_sum" = "$b_sum" ] || { echo "FEHLER: Index-Hash-Mismatch bei repo/$f" >&2; exit 1; }
done
echo "   repo/ geprüft: Legal-Inventur + Manifest + eigene Index-Hashes OK"

echo "== 5/5 Build geprüft (KEIN Publish)"
echo "Lokales repo/ ist geprüft und bereit."
echo "public/repo/ wurde NICHT veraendert."
echo "Manuelle Promotion erforderlich: repo/ nach public/repo/ uebernehmen — erst nach"
echo "gruenem Release und gesonderter exakter Freigabe (siehe README)."
