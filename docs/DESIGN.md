# Video Downloader 2.0 – Entwurf

## Ziel
Gleiche Funktionen, deutlich bessere Bedienung: native macOS-App für Apple Silicon (M1+),
Engines (yt-dlp, FFmpeg, Deno) suchen beim Start nach Updates und lassen sich per Klick erneuern.

## Entscheidungen
| Thema | Entscheidung | Warum |
|---|---|---|
| Plattform | macOS 15.5+, nur arm64 | ab M1; Liquid Glass ab macOS 26, darunter klassisch |
| UI | SwiftUI, Observation, Swift 6 | System-Komponenten bekommen Liquid Glass automatisch |
| Aufbau | NavigationSplitView + Inspector + Einstellungsfenster | HIG-Standard für Mac |
| Updates | Kopien in `~/Library/Application Support/Video Downloader/Engines` | App-Bundle und Signatur bleiben unberührt |
| Sicherheit | SHA-256 prüfen, `--version` testen, dann erst tauschen | Kaputter Download ersetzt nie eine laufende Engine |
| Auto-Installation | Standard aus (Schalter in Einstellungen) | Keine Downloads ohne Zustimmung |
| Sprache | Deutsch und Englisch | folgt dem System |

Verworfen: Sparkle/Homebrew als Update-Weg (Fremdabhängigkeit, ändert fremde Installationen);
Ersetzen der Dateien im Bundle (bricht die Signatur).

## Quellen der Engines
- yt-dlp: GitHub-Releases, Prüfsumme `SHA2-256SUMS`
- Deno: GitHub-Releases, Prüfsumme `.sha256sum` (yt-dlp braucht eine JS-Laufzeit für YouTube)
- FFmpeg/FFprobe: ffmpeg.martin-riedl.de (arm64 release), Prüfsumme `.sha256`

## Prüfliste („fertig“, wenn alles erfüllt ist)
Siehe `docs/CHECKLIST.md`.
