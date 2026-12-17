# DeLaPro ScreenCast – Implementierungsentwurf

## Installation

Alle Dateien aus diesem Paket in die Wurzel von DelaproAutomate kopieren (Tests in `Tests/`).
Der Patch ändert nur `DLPAutoCommon.PS1` und `AutoLoadFiles.json`.
Im Repository ausführen:

```powershell
git apply --check Integrate-ScreenCast.patch
git apply Integrate-ScreenCast.patch
. .\DLPAutoCommon.PS1
. .\DLPAutoScreenCast.ps1
Initialize-Automation
```

Falls die Dateien automatisch über `AutoLoadFiles.json` geladen werden, genügt das bisherige Ladeverfahren nach Anwendung des Patches. Der bestehende SVG-Exporter bleibt unverändert. Ohne Patch ist der manuelle Modus möglich.

## Offline: ANSI und CAST

```powershell
Convert-DLPBilToAnsi -BilPath .\Maske.bil -Path .\Maske.ans
Convert-DLPBilToAsciicast -BilPath @('.\Maske1.bil','.\Maske2.bil') `
    -Path .\Demo.cast -FrameIntervalSeconds 1.5 -Title 'Demo'
```

Ohne `-Path` liefert `Convert-DLPBilToAnsi` den ANSI-String. Ohne `-Path` verwendet `Convert-DLPBilToAsciicast` den Namen der ersten BIL-Datei mit `.cast`. Standardgröße 80×25, optional `-Rows` und `-Columns`. BIL-Dateien werden in explizit angegebener Reihenfolge verarbeitet, nicht sortiert. Die Zeitabstände werden mangels Zeitstempel im BIL-Format künstlich gesetzt. Optional `-IniPath`, `-Palette` (16 RGB-Werte in VGA-Reihenfolge), `-Blink` (Bit 7 als Blinkbit, statisch sichtbar). Bestehende Zieldateien werden nur mit `-Force` überschrieben.

## Live-Aufzeichnung

DeLaPro muss laufen, die BIL-Exportfunktion per STRG+F9 muss verfügbar sein und `Initialize-Automation` muss ausgeführt worden sein. Beispiel mit bereits geladener Kundenautomatisierung:

```powershell
Start-DLPScreenRecording -Path .\KundeAnlegen.cast -Title 'Kunde anlegen'
try {
    Add-DLPScreenRecordingMarker -Text 'Kundenverwaltung'
    Enter-Kunde
    New-Kunde -KunNummer '001' -KunName 'Musterpraxis GmbH'
    Exit-Kunde
} finally {
    Stop-DLPScreenRecording
}
```

Mit `-SettleMilliseconds 300` mehr Zeit für Bildschirmaktualisierungen geben (Standard 100 ms zusätzlich zur bisherigen Send-Key-Wartezeit). `-IdleTimeLimit 2` begrenzt lange Pausen beim Abspielen, nicht in der Datei. `-FinalHoldSeconds` bei Stop bestimmt die minimale Restdauer nach dem letzten Ereignis.

Für manuelle Aufnahmen `Start-DLPScreenRecording ... -Manual` verwenden; danach `Add-DLPScreenRecordingFrame` aufrufen. Das ist auch nach Mausaktionen, Wartezeiten oder asynchronen Aktualisierungen möglich. `-ForceFrame` erzwingt ein Bild auch bei unverändertem Inhalt. Manuelle Aufnahmen aktivieren das DeLaPro-Fenster.

Die automatische Aufnahme greift nur nach `Send-Key` und nur bei aktivem DeLaPro-Hauptfenster mit passendem Titel ein. Der interne Capture-Aufruf wird ausgeschlossen, ebenso rekursive Aufnahmen. Fehler deaktivieren die automatische Aufnahme mit Warnung; Stop gibt die bis dahin vorhandene, möglicherweise unvollständige Datei zurück. Es wird keine Eingabeaufzeichnung (`i`) erzeugt. Identische BIL-Bilder werden übersprungen; geänderte Bilder werden zunächst komplett geschrieben. Die Zeitmessung ist relativ, mit monotoner Stopwatch und sechs Nachkommastellen; der Zeitpunkt wird vor dem BIL-Export geschätzt. Die Exportlaufzeit beeinflusst die reale Automatisierungsdauer.

Der Registry-Wert `ScreenCapture` wird nach jedem Export wiederhergestellt, temporäre BIL-Dateien werden gelöscht. Keine gleichzeitigen DeLaPro-Captures aus anderen Prozessen/Sitzungen starten: gemeinsamer Registry-Wert. Bei einem Prozessabbruch kann ein temporärer Pfad zurückbleiben. Es werden sämtliche sichtbaren Zeichen aufgezeichnet; nur mit Test-/anonymisierten Daten arbeiten. Keine automatische Veröffentlichung.

## Wiedergabe

```sh
asciinema play KundeAnlegen.cast
```

CLI ab 3.0 oder Web-Player ab 3.10.0. Das Dateiformat folgt https://docs.asciinema.org/manual/asciicast/v3/ (JSON Lines, UTF-8 ohne BOM, relative Zeiten, `term.theme.palette` in ANSI-Reihenfolge). TrueColor-SGR-Sequenzen enthalten die konkreten RGB-Farben. Die Wiedergabe von DOS-Grafikzeichen ist abhängig von Schrift und Unicode-Zeichenbreite; die ursprüngliche Cursorposition ist nicht in BIL enthalten. Cursor bleibt bei der Darstellung verborgen. Es handelt sich nicht um ein kontinuierliches Screenrecording: Zwischenzustände innerhalb eines Send-Key-Aufrufs, Mausaktionen und andere Fenster werden nicht automatisch aufgezeichnet. Keine Audiospur.

## Tests

```powershell
powershell.exe -NoProfile -File .\Tests\Test-DLPAutoScreenCast.ps1
# oder
pwsh -NoProfile -File .\Tests\Test-DLPAutoScreenCast.ps1
```

Der Smoke-Test erzeugt synthetische BIL-Dateien und überprüft Unicode, RGB, INI-Palette, EOF, ungültige Dateigröße, JSON-Header, relative Zeit, Überschreibschutz und den Recorder mit gemockter Aufnahme. Nicht in dieser Umgebung ausführbar: PowerShell und DeLaPro fehlen. Auch die tatsächliche Wiedergabe muss noch getestet werden. Patch anhand der öffentlich sichtbaren Quellcodeausschnitte erstellt, nicht gegen einen vollständigen Checkout getestet. Vor produktivem Einsatz unter Windows testen, insbesondere aktive Fenster, GET-Eingabe, Registry-Wiederherstellung und Timing.
