# DLP-Erweiterung für asciicast v3 — Entwurf 1

Status: Phase 2.1 im Recorder implementiert, Wiedergabe noch nicht implementiert oder praktisch verifiziert. Dies ist eine projektspezifische Erweiterung, kein offizieller asciinema-Standard.

## Transport und Zeitachse

UTF-8 ohne BOM, JSON Lines, Dateiendung `.cast`. Grundlage: [asciicast v3](https://docs.asciinema.org/manual/asciicast/v3/). Im Header einer Live-Aufzeichnung steht zusätzlich `"dlp":{"version":1}`. Offline-BIL-Konvertierung bleibt unverändert. Standardereignisse wie `o` und `m` bleiben erhalten. DLP-Ereignisse sind Dreiertupel `[interval,"dlp",data]`, wobei `data` eine Zeichenkette mit einem JSON-Objekt ist (kein direkt eingebettetes Objekt). Alle Intervalle, auch unbekannte Ereignisse, zählen zur Zeitachse. Unbekannte Versionen bzw. Aktionen ignorieren oder verständlich melden; Standardterminal bleibt abspielbar. Standard-Player sollen unbekannte Typen laut Spezifikation ignorieren bzw. durchreichen; konkrete Implementierungen sind noch zu testen.

## Ereignisvokabular

| Aktion | Pflichtfelder | Optionale Felder / Bedeutung |
|---|---|---|
| `overlay` | `visible` (bool), bei true `text` (Klartext), `position` (`top`, `center`, `bottom`) | `duration` (Sekunden > 0) |
| `highlight` | `visible` (bool), bei true `target` = `terminal`, `row`, `column`, `width`, `height`, `color`, `dimOpacity` | `text` (Klartext), `duration` (Sekunden > 0) |
| `show` | `type` (`pdf`/`image`), `src` (relativer URI), `zoom` | `page` (bei PDF erforderlich, 1-basiert) |
| `update` | mindestens `page` oder `zoom` | unveränderte Eigenschaften bleiben erhalten |
| `hide` | keine weiteren | Medienebene ausblenden |

Drei unabhängige Ebenen: Medium, Overlay, Highlight. Anfangszustand alle leer. Je Ebene maximal ein Element. Ein neues sichtbares Ereignis ersetzt das vorherige Element derselben Ebene. `visible:false` löscht nur die betreffende Annotation, `hide` nur das Medium. `update` bezieht sich ausschließlich auf das aktive Medium. Keine Stapel. Overlay bleibt auch über PDF sichtbar. Terminal-Highlight wird bei sichtbarem Medium vorübergehend nicht gerendert, sein Zustand und seine Laufzeit laufen weiter. Die Terminalwiedergabe läuft im Hintergrund weiter.

`row`, `column` sind 1-basiert; `width`, `height` zählen Zellen inklusive der Startzelle. Rechteck muss in der aktuellen Maske liegen. `color`: CSS-Format #RRGGBB, Rahmen; `dimOpacity`: 0 bis 1, Abdunklung außerhalb des Rechtecks. `zoom`: Faktor 0,1 bis 10; 1 entspricht normaler, an den verfügbaren Bereich angepasster Ansicht. Texte niemals als HTML interpretieren. DLP-v1 verwendet keine Koordinaten auf PDFs; späteres optionales Target-Schema möglich.

`duration` fehlt: sichtbar bis Ersetzung, Hide oder Ende. Vorhanden: sichtbar im halboffenen Intervall [Ereigniszeit, Ereigniszeit + duration). Bei Ersetzung wird der alte Ablauf verworfen. Dauer bezieht sich auf die ursprüngliche Aufzeichnungszeit (nicht Wandzeit des Browsers). Kein Warten im PowerShell-Skript, keine Verlängerung der Aufzeichnung durch duration. Explizites Hide vor Ablauf beendet sofort. Beim Ende bleiben letzte Frames als Standbild möglich; Player soll Annotationen am Ende ausblenden, Neustart setzt alle Ebenen zurück. Bei identischen Zeitstempeln gilt Dateireihenfolge; Abläufe zum gleichen Zeitpunkt vor den dortigen neuen Ereignissen verarbeiten. Bei Seek Zustand aus Ereignissen bis einschließlich Zielzeit und Ablaufzeiten rekonstruieren, nicht nur den letzten DLP-Event anwenden.

## Beispiel (echte JSON Lines)

```json
{"version":3,"term":{"cols":80,"rows":25},"dlp":{"version":1}}
[0,"o","\u001b[2J\u001b[HDeLaPro"]
[1,"dlp","{\"action\":\"overlay\",\"visible\":true,\"text\":\"Kundennummer eingeben\",\"position\":\"bottom\",\"duration\":5}"]
[0,"dlp","{\"action\":\"highlight\",\"visible\":true,\"target\":\"terminal\",\"row\":5,\"column\":20,\"width\":12,\"height\":1,\"color\":\"#FFD54F\",\"dimOpacity\":0.35}"]
[5,"dlp","{\"action\":\"highlight\",\"visible\":false}"]
[1,"dlp","{\"action\":\"show\",\"type\":\"pdf\",\"src\":\"assets/Rechnung.pdf\",\"zoom\":1,\"page\":1}"]
[3,"dlp","{\"action\":\"update\",\"page\":2}"]
[4,"dlp","{\"action\":\"hide\"}"]
[1,"o",""]
```

## Medienreferenzen und Sicherheit

`src` relativ zum Verzeichnis der CAST-Datei, Schrägstriche, URI-kodierte Segmente. Recorder 2.1 referenziert nur vorhandene lokale Dateien; kein Kopieren/Hashing. Keine absoluten Pfade, URLs oder Elternpfade. Player muss Eingaben zusätzlich unabhängig validieren: nur erlaubte Dateitypen, gleicher Ursprung, kein Verlassen des Aufzeichnungsordners auch nach Dekodierung, keine aktiven Inhalte, keine unkontrollierten Weiterleitungen; serverseitig Symlinks/Junctions beachten. PDF mit PDF.js ohne Ausführung eingebetteten JavaScripts. Keine unkontrollierte Datenübermittlung. Nur anonymisierte Testdaten in Aufzeichnung, Overlay und Assets.

## Kompatibilität und Fallback

Falls ein konkreter Standardplayer DLP-Ereignisse nicht akzeptiert oder Zeitdifferenzen falsch behandelt, einen reinen asciicast-Stream erzeugen: unbekannte Events entfernen und ihre Zeitintervalle zum nächsten erhaltenen Event addieren; ggf. verbleibende Restzeit durch leeres `o` erhalten. `dlp` aus dem Header entfernen. Originaldatei unverändert aufbewahren. Noch kein Exporter hierfür vorhanden.
