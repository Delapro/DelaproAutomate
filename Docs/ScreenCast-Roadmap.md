# ScreenCast Phase 2 — Architektur und Roadmap

## Zielbild

```mermaid
flowchart TD
  A[DelaproAutomate PowerShell] --> C[asciicast v3 + DLP-Events]
  A --> B[Asset-Snapshots]
  C --> W[DLPAutoScreenCastPlayer.js]
  B --> W
  W --> T[asciinema Web-Player]
  W --> P[PDF.js / Bilder]
  W --> O[Overlay / Highlight]
  T --> U[Gemeinsame Wiedergabeoberfläche]
  P --> U
  O --> U
```

Kein Fork von asciinema. Eine gemeinsame Zeitachse. DLP-Ereignisse beschreiben ausschließlich die Darstellung bei Wiedergabe; sie steuern keine DeLaPro-Fenster. Spezifikation: [DLPCast-Specification.md](DLPCast-Specification.md).

| Phase | Ergebnis | Status |
|---|---|---|
| 2.1 | DLP-Header, eigene Events, PowerShell-API, Offline-Smoke-Tests | Code erstellt, Tests nicht ausgeführt |
| 2.2 | Automatische, unveränderliche Asset-Verwaltung | geplant |
| 2.3 | Browser-Wrapper, PDF.js, Bilder, Annotationsebenen | geplant |
| 2.4 | Gemeinsame Zeitachse, Seek, Pause, Geschwindigkeit | geplant |
| 2.5 | Integration in DeLaPro-Bildschirmvorschau | geplant |
| 2.6 | Versionierte Spezifikation, Beispiele, Veröffentlichung | Entwurf vorhanden; Veröffentlichung geplant |

## 2.2 — Asset-Verwaltung

- Eingabepfade relativ zum Arbeitsverzeichnis oder absolut erlauben, nach explizitem Aufruf Snapshot in aufzeichnungseigenen Asset-Ordner kopieren. Bestehende Phase-2.1-Referenzen bleiben lesbar.
- SHA-256 und typgerechte Dateiendung für stabile eindeutige Namen, Deduplikation innerhalb der Aufnahme; keine Überschreibung anderer Aufzeichnungen. Temporär schreiben und atomar umbenennen, erst danach Event schreiben. Kopierfehler klar melden; kein Event für fehlende Assets. Keine automatische Löschung fremder Assets.
- Aufzeichnung und Assets portabel als Ordner; später optional ZIP-Container `.dlpcast`, nicht Teil von v1. Kein Netzwerkzugriff beim Recorder. Freigabe und Anonymisierung ausdrücklich prüfen.
- Abnahme: gleichnamige/geänderte PDFs, Leerzeichen/Umlaute, fehlende Datei, gesperrte Datei, portable Pfade, unveränderte erste Vorschau nach Änderung der Originaldatei.

## 2.3 — Web-Player

Vorgesehene Dateien `ScreenCastPlayer/index.html`, `DLPAutoScreenCastPlayer.js`, `DLPAutoScreenCastPlayer.css`. Abhängigkeiten: asciinema Web-Player (v3-kompatible Version, fest pinnen), PDF.js (geprüfte Version pinnen), HTML5 für Bilder. Lokal bzw. same-origin über HTTP ausliefern, keine unnötigen CDNs oder Telemetrie. Datei einmal laden und parsen, DLP-Events separat auswerten, Standardstream mit erhaltenen Zeitintervallen an asciinema weitergeben. Player in DOM belassen, PDF/Bild darüber legen ohne Terminal zu zerstören. Eigene Controls bzw. Wrapper verwenden; keine parallelen unabhängigen Wiedergabeuhren. Overlay per textContent, Highlight als Rechteck plus Abdunklung außerhalb; tatsächliche Terminal-Innenfläche (nicht Controls/Padding) vermessen, ResizeObserver für Größenänderungen; sichtbare PDF-Ebene blendet Terminal-Highlight aus. PDF.js mit Seitenauswahl, Zoom und Abbruch veralteter Render-Aufträge; Lade- und Fehleranzeige, Terminal-Fallback. Accessibility: kontrastreiche Texte, Tastatursteuerung, reduzierte Animation, keine Klickblockade durch Annotationen. Erweiterungen für HTML/Video/Audio erst nach eigener Sicherheits- und Timing-Spezifikation.

Abnahme: Beispieldatei aus Phase 2.1 mit Overlay und Highlight gleichzeitig, PDF-Seitenwechsel, Rückkehr zum Terminal, Vollbild/Resize, Unicode und XSS-Test, fehlendes Asset. Noch keine Browserimplementierung in diesem Paket.

## 2.4 — Synchronisierung

- Alle relativen Intervalle (inkl. unbekannter Codes) in absolute Zeiten umrechnen. Dateireihenfolge bei gleichen Zeiten bewahren. DLP-Zustand deterministisch aus Show/Update/Hide/Ablauf ableiten; bei Seek neu berechnen oder Checkpoints verwenden.
- [asciinema Player API](https://docs.asciinema.org/manual/player/api/) bietet `getCurrentTime()`, `seek()`, `play()`, `pause()`, Marker- und Zustandsereignisse. Den tatsächlichen Player-Zeitwert als einzige Uhr benutzen; keine unabhängigen setTimeout-Laufzeiten. Wrapper nach Seek-Promise sofort aktualisieren und während Wiedergabe anhand Player-Zeit (z.B. requestAnimationFrame). Bei nativen Player-Controls sicherstellen, dass auch Sprünge bei Pause beobachtet werden; alternativ eigene Controls. Render-Generationsnummer gegen verspätete PDF-Renderings.
- Zunächst Leerlaufverkürzung ausdrücklich deaktivieren: `idleTimeLimit` beim Player überschreiben bzw. Header für Player-Kopie entfernen; genaue Semantik in gepinnter Version verifizieren. Danach gemeinsame Zeitabbildung für **alle** Events und Ablaufpunkte, erst dann Idle-Kompression freischalten. Geschwindigkeit ändert nur Fortschritt der gemeinsamen Uhr, nicht rohe DLP-Dauer. DLP-Ablaufpunkte ggf. durch leere Standard-Events im abgeleiteten Stream abbilden. Bei Filterung Zeitintervalle auf nachfolgende Standardereignisse übertragen; Dauer und Endzeit nicht verlieren. Kompatibilität real testen.
- Abnahme: Vor-/Rücksprung über Show/Update/Hide und Ablauf, Seek bei Pause, identische Zeitstempel, Ende/Neustart, schnelle Sprünge während PDF-Rendering, 0.5x/2x, Idle-Kompression und leere Events. Vergleich der erwarteten Zustände an Zeitpunkten, zusätzlich Browser-Integrationstest.

## 2.5 — Automatische Vorschau-Integration

- Tatsächliche DeLaPro-Vorschau-/PDF-Funktion im Repository identifizieren und unter Windows testen. Keine Annahme eines vorhandenen Funktionsnamens oder bestimmter Viewer-Schnittstelle.
- Beim erfolgreichen Öffnen und fertig geschriebenen PDF `Show-DLPScreenRecordingMedia`, bei Seitenwechsel `Update-...`, beim Schließen `Hide-...`; try/finally für Schließpfad. Wenn Viewer keine Ereignisse liefert, zunächst explizite Aufrufe im Automatisierungsskript.
- Vor/nach Vorschau die richtige Terminalmaske erfassen, während externer Vorschau nicht DeLaPro zwangsaktivieren. Keine rekursiven Captures. Bei deaktivierter Aufnahme unverändertes Verhalten; Recorderfehler im automatischen Hook melden und isolieren.
- Abnahme: Vorschau öffnen, mehrere Seiten, Escape/Schließen, Abbruch, fehlende PDF, deaktivierte Aufzeichnung, Fensterfokus, echte DeLaPro-Testdaten. Keine Aufzeichnung medizinischer/anderer personenbezogener Echt-Daten veröffentlichen.

## 2.6 — Spezifikation und Veröffentlichung

- `Docs/DLPCast-Specification.md` als v1-Entwurf, Änderungsprotokoll, Beispiele und JSON-Schema für Payloads ergänzen. Unbekannte Felder und Codes tolerant behandeln, inkompatible Änderungen nur mit neuer DLP-Versionsnummer. Keine Bezeichnung als offiziell registriertes asciinema-Format.
- Kompatibilitätsmatrix CLI, Web-Player, Server, GIF-Export; Fallback-Exporter zum reinen asciicast implementieren. Test-Fixtures ohne personenbezogene Daten und reproduzierbare CI für PowerShell 5.1/7 und Browser.
- GitHub-README, Lizenz der eigenen Dateien/Abhängigkeiten prüfen, Release und ggf. Diskussion mit asciinema-Projekt. Veröffentlichung nach Tests und Freigabe. Kein GitHub-Commit in Phase 2.1 vorgenommen.
