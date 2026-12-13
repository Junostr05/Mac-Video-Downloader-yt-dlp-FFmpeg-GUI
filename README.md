<p align="center"><img src="docs/icon.png" width="128" alt="App-Icon: Filmstreifen als Download-Pfeil"></p>

# Mac Video Downloader (yt-dlp & FFmpeg GUI)

Native macOS-App für Apple Silicon: Videos und Ton mit **yt-dlp** laden und mit **FFmpeg**
konvertieren, ohne Terminal.

*A native macOS GUI for yt-dlp and FFmpeg on Apple Silicon (macOS 15.5 or later). Interface in English and German.*

<p align="center"><img src="docs/screenshots/downloads.png" width="900" alt="Download-Fenster mit Link-Vorschau, fertigen Downloads und den Optionen rechts"></p>

<p align="center"><img src="docs/screenshots/konvertieren.png" width="900" alt="Konvertieren: drei Videos bereit, rechts Codec, Qualität und Container"></p>

<p align="center"><img src="docs/screenshots/engines.png" width="480" alt="Einstellungen: installierte und neueste Versionen von yt-dlp, FFmpeg und Deno"></p>

<p align="center"><sub>Screenshots mit Beispielinhalten unter macOS 27. Filme: Big Buck Bunny, Sintel, Tears of Steel und
Elephants Dream, © Blender Foundation, CC BY.</sub></p>

## Installieren

1. [Neueste Version herunterladen](../../releases/latest) (`Video-Downloader-<Version>.dmg`).
2. DMG öffnen und **Video Downloader** auf **Programme** ziehen.
3. Die App ist nur lokal signiert (kein Apple-Developer-Konto), daher blockiert macOS den ersten
   Start. Öffne **Systemeinstellungen → Datenschutz & Sicherheit** und klicke **Dennoch öffnen**.
4. Beim ersten Start **Automatisch installieren** wählen. Die App lädt dann yt-dlp, FFmpeg und
   Deno (rund 135 MB); sie sind nicht im DMG enthalten.

**Voraussetzungen:** macOS 15.5 oder neuer, M1 oder neuer. Liquid Glass gibt es ab macOS 26; darunter sieht die App klassisch aus. Auf macOS 15 wurde sie noch nicht auf einem echten Gerät getestet.

## Funktionen

- Videos, Playlists und Kanäle laden, mit Vorschau, Verlauf und Warteschlange
- Auflösung, Codec, Container, Untertitel, Kapitel, Titelbild, SponsorBlock
- Konvertieren, schneiden, zuschneiden, Ton extrahieren, Lautstärke angleichen, GIF u. a.
- Engines werden beim Start auf Updates geprüft und per SHA-256 verifiziert
- Die App aktualisiert sich selbst: ein Klick lädt die neue Version, prüft sie per SHA-256, installiert sie und startet neu; danach zeigt sie, was neu ist (die Suche beim Start ist abschaltbar)
- Apple-Hardwarebeschleunigung (VideoToolbox) zum Konvertieren und für H.264-Downloads

Bitte lade nur Inhalte herunter, für die du die Rechte oder eine Erlaubnis hast, und beachte die
Nutzungsbedingungen der jeweiligen Website.

## Bauen

```bash
./Packaging/build_app.sh
```

```bash
open "build/Video Downloader.app"
```

Installations-Image zum Rüberziehen (`build/Video-Downloader-<Version>.dmg`):

```bash
./Packaging/make_dmg.sh
```

Die gebaute App ist rund 5 MB groß und enthält keine Engines: Sie lädt ihre eigene Kopie
und hält nur diese eine vor. `./Packaging/build_app.sh --with-engines` packt sie mit ein
(Erststart ohne Internet, rund 130 MB größer).

## Engine-Updates

Beim Start fragt die App die neuesten Versionen ab (abschaltbar). Unter
**Einstellungen → Engines** gibt es je Engine einen Knopf zum Aktualisieren und Zurücksetzen.
Updates landen in `~/Library/Application Support/Video Downloader/Engines`;
erst nach Prüfsumme und erfolgreichem Probestart wird die alte Version ersetzt.

| Engine | Quelle |
|---|---|
| yt-dlp | GitHub `yt-dlp/yt-dlp` |
| FFmpeg, FFprobe | ffmpeg.martin-riedl.de (arm64, Release) |
| Deno (für YouTube nötig) | GitHub `denoland/deno` |

## Tests

Die Durchlauf-Tests brauchen die Engines in `Vendor/bin` (ebenso `--with-engines`):

```bash
./Packaging/fetch_binaries.sh
```

Lädt yt-dlp, FFmpeg, FFprobe und Deno und prüft jede Datei mit SHA-256.


```bash
swift test
```

```bash
swift test -c release -Xswiftc -enable-testing
```

Beide Läufe sind nötig: ein Compilerfehler zeigte sich nur im Release-Modus.

Die Durchlauf-Tests auch gegen heruntergeladene Updates laufen lassen:

```bash
VD_ENGINES_DIR="$HOME/Library/Application Support/Video Downloader/Engines" swift test --filter EndToEnd
```

Übersetzungen prüfen (meldet fehlende deutsche Texte):

```bash
swift build --scratch-path /tmp/vd-strings -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc /tmp/vd-strings/strings && python3 -I Packaging/Localization/make_strings.py check /tmp/vd-strings
```

## Aufbau

```
Sources/VideoDownloader/
  App/        App-Start, Menüs, gemeinsamer Zustand, Systemdienste
  Engine/
    Process/  Unterprozesse starten, lesen, beenden
    Tools/    Engines finden, Versionen prüfen, sicher aktualisieren
    Download/ yt-dlp: Argumente, Ausgabe, Warteschlange, Verlauf
    Convert/  FFmpeg: Rezepte, Analyse, Warteschlange
  Models/     Optionen und Zustände
  Support/    Links, Formatierung, Speichern
  Views/      Downloads/, Convert/, Settings/, Components/
Tests/        60 Tests, inklusive echter Läufe mit den Engines
Packaging/    Build-Skripte, Info.plist, App-Symbol, Übersetzungen
docs/         Entwurf, Prüfliste und Screenshots
```

## Weitergeben

Die App ist nur lokal signiert. Für andere Macs braucht es eine Developer-ID-Signatur
und Notarisierung.
