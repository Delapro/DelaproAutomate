<#
.SYNOPSIS
    Testet die inkrementelle und datensatzbezogene Suche in der Kundenverwaltung.
.DESCRIPTION
    Nur in einem isolierten Testmandanten ohne produktive Daten ausführen!
    Startpunkt: Hauptmenü oder Kundenübersicht, mit vollen Kundenrechten.
    Die Testkunden werden über New-Kunde angelegt und am Vornamen DLPTEST
    sowie Nummer und Name erkannt. Fremde Kunden führen zum Abbruch.
    Die Kundenverwaltung wird vor jedem Fall neu geöffnet (Namensindex).
    F4 liest die aktuelle Nummer und den Namen; ESC schließt ohne Eingabe.
    TXT-Exporte erfolgen erst nach der vollständigen schnellen Tastensequenz.
    Soll-/Ist-Abweichungen werden protokolliert; unbekannte Masken führen
    zum sofortigen Abbruch ohne weitere Tasteneingaben.
.PARAMETER Testmandant
    Bestätigt ausdrücklich, dass DeLaPro einen isolierten Testbestand verwendet.
    Die tatsächliche Mandantenzuordnung kann per UI nicht verifiziert werden.
.PARAMETER TestdatenAnlegen
    Legt fehlende Testkunden an. Vorhandene passende Testkunden bleiben erhalten.
.PARAMETER TestdatenLoeschen
    Löscht nach fehlerfreiem Testlauf ausschließlich die identifizierten Testkunden
    über F5. Nur in einem isolierten, exklusiv verwendeten Testmandanten!
.PARAMETER Fall
    Einzelfall oder Liste (1-33); Standard alle.
.PARAMETER ProtokollPfad
    Übergeordnetes Verzeichnis für TXT, PNG und Ergebnis.csv.
.PARAMETER PauseMilliseconds
    Wartezeit vor Bildschirmabfragen (nicht zwischen schnellen Zeichen).
.PARAMETER SuchPauseMilliseconds
    Eingabepause für langsame Sequenzen, mindestens 500 ms.
.EXAMPLE
    Test-KunInkrSuche -Testmandant -TestdatenAnlegen
.EXAMPLE
    Test-KunInkrSuche -Testmandant -Fall 5,6,7,8,9,10
.EXAMPLE
    Test-KunInkrSuche -Testmandant -TestdatenAnlegen -TestdatenLoeschen
.LINK
    Test-AufPosMenge
    New-Kunde
    Save-DLPScreenCapture
#>
Function Test-KunInkrSuche {
    [CmdletBinding()]
    Param(
        [Switch]$Testmandant,
        [Switch]$TestdatenAnlegen,
        [Switch]$TestdatenLoeschen,
        [ValidateRange(1,33)] [Int[]]$Fall=(1..33),
        [String]$ProtokollPfad="$env:TEMP\DLP-KunInkrTests",
        [ValidateRange(100,10000)] [Int]$PauseMilliseconds=300,
        [ValidateRange(500,10000)] [Int]$SuchPauseMilliseconds=650,
        [String]$App=$global:DlpAutoApp
    )

    $ErrorActionPreference = 'Stop'
    If (-not $Testmandant) { throw 'Nur im isolierten Testmandanten: -Testmandant ausdrücklich angeben.' }
    foreach ($Befehl in 'Select-App','Send-Key','Enter-Kunde','Exit-Kunde','New-Kunde','Save-DLPScreenCapture','Save-DLPDocumentationWindow') {
        If (-not (Get-Command $Befehl -ErrorAction SilentlyContinue)) { throw "DelaproAutomate-Funktion fehlt: $Befehl" }
    }
    If (-not $App) { throw 'Initialize-Automation ausführen oder -App angeben.' }
    $Protokoll = Join-Path $ProtokollPfad (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
    $null = New-Item -ItemType Directory -Path $Protokoll -Force
    $ErgebnisDatei = Join-Path $Protokoll 'Ergebnis.csv'
    $Ergebnisse = @()
    $Nr = 0
    $Abbruch = $false
    $Kennung = 'DLPTEST'
    $Kunden = [Ordered]@{
        '1'='Maier'; '2'='Abele'; '3'='Zebra'; '10'='Mayer'; '11'='Meier'
        '12'='Meyer'; '13'='Müller'; '100'='Otto'; '111'='Schmidt'
        '122'='Schneider'; '123'='Weber'
    }

    # Sollwerte bewusst fest vorgeben, nicht aus JumpIncrToKey ableiten.
    # Tastenfelder enthalten je einen schnellen Send-Key-Aufruf.
    # Mehrere Felder bedeuten eine bewusste Eingabepause dazwischen.
    $Faelle = @(
        @{Name='Einzelziffer';                 Tasten=@('1');          Soll=1}
        @{Name='Zweistellige Nummer';         Tasten=@('12');         Soll=12}
        @{Name='Dreistellige Nummer';         Tasten=@('123');        Soll=123}
        @{Name='Doppelte Folgeziffer';        Tasten=@('122');        Soll=122}
        @{Name='Zweimal gleiche Ziffer';      Tasten=@('11');         Soll=10}
        @{Name='Dreimal gleiche Ziffer';      Tasten=@('111');        Soll=11}
        @{Name='Viermal gleiche Ziffer';      Tasten=@('1111');       Soll=12}
        @{Name='Blättern / inkrementell';     Tasten=@('1112');       Soll=12}
        @{Name='Letzter Treffer Nummer';      Tasten=@('111111111');  Soll=123}
        @{Name='Umlauf Nummer';               Tasten=@('1111111111'); Soll=1}
        @{Name='Einzelbuchstabe';             Tasten=@('M');          Soll=1}
        @{Name='Zweimal gleicher Buchstabe';  Tasten=@('MM');         Soll=10}
        @{Name='Dreimal gleicher Buchstabe';  Tasten=@('MMM');        Soll=11}
        @{Name='Inkrementeller Name';         Tasten=@('MEI');        Soll=11}
        @{Name='Blättern / Name';             Tasten=@('MMMEI');      Soll=11}
        @{Name='Umlaut / Doppelbuchstabe';    Tasten=@('MÜLLER');     Soll=13}
        @{Name='Doppelbuchstabe';             Tasten=@('OTTO');       Soll=100}
        @{Name='Nummer / Name';               Tasten=@('123M');       Soll=1}
        @{Name='Name / Nummer';               Tasten=@('MEI123');     Soll=123}
        @{Name='Pause zwischen Ziffern';      Tasten=@('1','2');      Soll=2}
        @{Name='Pause zwischen Buchstaben';   Tasten=@('M','M');      Soll=10}
        @{Name='Fehltreffer Name';            Tasten=@('MEIX');       Soll=11}
        @{Name='Fortsetzen nach Fehltreffer'; Tasten=@('MEXY');       Soll=12}
        @{Name='Nicht vorhandene Nummer';     Tasten=@('1234');       Soll=123}
        @{Name='Kein Treffer';               Tasten=@('999');        Soll=2}
        @{Name='Navigation beendet Suche';    Tasten=@('ME{DOWN}M');  Soll=13}
        @{Name='Kleinbuchstaben';             Tasten=@('mei');        Soll=11}
        @{Name='Nummernindex / Listenanfang'; Tasten=@('12^{PGUP}');  Soll=1}
        @{Name='Namensindex / Listenanfang';  Tasten=@('12M^{PGUP}'); Soll=2}
        @{Name='Umlauf Name';                 Tasten=@('MMMMMM');     Soll=1}
        @{Name='Fortsetzen Nummer';           Tasten=@('1293');       Soll=123}
        @{Name='F3-Suche';                    Tasten=@('F3: Schneider'); Soll=122; F3=$true}
        @{Name='Pause nach Suchstring';       Tasten=@('MEI','O');    Soll=100}
    )

    # Hilfsfunktionen sind nur innerhalb dieser Testfunktion sichtbar.
    Function Read-TestScreen ([String]$Tag) {
        Start-Sleep -Milliseconds $PauseMilliseconds
        $Datei = Join-Path $Protokoll ('{0:00}-{1}-{{n}}.txt' -f $Nr,$Tag)
        # Save-DLPScreenCapture ist im aktuellen DLPAutoCommon.PS1 vorhanden.
        # TXT ist laut DLPAutoCommon.PS1 UTF-8. Keine Auswertung von BIL-Farben nötig.
        $Datei = Save-DLPScreenCapture -Path $Datei -App $App
        [IO.File]::ReadAllText($Datei, [Text.Encoding]::UTF8)
    }

    Function Assert-Kundenuebersicht ([String]$Screen) {
        If ($Screen -notmatch 'Kundenverwaltung' -or
            $Screen -notmatch 'Anlege[n]?[^\r\n]{0,4}Suchen[^\r\n]{0,4}Ändern' -or
            $Screen -match 'Kundendaten ändern|Kunde anlegen|Kundenparameter|Kunde suchen|gefundene Positionen|Bitte treffen Sie Ihre Auswahl mit den|Kunde wirklich löschen\?|Änderungen verwerfen\?') {
            throw 'Kundenübersicht nicht eindeutig aktiv. TXT/PNG prüfen.'
        }
    }

    Function Assert-Hauptmenue ([String]$Screen) {
        If ($Screen -notmatch 'Bitte wählen Sie eines der unten stehenden Module aus' -or
            $Screen -notmatch 'Kunden[v]?[^\r\n]{0,4}Auftra[g]?' -or $Screen -match 'Kundenverwaltung|Kunde anlegen|Kundendaten ändern|Bitte treffen Sie Ihre Auswahl mit den') {
            throw 'Hauptmenü nicht eindeutig aktiv. TXT/PNG prüfen.'
        }
    }

    Function Read-Kundenfeld ([String]$Screen, [String]$Feld) {
        # KUN_Edit: SAY Kundennummer / Vorname / Name, danach das GET.
        # Rahmenzeichen aus dem TXT-Export begrenzen das Feld; Name2 wird
        # durch den notwendigen Abstand nach Name ausdrücklich ausgeschlossen.
        $Muster = '(?m)(?:^|[│║|])[ \t]*' + [regex]::Escape($Feld) + '[ \t]+(?<Wert>[^│║|\r\n]*)'
        $Treffer = [regex]::Matches($Screen,$Muster)
        If ($Treffer.Count -ne 1) { throw "Kundenfeld '$Feld' nicht eindeutig lesbar." }
        $Treffer[0].Groups['Wert'].Value.Trim()
    }

    Function Read-Kundenmaske ([String]$Screen, [String]$Titel) {
        If (-not $Screen.Contains($Titel) -or $Screen -match 'Bitte treffen Sie Ihre Auswahl mit den|bereits vergeben|Änderungen verwerfen\?|Ungültige Kundennummer') {
            throw "Erwartete Maske fehlt: $Titel"
        }
        $Nummer = Read-Kundenfeld $Screen 'Kundennummer'
        If ($Nummer -notmatch '^\d{1,5}$' -or [Int]$Nummer -lt 1) { throw "Ungültige Kundennummer im TXT: '$Nummer'" }
        [PSCustomObject]@{
            Nummer=[Int]$Nummer
            Vorname=(Read-Kundenfeld $Screen 'Vorname')
            Name=(Read-Kundenfeld $Screen 'Name')
        }
    }

    Function Assert-Testkunde ($Kunde) {
        $Nummer = [String]$Kunde.Nummer
        If (-not $Kunden.Contains($Nummer) -or $Kunde.Name -cne $Kunden[$Nummer] -or $Kunde.Vorname -cne $Kennung) {
            throw "Fremder oder abweichender Kunde Nr. $Nummer. Keine weiteren Änderungen!"
        }
    }

    Function Read-AktuellerKunde ([String]$Tag, [Switch]$LeerErlaubt) {
        # Vor F4 und nach ESC die Übersicht prüfen. Keine blinden Tastenfolgen.
        Assert-Kundenuebersicht (Read-TestScreen "$Tag-Uebersicht")
        Send-Key -Keys '{F4}'
        $Screen = Read-TestScreen "$Tag-Kunde"
        If ($LeerErlaubt -and $Screen -match 'Es mu[ßs]+ zuerst ein Kunde angelegt werden' -and
            $Screen -notmatch 'Kundendaten ändern|Kunde anlegen' -and $Screen -match 'Weiter') {
            Send-Key -Keys '{ENTER}'
            Assert-Kundenuebersicht (Read-TestScreen "$Tag-Leer")
            Return $null
        }
        $Kunde = Read-Kundenmaske $Screen 'Kundendaten ändern'
        Send-Key -Keys '{ESC}'
        Assert-Kundenuebersicht (Read-TestScreen "$Tag-Zurueck")
        $Kunde
    }

    Function Read-Testbestand ([String]$Tag) {
        # Den sichtbaren Bestand unabhängig von der zu testenden Suche prüfen.
        # Listenanfang/-ende über DispatchTBKey (STRG+PGUP/PGDN), dann DOWN.
        # Die F4-Maske ermöglicht die Identifikation auch bei anderen Browse-Spalten.
        Assert-Kundenuebersicht (Read-TestScreen "$Tag-Start")
        Send-Key -Keys '^{PGUP}'
        $Kunde = Read-AktuellerKunde "$Tag-Top" -LeerErlaubt
        $Bestand = @{}
        If ($null -eq $Kunde) { Return $Bestand }
        Assert-Testkunde $Kunde
        $Erster = $Kunde
        Send-Key -Keys '^{PGDN}'
        $Letzter = Read-AktuellerKunde "$Tag-Bottom"
        Assert-Testkunde $Letzter
        Send-Key -Keys '^{PGUP}'
        $Kunde = Read-AktuellerKunde "$Tag-Top2"
        If ($Kunde.Nummer -ne $Erster.Nummer) { throw 'Listenanfang nicht reproduzierbar.' }
        For ($I=0; $I -le $Kunden.Count; $I++) {
            Assert-Testkunde $Kunde
            $Nummer = [String]$Kunde.Nummer
            If ($Bestand.ContainsKey($Nummer)) { throw 'Kundenliste enthält eine unerwartete Wiederholung.' }
            $Bestand[$Nummer] = $Kunde
            If ($Kunde.Nummer -eq $Letzter.Nummer) {
                Send-Key -Keys '{DOWN}'
                $Ende = Read-AktuellerKunde "$Tag-Ende"
                Assert-Testkunde $Ende
                If ($Ende.Nummer -ne $Kunde.Nummer) { throw 'Listenende nicht eindeutig erreicht.' }
                Return $Bestand
            }
            Send-Key -Keys '{DOWN}'
            $Kunde = Read-AktuellerKunde "$Tag-Next"
        }
        throw 'Mehr Kunden als im Testbestand vorgesehen oder Listenende nicht erreichbar.'
    }

    Function Reset-TestStart {
        Assert-Kundenuebersicht (Read-TestScreen 'VorReset')
        Exit-Kunde
        Assert-Hauptmenue (Read-TestScreen 'Hauptmenue')
        Enter-Kunde
        Assert-Kundenuebersicht (Read-TestScreen 'NeuGeoeffnet')
        # KUN_BearbeiteKunde: SET ORDER TO K_IND_NAME; GO TOP.
        $Kunde = Read-AktuellerKunde 'Basis'
        Assert-Testkunde $Kunde
        If ($Kunde.Nummer -ne 2) { throw 'Ausgangsposition Abele (2) nicht erreicht.' }
    }

    Function Invoke-TestF3 {
        Send-Key -Keys '{F3}'
        $Screen = Read-TestScreen 'F3-Kriterium'
        If ($Screen -notmatch 'Kunde suchen' -or $Screen -notmatch 'Name/Nr:') { throw 'F3-Suchmaske fehlt.' }
        Send-Key -Keys 'Schneider{ENTER}'
        $Screen = Read-TestScreen 'F3-Treffer'
        If ($Screen -notmatch 'gefundene Positionen' -or $Screen -notmatch 'Schneider' -or
            $Screen -match 'Suche abgebrochen|keine zutreffenden|Bitte treffen Sie Ihre Auswahl mit den') { throw 'F3-Trefferliste fehlt.' }
        Send-Key -Keys '{ENTER}'
        Assert-Kundenuebersicht (Read-TestScreen 'F3-Uebernommen')
    }

    $OldApp = $global:DlpAutoApp
    $OldSendKeySleep = $global:DlpAutoSendKeySleep
    Try {
        $global:DlpAutoApp = $App
        $global:DlpAutoSendKeySleep = 10
        If (@(Get-Process | Where-Object { $_.MainWindowTitle -eq $App -and $_.MainWindowHandle -ne 0 }).Count -ne 1) {
            throw 'Genau ein DeLaPro-Fenster mit dem angegebenen Titel muss geöffnet sein.'
        }
        If (-not (Select-App -App $App)) { throw 'DeLaPro konnte nicht aktiviert werden.' }
        $Screen = Read-TestScreen 'Start'
        If ($Screen -notmatch 'Kundenverwaltung') {
            Assert-Hauptmenue $Screen
            Enter-Kunde
            $Screen = Read-TestScreen 'Kundenverwaltung'
        }
        Assert-Kundenuebersicht $Screen
        $Bestand = Read-Testbestand 'VorAnlage'
        If ($Bestand.Count -ne $Kunden.Count -and -not $TestdatenAnlegen) {
            throw 'Testbestand unvollständig. -TestdatenAnlegen angeben.'
        }
        If ($TestdatenAnlegen) {
            foreach ($Nummer in $Kunden.Keys) {
                If ($Bestand.ContainsKey($Nummer)) { Continue }
                $SollName = $Kunden[$Nummer]
                Write-Host "Testkunde anlegen: $Nummer $SollName"
                Assert-Kundenuebersicht (Read-TestScreen "Anlage-$Nummer-Vorher")
                # Vor den weiteren Tasten von New-Kunde jede Seite verifizieren.
                $null = New-Kunde -KunNummer $Nummer -KunVorname $Kennung -KunName $SollName `
                    -OnFirstPage {
                        $Kunde = Read-Kundenmaske (Read-TestScreen "Anlage-$Nummer-Seite1") 'Kunde anlegen'
                        Assert-Testkunde $Kunde
                        If ($Kunde.Nummer -ne [Int]$Nummer) { throw 'Falsche Kundennummer bei Neuanlage.' }
                    } -OnSecondPage {
                        If ((Read-TestScreen "Anlage-$Nummer-Seite2") -notmatch 'Kundenparameter \(2\. Seite\)') { throw 'Kundenseite 2 fehlt.' }
                    } -OnThirdPage {
                        If ((Read-TestScreen "Anlage-$Nummer-Seite3") -notmatch 'Kundenparameter \(3\. Seite\)') { throw 'Kundenseite 3 fehlt.' }
                    } -OnFourthPage {
                        If ((Read-TestScreen "Anlage-$Nummer-Seite4") -notmatch 'Kundenparameter \(4\. Seite') { throw 'Kundenseite 4 fehlt.' }
                    } -OnSaved {
                        Assert-Kundenuebersicht (Read-TestScreen "Anlage-$Nummer-Gespeichert")
                    }
                $Kunde = Read-AktuellerKunde "Anlage-$Nummer-Kontrolle"
                Assert-Testkunde $Kunde
                If ($Kunde.Nummer -ne [Int]$Nummer) { throw 'Neu angelegter Kunde nicht eindeutig bestätigt.' }
            }
            $Bestand = Read-Testbestand 'NachAnlage'
        }
        If ($Bestand.Count -ne $Kunden.Count) { throw 'Testbestand nicht vollständig.' }

        foreach ($Nr in $Fall) {
            $Test = $Faelle[$Nr-1]
            $Ist = $null
            $Fehler = ''
            $SollName = $Kunden[[String]$Test.Soll]
            Write-Host ('Test {0:00}: {1}' -f $Nr,$Test.Name)
            Try {
                Reset-TestStart
                If ($Test.F3) {
                    Invoke-TestF3
                } else {
                    # Genau ein Send-Key pro schneller Folge. Dazwischen weder
                    # F4 noch TXT-Abfrage; langsam nur bei getrennten Gruppen.
                    For ($I=0; $I -lt $Test.Tasten.Count; $I++) {
                        If ($I -gt 0) { Start-Sleep -Milliseconds $SuchPauseMilliseconds }
                        Send-Key -Keys $Test.Tasten[$I]
                    }
                }
                $Ist = Read-AktuellerKunde 'Ergebnis'
                Assert-Testkunde $Ist
                If ($Ist.Nummer -ne $Test.Soll -or $Ist.Name -cne $SollName) { $Fehler = 'Soll-/Ist-Abweichung.' }
            } Catch {
                $Fehler = $_.Exception.Message
                $Abbruch = $true
            }
            $Ergebnis = [PSCustomObject]@{
                Fall=$Nr; Test=$Test.Name; Eingabe=($Test.Tasten -join ' | Pause | ')
                OK=([String]::IsNullOrEmpty($Fehler)); NummerSoll=$Test.Soll
                NummerIst=$Ist.Nummer; NameSoll=$SollName; NameIst=$Ist.Name; Fehler=$Fehler
            }
            $Ergebnisse += $Ergebnis
            $Ergebnisse | Export-Csv -LiteralPath $ErgebnisDatei -NoTypeInformation -Encoding UTF8 -Delimiter ';'
            If ($Ergebnis.OK) { Write-Host 'OK' -ForegroundColor Green }
            else {
                Write-Host "FEHLER: $Fehler" -ForegroundColor Red
                Try { $null = Save-DLPDocumentationWindow -Path (Join-Path $Protokoll ('{0:00}-Fehler.png' -f $Nr)) -App $App } Catch {}
            }
            If ($Abbruch) { Write-Warning 'Testreihe abgebrochen. Keine weiteren Tasten senden; Maskenzustand manuell prüfen.'; break }
        }

        # Automatisches Löschen ist ausdrücklich optional und nur bei fehlerfreiem
        # Testlauf zulässig. Keine Löschversuche bei unbekannten Masken.
        If ($TestdatenLoeschen -and -not $Abbruch -and -not ($Ergebnisse | Where-Object { -not $_.OK })) {
            $Nr = 0
            $Bestand = Read-Testbestand 'VorLoeschen'
            If ($Bestand.Count -ne $Kunden.Count) { throw 'Testbestand vor Löschung verändert.' }
            For ($I=0; $I -lt $Kunden.Count; $I++) {
                Send-Key -Keys '^{PGUP}'
                $Kunde = Read-AktuellerKunde 'Loeschkontrolle'
                Assert-Testkunde $Kunde
                $Nummer = $Kunde.Nummer
                Send-Key -Keys '{F5}'
                $Screen = Read-TestScreen "Loeschen-$Nummer-Dialog"
                If ($Screen -notmatch 'Kunde wirklich löschen\?' -or $Screen -notmatch '\bNein\b' -or $Screen -notmatch '\bJa\b') { throw 'Erwarteter Löschdialog fehlt.' }
                Send-Key -Keys '{RIGHT}{ENTER}'
                $Screen = Read-TestScreen "Loeschen-$Nummer-Ergebnis"
                If ($Screen -notmatch 'Kunde wurde gelöscht\.') { throw 'Löschung nicht bestätigt; möglicherweise ist ein Auftrag zugeordnet.' }
                Send-Key -Keys '{ENTER}'
                Assert-Kundenuebersicht (Read-TestScreen "Loeschen-$Nummer-Zurueck")
                Write-Host "Testkunde $Nummer gelöscht."
            }
            $Bestand = Read-Testbestand 'NachLoeschen'
            If ($Bestand.Count -ne 0) { throw 'Testbestand nach Löschung nicht leer.' }
        } ElseIf ($TestdatenLoeschen) {
            Write-Warning 'Testkunden bleiben wegen Testfehlern erhalten.'
        }
        If (-not $Abbruch) {
            Assert-Kundenuebersicht (Read-TestScreen 'Ende')
            Exit-Kunde
            Assert-Hauptmenue (Read-TestScreen 'Hauptmenue-Ende')
        }
    } Catch {
        $Fehler = $_.Exception.Message
        $Fehler | Set-Content -LiteralPath (Join-Path $Protokoll 'Abbruch.txt') -Encoding UTF8
        Try { $null = Save-DLPDocumentationWindow -Path (Join-Path $Protokoll 'Abbruch.png') -App $App } Catch {}
        Write-Warning "Abbruch: $Fehler. Keine weiteren Tasten senden. Protokoll: $Protokoll"
        throw
    } Finally {
        $global:DlpAutoApp = $OldApp
        $global:DlpAutoSendKeySleep = $OldSendKeySleep
    }
    Write-Host "Protokoll: $Protokoll"
    $Ergebnisse
}
