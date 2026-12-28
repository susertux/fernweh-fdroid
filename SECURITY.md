# Security Policy

## Supported Versions

Nur das neueste Release (siehe [Releases](https://github.com/susertux/fernweh/releases))
erhält Sicherheitsfixes.

## Sicherheitslücken melden

Bitte **keine** öffentlichen Issues für Sicherheitslücken. Meldung bitte privat:

- GitHub → Reiter **„Security"** → „Report a vulnerability" (private vulnerability reporting), oder
- direkt an den Repo-Owner (siehe GitHub-Profil).

Response-Ziel: 7 Tage.

## Scope-Hinweis

Fernweh hat bewusst eine minimale Angriffsfläche: **kein INTERNET-Permission**,
keine Netzwerkkommunikation (`network_security_config` mit
`cleartextTrafficPermitted="false"`), keine Drittanbieter-SDKs, keine Tracker,
keine WebViews. Daten bleiben lokal (SharedPreferences + interne Dateien,
`allowBackup=false`).
