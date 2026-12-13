# Abnahme-Prüfliste (Stand 13.12.2026)

Legende: [x] geprüft · [~] gebaut, aber nicht am Bildschirm oder nicht mit echten Daten geprüft

## Plattform / HIG
- [x] Seitenleiste, Toolbar, Inspector, Einstellungsfenster aus Systemkomponenten
- [x] Glas nur auf Bedienebene (Linkfeld, Startknopf), nie auf Inhalten
- [x] Hauptaktionen in der Menüleiste mit Kurzbefehlen
- [x] Leere Zustände erklären den nächsten Schritt
- [~] Kontextmenüs, Drag & Drop, Übersicht (Leertaste), Entf-Taste
- [x] App-Symbol (Icon-Composer-Format)
- [x] Hell und Dunkel
- [x] Mindestfenstergröße 1000 × 560, beide Hauptansichten
- [x] Alle Texte Deutsch und Englisch (371 Schlüssel, 0 fehlend)
- [~] VoiceOver: Symbolknöpfe sind beschriftet; kein Durchlauf mit VoiceOver

## Verhalten
- [x] Update-Prüfung beim Start, Knopf je Engine, „Alle aktualisieren“
- [x] Fehlerhafte Prüfsumme ersetzt nichts (Test, auch ZIP-Paar)
- [x] Echte Updates herunterladen und installieren: yt-dlp 2026.12.12, FFmpeg 9.1, Deno 2.9.9
      (Signaturen gültig, alle Durchlauf-Tests auch mit diesen Engines grün)
- [x] Abbrechen beendet auch Unterprozesse (Test)
- [x] Vorhandene Dateien werden nicht überschrieben (Test)
- [x] Alte Einstellungen werden übernommen (Test)
- [x] Verlauf bleibt nach Neustart erhalten (Test und am Bildschirm)
- [x] Download mit Nachbearbeitung und alle Konvertierungen mit Testdateien (Test)
- [x] YouTube-Metadaten lesen (bis 2160p)
- [x] YouTube ohne Warnung mit den aktualisierten Engines (Simulation, 2160p verfügbar).
      Die älteren Homebrew-Versionen (yt-dlp 2026.10.26) scheitern an der „n challenge“.
- [~] Echter YouTube-Download
- [x] Build ohne Warnungen
