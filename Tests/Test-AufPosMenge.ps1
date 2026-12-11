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
    }

    Function Enter-TestMenge ([String]$Wert, [Decimal]$Soll) {
        Select-TestField 'Menge'
        Send-Key -Keys $Wert
        $Screen = Read-TestScreen 'GET'
        $Pos = Read-Position $Screen
        If ($Screen -notmatch 'Geben Sie hier die gew.nschte Menge ein' -or $Pos.Menge -ne $Soll) {
            throw "Mengen-GET nicht wie erwartet: Soll $Soll, Ist $($Pos.Menge)."
        }
    }

    Function Confirm-TestDialog ([String]$Muster, [String]$Keys) {
        $Screen = Read-TestScreen 'Dialog'
        If ($Screen -notmatch $Muster) { throw "Erwarteter Dialog fehlt: $Muster" }
        Send-Key -Keys $Keys
    }

    Function Set-TestEPreis ([String]$Preis) {
        Select-TestField 'EPreis'
        Send-Key -Keys "${Preis}{ENTER}"
        $Screen = Read-TestScreen 'Preisdialog'
        If ($Screen -match 'Preis.nderung dauerhaft .bernehmen') {
            If ($Screen -notmatch 'nur f.r diesen Auftrag') { throw 'Lokale Preisübernahme nicht sichtbar.' }
            # Form_Requester / WaitButton: Rechts bleibt bei letzter Auswahl stehen.
            Send-Key -Keys '{RIGHT}{RIGHT}{ENTER}'
        }
    }

    $Nr = 0
    $Start = Read-Position (Read-TestScreen 'Start')
    $Anzahl = $Start.Anzahl
    If ($Anzahl -lt 2 -or $Start.Preisart -ne 1 -or $Start.Menge -ne 2 -or $Start.EPreis -ne 20 -or $Start.GPreis -ne 40) {
        throw 'Ausgangsdaten stimmen nicht: mindestens zwei Positionen, letzte Position 2 x 20 = 40, Preisliste 1.'
    }
    $Namen = @('RETURN','Maximalmenge','Dezimalmenge / ESC','Null / Ja','Null / Nein / 3',
               'GET / ESC','Pfeil ab','Mausrad auf','F10','Pulldownmenü','Einzelpreis','Preisliste')

    foreach ($Nr in $Fall) {
        $SollMenge = [Decimal]3
        $SollEP = [Decimal]20
        $SollPL = [Decimal]1
        $Ist = [PSCustomObject]@{ Menge=$null; EPreis=$null; GPreis=$null; Preisart=$null; Anzahl=$null }
        $Fehler = ''
        $Abbruch = $false
        Switch ($Nr) {
            2 { $SollMenge = $Maximalmenge + 1 }
            3 { $SollMenge = [Decimal]2.5 }
            4 { $SollMenge = 0 }
            6 { $SollMenge = 2 }
            11 { $SollMenge = 2; $SollEP = 30 }
            12 { $SollMenge = 2; $SollEP = $NeuerEinzelpreis; $SollPL = [Decimal]$NeuePreisliste }
        }
        $SollGP = $SollMenge * $SollEP
        Write-Host ('Test {0:00}: {1}' -f $Nr,$Namen[$Nr-1])
        Try {
            # Ausgangszustand über dieselbe UI wiederherstellen, nicht per DB-Zugriff.
            $Pos = Read-Position (Read-TestScreen 'VorReset')
            If ($Pos.Anzahl -ne $Anzahl -or $Pos.Preisart -ne 1) { throw 'Testdaten wurden strukturell verändert.' }
            If ($Pos.EPreis -ne 20) {
                Set-TestEPreis '20'
                $Pos = Read-Position (Read-TestScreen 'NachPreisReset')
            }
            If ($Pos.Menge -ne 2 -or $Pos.GPreis -ne 40) {
                Enter-TestMenge '2' 2
                Send-Key -Keys '{ENTER}'
            }
            $Pos = Read-Position (Read-TestScreen 'Basis')
            If ($Pos.Menge -ne 2 -or $Pos.EPreis -ne 20 -or $Pos.GPreis -ne 40 -or $Pos.Preisart -ne 1 -or $Pos.Anzahl -ne $Anzahl) {
                throw 'Ausgangszustand konnte nicht wiederhergestellt werden.'
            }

            Switch ($Nr) {
                1 { Enter-TestMenge '3' 3; Send-Key -Keys '{ENTER}' }
                2 {
                    Enter-TestMenge ([String]$SollMenge) $SollMenge
                    Send-Key -Keys '{ENTER}'
                    Confirm-TestDialog 'Ihre Mengeneingabe ist zu hoch' '{ESC}'
                }
                3 {
                    Enter-TestMenge '2,5' $SollMenge
                    Send-Key -Keys '{ENTER}'
                    Confirm-TestDialog 'gibt es seit neuestem' '{ESC}'
                }
                4 {
                    Enter-TestMenge '0' 0
                    Send-Key -Keys '{ENTER}'
                    Confirm-TestDialog 'Absicht mit der Menge\s*=\s*0' '{RIGHT}{ENTER}'
                }
                5 {
                    Enter-TestMenge '0' 0
                    Send-Key -Keys '{ENTER}'
                    Confirm-TestDialog 'Absicht mit der Menge\s*=\s*0' '{LEFT}{ENTER}'
                    $Screen = Read-TestScreen 'Nein'
                    If ($Screen -notmatch 'Geben Sie hier die gew.nschte Menge ein') { throw 'Nach Nein ist das Mengen-GET nicht mehr aktiv.' }
                    # Zurück an den Feldanfang, gesamten numerischen GET-Wert neu eingeben.
                    Send-Key -Keys '{HOME}3{ENTER}'
                }
                6 { Enter-TestMenge '3' 3; Send-Key -Keys '{ESC}' }
                7 {
                    Enter-TestMenge '3' 3
                    Send-Key -Keys '{DOWN}'
                    $Screen = Read-TestScreen 'NachDown'
                    If ($Screen -match 'Neue Position anh.ngen') { Send-Key -Keys '{RIGHT}{ENTER}' }
                }
                8 {
                    Enter-TestMenge '3' 3
                    $null = Set-DLPTuiMousePosition -Row $Zeile -Column $Spalten.Menge[0] -App $App
                    Invoke-MouseEvent -Button Wheel -Delta 120
                }
                9 {
                    Enter-TestMenge '3' 3
                    Send-Key -Keys '{F10}'
                    $null = Save-DLPDocumentationWindow -Path (Join-Path $Protokoll '09-NachF10.png') -App $App
                    If ($OnReopen) { $null = & $OnReopen }
                    else { $null = Read-Host 'Denselben Testauftrag erneut mit sichtbaren Positionen öffnen; dann hier ENTER' }
                }
                10 {
                    Enter-TestMenge '3' 3
                    $Screen = Read-TestScreen 'VorMenue'
                    $Menue = [regex]::Match(($Screen -split '\r?\n')[1],'Optionen')
                    If (-not $Menue.Success) { throw 'Pulldownmenü Optionen fehlt in Bildschirmzeile 2.' }
                    $null = Invoke-DLPTuiClick -Row 2 -Column ($Menue.Index + 1) -App $App
                    # GetPDAction -> GetEvent -> INKEY, kein SETKEY; daher kein TXT im offenen Menü.
                    $null = Save-DLPDocumentationWindow -Path (Join-Path $Protokoll '10-Pulldown.png') -App $App
                    Send-Key -Keys '{ESC}'
                }
                11 { Set-TestEPreis '30' }
                12 {
                    Select-TestField 'Preisart'
                    # Absichtlich nur die Ziffer, KEIN zusätzliches ENTER.
                    Send-Key -Keys $NeuePreisliste
                }
            }

            $SollGP = $SollMenge * $SollEP
            $Screen = Read-TestScreen 'Ergebnis'
            $Ist = Read-Position $Screen
            If ($Screen -match 'Geben Sie hier die gew.nschte Menge ein') { throw 'Mengen-GET wurde nicht verlassen.' }
            If ($Ist.Anzahl -ne $Anzahl) { $Abbruch = $true; $Fehler = 'Positionsanzahl verändert.' }
            If ($Ist.Menge -ne $SollMenge -or $Ist.EPreis -ne $SollEP -or $Ist.GPreis -ne $SollGP -or $Ist.Preisart -ne $SollPL) {
                $Fehler += ' Soll-/Ist-Abweichung.'
            }
        } Catch {
            $Fehler = $_.Exception.Message
            $Abbruch = $true  # Keine weiteren Tasten in unbekannte Masken senden.
            Try { $null = Save-DLPDocumentationWindow -Path (Join-Path $Protokoll ('{0:00}-Fehler.png' -f $Nr)) -App $App } Catch {}
        }
        $Ergebnis = [PSCustomObject]@{
            Fall=$Nr; Test=$Namen[$Nr-1]; OK=([String]::IsNullOrEmpty($Fehler))
            MengeSoll=$SollMenge; MengeIst=$Ist.Menge; EPreisSoll=$SollEP; EPreisIst=$Ist.EPreis
            GPreisSoll=$SollGP; GPreisIst=$Ist.GPreis; PreisartSoll=$SollPL; PreisartIst=$Ist.Preisart
            AnzahlSoll=$Anzahl; AnzahlIst=$Ist.Anzahl; Fehler=$Fehler
        }
        $Ergebnisse += $Ergebnis
        $Ergebnisse | Export-Csv -LiteralPath (Join-Path $Protokoll 'Ergebnis.csv') -NoTypeInformation -Encoding UTF8 -Delimiter ';'
        If ($Ergebnis.OK) { Write-Host 'OK' -ForegroundColor Green }
        else { Write-Host "FEHLER: $Fehler" -ForegroundColor Red }
        If ($Abbruch) { Write-Warning 'Testreihe abgebrochen. Ausgangszustand vor Wiederholung manuell prüfen.'; break }
    }
    Write-Host "Protokoll: $Protokoll"
    $Ergebnisse
}
