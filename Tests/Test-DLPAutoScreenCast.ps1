# Standalone-Smoke-Test (kein Pester, keine DeLaPro-Installation erforderlich).
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'DLPAutoScreenCast.ps1')
Function Assert-True($Condition, [String]$Message) {
    If (-Not $Condition) { throw "TEST FEHLGESCHLAGEN: $Message" }
}
Function Assert-Throws([ScriptBlock]$Action, [String]$Message) {
    $Caught = $false
    Try { & $Action | Out-Null } Catch { $Caught = $true }
    Assert-True $Caught $Message
}
$Temp = Join-Path ([IO.Path]::GetTempPath()) ('DLPCastTest-' + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $Temp
Try {
    $First = Join-Path $Temp 'first.bil'
    $Second = Join-Path $Temp 'second.bil'
    $Bad = Join-Path $Temp 'bad.bil'
    # 2x2: A, CP850 ä, DOS-Pfeil rechts, Leerzeichen; optionales EOF.
    [IO.File]::WriteAllBytes($First, [Byte[]]@(65,0x1E,132,0x1E,26,0x8F,32,0x07,0x1A))
    [IO.File]::WriteAllBytes($Second, [Byte[]]@(66,0x1E,132,0x1E,26,0x8F,32,0x07))
    [IO.File]::WriteAllBytes($Bad, [Byte[]]@(65,7,32))
    $Esc = [String][Char]27
    $Ansi = Convert-DLPBilToAnsi -BilPath $First -Rows 2 -Columns 2 -IniPath ''
    Assert-True ($Ansi.Contains('Aä')) 'CP850 und Farblauf'
    Assert-True ($Ansi.Contains('→')) 'DOS-Steuerbyte als Grafikzeichen'
    Assert-True ($Ansi.Contains("$Esc[38;2;255;255;105;48;2;0;0;170m")) 'VGA-Farben / TrueColor'
    Assert-True ($Ansi.Contains("$Esc[2;1H")) 'Zeilenpositionierung'
    Assert-True ($Ansi.Contains("$Esc[?7l")) 'Autowrap aus'
    $Blink = Convert-DLPBilToAnsi -BilPath $First -Rows 2 -Columns 2 -IniPath '' -Blink
    Assert-True ($Blink.Contains("$Esc[38;2;255;255;255;48;2;0;0;0m")) 'Blinkbit statt Hintergrundintensität'
    $Ini = Join-Path $Temp 'DLP_MAIN.INI'
    [IO.File]::WriteAllText($Ini, "[VGAPalette]`ngrün=1,2,3`nblau=10,20,30", (Get-DLPCastEncoding))
    $Colors = @(Get-DLPCastPalette -IniPath $Ini)
    Assert-True ($Colors[2] -eq '#010203' -and $Colors[1] -eq '#0A141E') 'CP850-INI-Palette'
    Assert-Throws { Convert-DLPBilToAnsi -BilPath $Bad -Rows 2 -Columns 2 -IniPath '' } 'Ungültige BIL-Größe'
    $Out = Join-Path $Temp 'demo.cast'
    $Result = Convert-DLPBilToAsciicast -BilPath @($First,$Second) -Path $Out -Rows 2 -Columns 2 -IniPath '' -FrameIntervalSeconds 0.75 -FinalHoldSeconds 2 -Title 'Test'
    Assert-True ($Result -eq $Out) 'Ausgabepfad'
    $Lines = [IO.File]::ReadAllLines($Out)
    $Raw = [IO.File]::ReadAllBytes($Out)
    Assert-True ($Raw[0] -eq 123) 'UTF-8 ohne BOM'
    Assert-True ($Lines.Count -eq 4) 'Header + 2 Frames + Schlusszeit'
    $Header = ConvertFrom-Json -InputObject $Lines[0]
    Assert-True ($Header.version -eq 3 -and $Header.term.rows -eq 2 -and $Header.term.cols -eq 2) 'v3-Header'
    Assert-True (($Header.term.theme.palette -split ':')[1] -eq '#AA0000') 'ANSI-Farbreihenfolge'
    $Event1 = ConvertFrom-Json -InputObject $Lines[1]
    $Event2 = ConvertFrom-Json -InputObject $Lines[2]
    # Windows PS kann leere Arrayelemente beim Pipeline-Enumerieren verlieren.
    Assert-True ($Event1[0] -eq 0 -and $Event1[1] -eq 'o' -and $Event1[2] -ceq $Ansi) 'Erstes Event'
    Assert-True ($Event2[0] -eq 0.75 -and $Event2[2].Contains('Bä')) 'Zweites Event (relative Zeit)'
    Assert-Throws { Convert-DLPBilToAsciicast -BilPath $First -Path $Out -Rows 2 -Columns 2 -IniPath '' } 'Kein Überschreiben ohne Force'

    # Live-Zustandsmaschine mit Ersatz für Windows-Capture; keine Registry-Zugriffe.
    Function Save-DLPScreenCapture { throw 'Unerwarteter echter Capture-Aufruf' }
    Function Send-Key { Invoke-DLPScreenRecordingAfterKey }
    Function Test-DLPCastForeground { $true }
    $script:MockBytes = [IO.File]::ReadAllBytes($Second)
    $script:MockCalls = 0
    Function Read-DLPCastLiveBil($State) {
        $script:MockCalls++
        # Simuliert einen Send-Key-Aufruf während der Aufnahme.
        Invoke-DLPScreenRecordingAfterKey
        ,$script:MockBytes
    }
    $Live = Join-Path $Temp 'live.cast'
    Start-DLPScreenRecording -Path $Live -Rows 2 -Columns 2 -App 'Mock' -IniPath '' -SettleMilliseconds 0
    Assert-Throws { Start-DLPScreenRecording -Path $Live -App 'Mock' } 'Keine parallelen Recorder'
    Send-Key # gleiches Bild: keine Ausgabe
    $script:MockBytes = [Byte[]]@(67,0x1E,132,0x1E,26,0x8F,32,0x07)
    Send-Key # geändertes Bild: Ausgabe, aber kein rekursiver Capture
    Add-DLPScreenRecordingMarker -Text 'Kapitel'
    $null = Stop-DLPScreenRecording -FinalHoldSeconds 0
    $LiveLines = [IO.File]::ReadAllLines($Live)
    Assert-True ($script:MockCalls -eq 3) 'Rekursionsschutz'
    Assert-True ($LiveLines.Count -eq 5) 'Deduplikation, Marker, Stop'
    Assert-True ((ConvertFrom-Json $LiveLines[3])[1] -eq 'm') 'Kapitelmarker'
    Assert-True (-Not (Get-DLPCastState)) 'Recorder freigegeben'
    # Phase 2.1: Annotationen sind ohne Recorder wirkungslos.
    $Before = $script:MockCalls
    $NoOutput = @(
        Show-DLPScreenRecordingOverlay -Text 'Aus'
        Hide-DLPScreenRecordingOverlay
        Show-DLPScreenRecordingHighlight -Row 1 -Column 1 -Width 1
        Hide-DLPScreenRecordingHighlight
        Show-DLPScreenRecordingMedia -Path 'missing.pdf'
        Update-DLPScreenRecordingMedia -Page 2
        Hide-DLPScreenRecordingMedia
    )
    Assert-True ($NoOutput.Count -eq 0 -and $script:MockCalls -eq $Before) 'Annotationen ohne Recorder sind No-ops'
    $Assets = Join-Path $Temp 'assets'
    $null = New-Item -ItemType Directory -Path $Assets
    # Nur Referenztest: Dateiinhalt ist kein gültiges PDF und wird nicht gerendert.
    [IO.File]::WriteAllText((Join-Path $Assets 'Muster ä.pdf'), 'test fixture')
    $Extended = Join-Path $Temp 'extended.cast'
    Start-DLPScreenRecording -Path $Extended -Rows 2 -Columns 2 -App 'Mock' -IniPath '' -SettleMilliseconds 0
    $Before = $script:MockCalls
    $Text = "Feld `"Name`"`nÄnderung"
    Show-DLPScreenRecordingOverlay -Text $Text -Position top -DurationSeconds 3.5
    Show-DLPScreenRecordingHighlight -Row 2 -Column 1 -Width 2 -Height 1 -Text 'Feld' -Color '#00ff00' -DimOpacity 0.5
    Assert-Throws { Show-DLPScreenRecordingHighlight -Row 2 -Column 2 -Width 2 } 'Highlight außerhalb der Maske'
    Assert-Throws { Update-DLPScreenRecordingMedia -Page 2 } 'Kein aktives Medium'
    Assert-Throws { Show-DLPScreenRecordingMedia -Path '../secret.pdf' } 'Kein Pfad-Traversal'
    Assert-Throws { Show-DLPScreenRecordingMedia -Path 'https://example.org/a.pdf' } 'Keine externe URL'
    Assert-Throws { Show-DLPScreenRecordingMedia -Path 'assets/missing.pdf' } 'Fehlende Datei'
    Show-DLPScreenRecordingMedia -Path 'assets\Muster ä.pdf' -Page 1
    Assert-Throws { Update-DLPScreenRecordingMedia } 'Leeres Update'
    Update-DLPScreenRecordingMedia -Page 2 -Zoom 1.5
    Hide-DLPScreenRecordingMedia
    Hide-DLPScreenRecordingHighlight
    Hide-DLPScreenRecordingOverlay
    Assert-True ($script:MockCalls -eq $Before) 'DLP-Ereignisse verursachen keinen Capture'
    Add-DLPScreenRecordingMarker -Text 'Danach'
    $null = Stop-DLPScreenRecording -FinalHoldSeconds 0
    $ExtendedLines = [IO.File]::ReadAllLines($Extended)
    $ExtendedHeader = ConvertFrom-Json $ExtendedLines[0]
    Assert-True ($ExtendedHeader.dlp.version -eq 1) 'DLP-Header'
    Assert-True ($null -eq $Header.dlp) 'Offline-Cast bleibt ohne Erweiterung'
    Assert-True ($ExtendedLines.Count -eq 11) 'Header + Frame + 7 DLP-Events + Marker + Stop'
    $Payloads = @()
    For ($i=1; $i -lt $ExtendedLines.Count; $i++) {
        $Event = ConvertFrom-Json $ExtendedLines[$i]
        Assert-True ($Event[0] -ge 0) 'Nichtnegative Zeitdifferenz'
        If ($Event[1] -eq 'dlp') {
            Assert-True ($Event.Count -eq 3 -and $Event[2] -is [String]) 'DLP-Nutzdaten als JSON-String'
            $Payloads += (ConvertFrom-Json $Event[2])
        }
    }
    Assert-True ($Payloads.Count -eq 7) 'Sieben DLP-Ereignisse'
    Assert-True ($Payloads[0].action -eq 'overlay' -and $Payloads[0].visible -eq $true -and $Payloads[0].text -ceq $Text -and $Payloads[0].duration -eq 3.5 -and $Payloads[0].position -eq 'top') 'Overlay und JSON-Escaping'
    Assert-True ($Payloads[1].action -eq 'highlight' -and $Payloads[1].target -eq 'terminal' -and $Payloads[1].row -eq 2 -and $Payloads[1].column -eq 1 -and $Payloads[1].width -eq 2 -and $Payloads[1].height -eq 1 -and $Payloads[1].color -ceq '#00FF00' -and $Payloads[1].dimOpacity -eq 0.5) 'Highlight-Parameter'
    Assert-True ($Payloads[2].action -eq 'show' -and $Payloads[2].type -eq 'pdf' -and $Payloads[2].src -ceq 'assets/Muster%20%C3%A4.pdf' -and $Payloads[2].page -eq 1) 'PDF-Referenz und URL-Kodierung'
    Assert-True ($Payloads[3].action -eq 'update' -and $Payloads[3].page -eq 2 -and $Payloads[3].zoom -eq 1.5) 'Medien-Update'
    Assert-True ($Payloads[4].action -eq 'hide' -and $Payloads[5].action -eq 'highlight' -and $Payloads[5].visible -eq $false -and $Payloads[6].action -eq 'overlay' -and $Payloads[6].visible -eq $false) 'Unabhängige Ebenen ausblenden'
    Assert-True ((ConvertFrom-Json $ExtendedLines[9])[1] -eq 'm') 'Marker bleibt separater Ereignistyp'
    Write-Host 'Alle ScreenCast-Smoke-Tests erfolgreich.'
} Finally {
    If (Get-DLPCastState) { Stop-DLPScreenRecording -FinalHoldSeconds 0 | Out-Null }
    Remove-Item -LiteralPath $Temp -Recurse -Force
}
