# Fernweh — eigenes F-Droid-Repo

Inoffizielles, vom Autor selbst gepflegtes F-Droid-Repo für
[Fernweh](https://github.com/susertux/fernweh) (`dev.susertux.fernweh`).

**Repo-URL:** `https://fdroid.haustein.cc/repo` — **live** (Cloudflare Pages, Git-Integration, deployt bei jedem Push)

## Für Nutzer: Repo zu F-Droid hinzufügen

1. F-Droid öffnen → **Einstellungen** → **Paketquellen** → **+** (Paketquelle hinzufügen)
2. URL `https://fdroid.haustein.cc/repo` eintragen
3. Fingerprint prüfen und bestätigen:
   `SHA-256: 06:B7:35:F0:29:9A:2A:6B:66:71:7B:9D:9B:F3:9A:2A:05:07:90:4B:A5:39:F1:47:4C:2F:FB:49:58:70:6F:36`

Danach erscheint Fernweh in der Suche und wird über dieses Repo aktualisiert.
Die App bleibt wie bisher über GitHub Releases/Obtainium installierbar — gleiche
App-Signatur, beide Wege koexistieren (Widget-Daten bleiben erhalten).

## Für den Autor: Veröffentlichen

Voraussetzungen: fdroidserver (`fdroid`), `gh` (angemeldet), `curl`, Android SDK.

```
scripts/publish.sh
git add public && git commit -m "repo: dev.susertux.fernweh <version> (<vc>)" && git push
```

Das Skript zieht die Metadaten **frisch aus dem App-Repo** (einzige Pflegequelle:
`docs/store/fdroid/` + `fastlane/metadata/android/`), lädt die Release-APK von GitHub,
baut den signierten Index nach `repo/` und spiegelt ihn nach `public/repo/`.
Committed wird nur `public/` — `config.yml`, `metadata/`, `repo/` und der Keystore
sind gitignored.

Cloudflare Pages ist per Git-Integration mit diesem Repo verbunden
(Output-Verzeichnis `public`, kein Build-Command) und deployed bei jedem Push.
Die Repo-URL endet auf `/repo` (fdroidserver-Konvention).

**Wichtig — Repo-Signing-Key:** liegt unter `~/.fernweh-fdroid/` (`repo.jks` + `repo.pass`),
**nicht** in diesem Repo. Extern sichern (Passwort-Manager/verschlüsseltes Backup)!
Verlust des Keys bedeutet: Die Index-Signatur wechselt, Nutzer müssen das Repo in
F-Droid neu hinzufügen. Fingerprint steht oben im Nutzer-Abschnitt.

## Warum ein eigenes Repo?

Der F-Droid-Hauptrepo-MR (!63810) ist fix-fertig vorbereitet, scheitert aber an
Policy Quality Punkt 6 (6 Monate öffentliche Entwicklung — frühestens 2027-06-08).
Die Inclusion Policy erlaubt eigene Repos für nicht aufgenommene Apps ausdrücklich;
dieses Repo überbrückt die Wartezeit, ohne an der App-Signatur etwas zu ändern.
