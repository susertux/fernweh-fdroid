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

**Workflow (bewusst nicht als ausführbarer Block):**

1. **Build:** `scripts/publish.sh` ausführen. Es baut und prüft ausschließlich das
   lokale, gitignorierte `repo/`; `public/repo/` bleibt dabei unverändert.
2. **Gesonderte Review/Freigabe** des geprüften `repo/`-Stands.
3. **Manuelle Promotion:** den geprüften `repo/`-Inhalt nach `public/repo/` übernehmen.
4. **Erst danach** Commit und Push.

> **Warnung:** Nicht direkt im Anschluss an den Build pushen. `repo/` ist gitignored und
> `public/repo/` wurde vom Build **nicht** verändert — ein Push ohne vorherige manuelle
> Promotion würde den alten Public-Stand unverändert veröffentlichen.

Das Skript zieht die Metadaten **frisch aus dem App-Repo** (einzige Pflegequelle:
`docs/store/fdroid/` + `fastlane/metadata/android/`), lädt die Release-APK von GitHub,
baut den signierten Index und prüft alles im **lokalen, gitignorierten `repo/`**.
`public/repo/` wird dabei **nicht verändert** — die Promotion dorthin erfolgt **manuell**.
Committed wird nur `public/` — `config.yml`, `metadata/`, `repo/` und der Keystore
sind gitignored.

**Ablauf (Build + manuelle Promotion):** Zu Beginn muss `public/repo/` als Verzeichnis
vorhanden sein (sonst Abbruch vor dem Build). Ein **Legal-Preflight** läuft **vor jedem
Netzwerkzugriff**. Zuvor werden die lokalen gitignorierten Arbeitsstände (`repo/`, `metadata/`, `config/`,
`config.yml`, `repo-icon.png`) **bereinigt**, damit Symlinks aus früheren Läufen keine
fetch-/sed-/cp-Ziele umleiten können (`config.yml.template` bleibt erhalten; `public/repo/`
und die geprüften Quellen bleiben unangetastet). Danach wird nur das lokale `repo/`
**neu aus `public/repo/` aufgebaut** (`cp -a`, `set -e`); `public/repo/` wird ausschließlich
gelesen. Direkt nach `fdroid update` und **vor** dem Löschen von `repo/status` wird `repo/`
erneut auf Nicht-Regular-Dateien geprüft. Nach `fdroid update`,
der Installation der eigenen Index-Seite und dem Legal-Spiegel prüft das Skript im
lokalen `repo/` erneut Legal-Inventur, Manifest und die eigenen Index-Hashes und endet
mit der Meldung, dass `public/repo/` unverändert ist und eine **manuelle Promotion**
erforderlich ist. Es gibt kein automatisches Spiegeln, kein Staging und kein Backup.

**Pflicht-Legaldateien (fail-safe):** Der Preflight prüft Root-`LICENSE` und Root-`NOTICE`
auf Nicht-Leerheit sowie `licenses/manifest.sha256` mittels `sha256sum -c` **und** eine
**exakte Inventur** (sortierte Manifest-Pfade vs. tatsächliche Dateien) — auch eine nicht
aufgeführte Datei wie `licenses/unlisted.txt` bricht ab. Beim Spiegel werden Root-`LICENSE`,
Root-`NOTICE` und Root-`licenses/` (inkl. Manifest) nach `repo/` übertragen und dort
erneut geprüft. Fehlende, leere, falsche oder nicht aufgeführte Dateien brechen **hart
ab** (Exit ≠ 0). Diese Dateien werden zentral gepflegt.

**Manueller Rückzug der Alt-APK (rein dokumentarisch, noch nicht ausführen):** Die alte
öffentliche APK `dev.susertux.fernweh_35.apk` (App 2.0.2, MIT) wird **nicht** mehr
automatisiert entfernt; eine etwaige Umgebungsvariable `FERNWEH_RETIRE_35` hat keine
Wirkung mehr. Ein Rückzug ist erst **nach grünem neuem Release und separater exakter
Freigabe** im Zuge der manuellen Promotion vorzusehen: dabei die alte APK **und alle
Index-Referenzen auf VC35** entfernen bzw. prüfen. Das GitHub-Alt-Release ist
**gesondert freizugeben**. Bis dahin bleibt die alte APK vollständig unangetastet.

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

## Lizenz

Ab diesem Commit stehen die **eigenen Verteilerdateien** dieses Repos unter der
**Apache License 2.0** (vollständiger Text in [LICENSE](LICENSE)). Erfasst sind die
vom Autor erstellten Werkzeug- und Dokumentationsdateien: `scripts/publish.sh`,
`config.yml.template`, `assets/` (eigene `index.html` / `index.css`), `README.md`,
`SECURITY.md`, `.gitignore` und die `LICENSE` selbst. Dieselben eigenen Dateien
gelten **auch als Kopien** unter `public/repo/index.html` und `public/repo/index.css`
als Apache-2.0 — `public/repo/` wird daher **nicht pauschal** von der Lizenz
ausgenommen.

**Nicht** umlizenziert werden (Bestand bleibt bestehen):

- die von `fdroidserver` **generierten** Indexdateien (`index-v1.json`, `index-v2.json`,
  `index.xml`, `index.jar`, `index-v1.jar`, `entry.json`, `entry.jar`, `diff/*.json`),
- die **APK**-, **Icon**- und **Screenshot**-Bestände unter `public/repo/`,
- ältere APKs, Releases und Tags,
- Drittinhalte und fremde Beiträge — eine Um- oder Nachlizenzierung erfolgt hier nur
  bei geklärten Rechten.

Zur **App** Fernweh (`dev.susertux.fernweh`): Die **neue** App-Version wird gemäß
App-Kandidat unter **Apache-2.0** veröffentlicht. Die bereits öffentliche **APK 2.0.2**
bleibt bis zu ihrem gesondert freigegebenen Rückzug unter **MIT**.
