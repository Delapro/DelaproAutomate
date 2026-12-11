<#
.SYNOPSIS
    Testet Menge, Einzelpreis und Preisliste in den Auftragspositionen.
.DESCRIPTION
    Nur mit einem Testauftrag verwenden! Ausgangsposition: reguläre Leistung,
    Menge 2, Einzelpreis 20, Gesamtpreis 40, Rabatt 0, Preisliste 1.
    Die Testposition muss die letzte sichtbare Position sein; mindestens eine
    weitere Position muss davor liegen (Mausrad aufwärts). Die Abfrage beim
    Anhängen neuer Positionen muss eingeschaltet sein. Keine Materialpflicht.

    Vor jedem Fall wird die Ausgangsposition über die Oberfläche wiederhergestellt.
    Der letzte Fall ändert die Preisliste; die Testdaten bleiben anschließend
    verändert. Bei unbekanntem Maskenzustand wird die Testreihe abgebrochen.

    Die TXT-Dateien kommen aus DLPSource (CallCapture in DLP_UTIL.PRG / DLP_UTI2.PRG,
    DLPCaptureScreen in xHB_dummy.prg, STRG+F9 als SetKeyPassive in keys.prg).
    Get-DLPScreenText verwendet ScreenCapture in der DeLaPro-Registry.
    {n} im Dateinamen wird von DeLaPro durch die erste freie Nummer ab 1 ersetzt.
    Während des Pulldownmenüs wird stattdessen ein PNG aufgenommen: GetEvent()
    in event.prg liest INKEY() direkt und wertet SETKEY dort nicht aus.

.PARAMETER Zeile
    Bildschirmzeile der letzten Testposition, 1-basiert wie Invoke-DLPTuiClick.
.PARAMETER Spalten
    Hashtable mit Menge, EPreis, GPreis, Preisart; je @(Startspalte, Länge).
    Die Startspalte ist 1-basiert. Aus dem echten TXT-Export ermitteln.
.PARAMETER Artikelkennung
    Eindeutiger sichtbarer Artikeltext oder Artikelnummer in der Testzeile.
.PARAMETER Auftragskennung
    Eindeutiger sichtbarer Text des Testauftrags (z.B. Auftragsnummer).
.PARAMETER Maximalmenge
    Im Artikelstamm hinterlegte Maximalmenge; Standard 3. Getestet wird Maximalmenge + 1.
.PARAMETER NeuerEinzelpreis
    Bekannter Stammpreis des Artikels in der alternativen Preisliste.
.PARAMETER NeuePreisliste
    Andere Preisliste als 1; 0 bezeichnet Preisliste 10.
.PARAMETER OnReopen
    Optionaler Codeblock, der nach F10 denselben Auftrag mit derselben Position
    wieder öffnet. Ohne Codeblock erfolgt hier eine manuelle Aufforderung.
.PARAMETER Fall
    Einzelfall oder Liste von Fällen (1-12); Standard alle in dieser Reihenfolge.
.PARAMETER ProtokollPfad
    Übergeordnetes Verzeichnis für TXT, PNG und Ergebnis.csv.
.LINK
    Get-DLPScreenText
    Save-DLPDocumentationWindow
#>
Function Test-AufPosMenge {
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory=$true)] [ValidateRange(1,1000)] [Int]$Zeile,
        [Parameter(Mandatory=$true)] [Hashtable]$Spalten,
        [Parameter(Mandatory=$true)] [ValidateNotNullOrEmpty()] [String]$Artikelkennung,
        [Parameter(Mandatory=$true)] [ValidateNotNullOrEmpty()] [String]$Auftragskennung,
        [ValidateRange(3,999)] [Int]$Maximalmenge=3,
        [ValidatePattern('^[02-9]$')] [String]$NeuePreisliste='2',
        [Parameter(Mandatory=$true)] [Decimal]$NeuerEinzelpreis,
        [ValidateRange(1,12)] [Int[]]$Fall=(1..12),
        [ScriptBlock]$OnReopen,
        [String]$ProtokollPfad="$env:TEMP\DLP-AufPosTests",
        [Int]$PauseMilliseconds=300,
        [String]$App=$global:DlpAutoApp
    )

    $ErrorActionPreference = 'Stop'
    If (12 -in $Fall -and $Fall[-1] -ne 12) { throw 'Preislistenwechsel (Fall 12) zuletzt ausführen.' }
    foreach ($Name in 'Menge','EPreis','GPreis','Preisart') {
        If ($Spalten[$Name].Count -ne 2 -or $Spalten[$Name][0] -lt 1 -or $Spalten[$Name][1] -lt 1) {
            throw "Spaltenangabe für $Name fehlt oder ist ungültig."
        }
    }
    If ($NeuerEinzelpreis -eq 20) { throw 'Für den Preislistenwechsel einen anderen Preis als 20 vorgeben.' }
    $Protokoll = Join-Path $ProtokollPfad (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
    $null = New-Item -ItemType Directory -Path $Protokoll -Force
    $Kultur = [Globalization.CultureInfo]::InvariantCulture
    $Ergebnisse = @()
    $Anzahl = $null

    # Hilfsfunktionen sind nur innerhalb dieser Testfunktion sichtbar.
    Function Read-TestScreen ([String]$Tag) {
        Start-Sleep -Milliseconds $PauseMilliseconds
        $Datei = Join-Path $Protokoll ('{0:00}-{1}-{{n}}.txt' -f $Nr,$Tag)
        Get-DLPScreenText -Path $Datei -App $App
    }

    Function Read-Position ([String]$Screen) {
        $Zaehler = [regex]::Matches($Screen, '\[\s*(\d{1,3})\s*/\s*(\d{1,3})\s*\]')
        $Zeilen = $Screen -split '\r?\n'
        If ($Zaehler.Count -ne 1 -or $Zeilen.Count -lt $Zeile -or
            -not $Screen.Contains($Auftragskennung) -or
            -not $Zeilen[$Zeile-1].Contains($Artikelkennung) -or
            $Screen -match 'Bitte treffen Sie Ihre Auswahl mit den') {
            throw 'Testposition nicht eindeutig sichtbar oder Requester aktiv.'
        }
        $Text = $Zeilen[$Zeile-1]
        $Werte = @{}
        foreach ($Name in 'Menge','EPreis','GPreis','Preisart') {
            $Start = [Int]$Spalten[$Name][0] - 1
            $Laenge = [Int]$Spalten[$Name][1]
            # DeLaPro zeigt gewöhnlich den Dezimalpunkt; Komma ebenfalls zulassen.
            # Keine Tausendertrennzeichen akzeptieren (Testwerte sind klein).
            $Wert = $Text.Substring($Start,$Laenge).Trim()
            If ($Wert -notmatch '^-?\d+(?:[.,]\d+)?$') {
                throw "Feld $Name nicht numerisch: '$Wert'. Spalten prüfen."
            }
            $Werte[$Name] = [Decimal]::Parse($Wert.Replace(',','.'),$Kultur)
        }
        [PSCustomObject]@{
            Menge = $Werte.Menge; EPreis = $Werte.EPreis; GPreis = $Werte.GPreis
            Preisart = $Werte.Preisart
            Position = [Int]$Zaehler[0].Groups[1].Value
            Anzahl = [Int]$Zaehler[0].Groups[2].Value
        }
    }

    Function Select-TestField ([String]$Name) {
        $Vorher = Read-Position (Read-TestScreen 'VorAuswahl')
        If ($Vorher.Anzahl -ne $Anzahl) { throw 'Positionsanzahl wurde verändert.' }
        $null = Invoke-DLPTuiClick -Row $Zeile -Column $Spalten[$Name][0] -App $App
        $Screen = Read-TestScreen "Auswahl-$Name"
        $Pos = Read-Position $Screen
        $Status = @{
            Menge='Geben Sie hier die Menge ein'; EPreis='Geben Sie hier den Einzelpreis ein'
            Preisart='Geben Sie hier die Preisliste ein'
        }
        If ($Pos.Position -ne $Anzahl -or -not $Screen.Contains($Status[$Name])) {
            throw "Feld $Name wurde nicht in der letzten Testposition markiert."
        }
