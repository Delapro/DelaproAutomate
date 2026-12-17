<#
.SYNOPSIS
    DeLaPro-Bildschirmmasken als ANSI bzw. asciicast v3 exportieren und aufzeichnen.
.DESCRIPTION
    Windows PowerShell 5.1 / PowerShell 7; Live-Aufnahme benötigt DLPAutoCommon.PS1
    und ein laufendes DeLaPro. Offline-Konvertierung benötigt kein DeLaPro.
    Vollbilder, keine Tastaturereignisse. BIL: CP850, Zeichen/Attribut je Zelle.
    MIT-Lizenz wie DelaproAutomate. Farbvorgaben analog DLPAutoScreenSvg.ps1.
#>

Function Get-DLPCastEncoding {
    Try { [Text.Encoding]::GetEncoding(850) }
    Catch {
        [Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)
        [Text.Encoding]::GetEncoding(850)
    }
}

Function Get-DLPCastPalette {
    Param([String]$IniPath, [String[]]$Palette)
    If (-Not $Palette) {
        $Palette = @('#000000','#0000AA','#00AA00','#00AAAA',
                     '#AA0000','#AA00AA','#AA5500','#DCDCDC',
                     '#808080','#448CFF','#55FF55','#55FFFF',
                     '#FF7864','#FF55FF','#FFFF69','#FFFFFF')
        $Names = @('schwarz','blau','grün','türkis','rot','lila','braun','grau',
                   'dunkelgrau','hellblau','hellgrün','helltürkis','hellrot','hellila','gelb','weiß')
        If ($IniPath -and (Test-Path -LiteralPath $IniPath -PathType Leaf)) {
            $File = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($IniPath)
            $InSection = $false
            $Seen = @{}
            foreach ($Line in [IO.File]::ReadAllLines($File, (Get-DLPCastEncoding))) {
                If ($Line -match '^\s*\[([^\]]+)\]') {
                    $InSection = $Matches[1] -ieq 'VGAPalette'
                } ElseIf ($InSection -and $Line -match '^\s*([^=]+?)\s*=\s*(.*?)\s*$') {
                    $Name = $Matches[1].Trim().ToLowerInvariant()
                    $Value = $Matches[2]
                    $Index = [Array]::IndexOf($Names, $Name)
                    If ($Index -lt 0 -or $Seen.ContainsKey($Name)) { Continue }
                    If ($Value -notmatch '^(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})$') {
                        throw "Ungültiger RGB-Wert: $Name=$Value"
                    }
                    $R = [Int]$Matches[1]; $G = [Int]$Matches[2]; $B = [Int]$Matches[3]
                    If ($R -gt 255 -or $G -gt 255 -or $B -gt 255) { throw "Ungültiger RGB-Wert: $Name=$Value" }
                    $Palette[$Index] = '#{0:X2}{1:X2}{2:X2}' -f $R,$G,$B
                    $Seen[$Name] = $true
                }
            }
        }
    }
    If ($Palette.Count -ne 16 -or ($Palette | Where-Object { $_ -notmatch '^#[0-9A-Fa-f]{6}$' })) {
        throw 'Palette muss aus 16 RGB-Farben im Format #RRGGBB bestehen.'
    }
    $Palette
}

Function Read-DLPCastBil {
    Param([String]$BilPath, [Int]$Rows, [Int]$Columns)
    $File = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BilPath)
    $Bytes = [IO.File]::ReadAllBytes($File)
    $Size = 2 * $Rows * $Columns
    If ($Bytes.Length -eq ($Size + 1) -and $Bytes[$Size] -eq 0x1A) {
        [Byte[]]$Bytes = $Bytes[0..($Size-1)]
    }
    If ($Bytes.Length -ne $Size) { throw "Ungültige BIL-Größe: $($Bytes.Length), erwartet $Size Bytes (+ optionales EOF)." }
    # Byte-Array als einzelnes Objekt zurückgeben.
    ,$Bytes
}

Function Convert-DLPCastBytesToAnsi {
    Param([Byte[]]$Bytes, [Int]$Rows, [Int]$Columns, [String[]]$Palette, [Switch]$Blink)
    $Esc = [String][Char]27
    $Encoding = Get-DLPCastEncoding
    $DosSymbols = ' ☺☻♥♦♣♠•◘○◙♂♀♪♫☼►◄↕‼¶§▬↨↑↓→←∟↔▲▼'
    $Chars = New-Object 'Char[]' 256
    For ($i=0; $i -lt 256; $i++) {
        If ($i -lt 32) { $Chars[$i] = $DosSymbols[$i] }
        ElseIf ($i -eq 127) { $Chars[$i] = [Char]0x2302 }
        Else { $Chars[$i] = $Encoding.GetChars([Byte[]]@($i))[0] }
    }
    # Explizite RGB-Farben: auch bei einem anderen Player-Theme korrekt.
    $Rgb = @($Palette | ForEach-Object {
        '{0};{1};{2}' -f [Convert]::ToInt32($_.Substring(1,2),16),[Convert]::ToInt32($_.Substring(3,2),16),[Convert]::ToInt32($_.Substring(5,2),16)
    })
    $Builder = New-Object Text.StringBuilder
    # Cursor ausblenden, automatische Zeilenumbrüche unterdrücken (letzte Zelle).
    $null = $Builder.Append("$Esc[0m$Esc[?25l$Esc[?7l$Esc[2J")
    $Previous = -1
    For ($Row=0; $Row -lt $Rows; $Row++) {
        $null = $Builder.Append("$Esc[$($Row+1);1H")
        For ($Column=0; $Column -lt $Columns; $Column++) {
            $Offset = 2 * ($Row * $Columns + $Column)
            $Attribute = [Int]$Bytes[$Offset+1]
            If ($Previous -ne $Attribute) {
                $Fg = $Attribute -band 15
                $Bg = ($Attribute -shr 4) -band 15
                If ($Blink) {
                    $Bg = $Bg -band 7
                    # Wie SVG: Text bleibt sichtbar; optionales echtes Blinken
                    # ist zwischen Playern nicht zuverlässig reproduzierbar.
                }
                $null = $Builder.Append("$Esc[38;2;$($Rgb[$Fg]);48;2;$($Rgb[$Bg])m")
                $Previous = $Attribute
            }
            $null = $Builder.Append($Chars[$Bytes[$Offset]])
        }
    }
    $null = $Builder.Append("$Esc[0m$Esc[?7h$Esc[H")
    $Builder.ToString()
}

<#
.SYNOPSIS
    Konvertiert eine BIL-Datei in einen vollständigen ANSI-Bildschirm.
.DESCRIPTION
    Ohne -Path wird der ANSI-String zurückgegeben; mit -Path die Zieldatei.
    Die Datei ist UTF-8 ohne BOM. -Blink behandelt Bit 7 wie der SVG-Exporter.
#>
Function Convert-DLPBilToAnsi {
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory=$true)][ValidatePattern('\.bil$')][String]$BilPath,
        [String]$Path,
        [ValidateRange(1,1000)][Int]$Rows=25,
        [ValidateRange(1,1000)][Int]$Columns=80,
        [String]$IniPath=$global:DlpAutoMainIni,
        [String[]]$Palette,
        [Switch]$Blink,
        [Switch]$Force
    )
    $Colors = @(Get-DLPCastPalette -IniPath $IniPath -Palette $Palette)
    $Bytes = Read-DLPCastBil -BilPath $BilPath -Rows $Rows -Columns $Columns
    $Ansi = Convert-DLPCastBytesToAnsi -Bytes $Bytes -Rows $Rows -Columns $Columns -Palette $Colors -Blink:$Blink
    If ($Path) {
        $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        If ([IO.Path]::GetExtension($Path) -ieq '.bil') { throw 'ANSI-Zieldatei darf keine BIL-Datei sein.' }
        $Writer = New-DLPCastWriter -Path $Path -Force:$Force
        Try { $Writer.Write($Ansi) } Finally { $Writer.Dispose() }
        $Path
    } Else { $Ansi }
}

Function New-DLPCastWriter {
    Param([String]$Path, [Switch]$Force)
    $Mode = [IO.FileMode]::CreateNew
    If ($Force) { $Mode = [IO.FileMode]::Create }
    $Stream = [IO.File]::Open($Path, $Mode, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    Try {
        $Writer = [IO.StreamWriter]::new($Stream, [Text.UTF8Encoding]::new($false))
        $Writer.NewLine = "`n"
        $Writer.AutoFlush = $true
        $Writer
    } Catch { $Stream.Dispose(); throw }
}

Function Write-DLPCastHeader {
    Param($Writer, [Int]$Rows, [Int]$Columns, [String[]]$Palette, [String]$Title, [Double]$IdleTimeLimit, [Switch]$DlpExtension)
    # VGA BGR-Reihenfolge -> ANSI RGB-Reihenfolge (auch bei TrueColor korrekt).
    $Order = @(0,4,2,6,1,5,3,7,8,12,10,14,9,13,11,15)
    $Header = [ordered]@{
        version = 3
        term = [ordered]@{
            cols = $Columns; rows = $Rows; type = 'xterm-256color'
            theme = [ordered]@{ fg = $Palette[7]; bg = $Palette[0]; palette = (($Palette[$Order]) -join ':') }
        }
        timestamp = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    }
    If ($DlpExtension) { $Header['dlp'] = [ordered]@{ version = 1 } }
    If ($Title) { $Header['title'] = $Title }
    If ($IdleTimeLimit -gt 0) { $Header['idle_time_limit'] = $IdleTimeLimit }
    $Writer.WriteLine((ConvertTo-Json -InputObject $Header -Depth 6 -Compress))
}

Function Write-DLPCastEvent {
    Param($Writer, [Double]$Interval, [ValidateSet('o','m','dlp')][String]$Code, [AllowEmptyString()][String]$Data)
    $Event = @($Interval, $Code, $Data)
    $Writer.WriteLine((ConvertTo-Json -InputObject $Event -Compress))
}

<#
.SYNOPSIS
    Konvertiert BIL-Dateien in der angegebenen Reihenfolge in asciicast v3.
.PARAMETER FrameIntervalSeconds
    Zeit zwischen Bildern, ohne Zeitstempel in BIL standardmäßig 1 Sekunde.
.PARAMETER FinalHoldSeconds
    Dauer, während der die letzte Maske sichtbar bleibt.
#>
Function Convert-DLPBilToAsciicast {
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory=$true)][ValidateNotNullOrEmpty()][String[]]$BilPath,
        [ValidatePattern('\.cast$')][String]$Path,
        [ValidateRange(1,1000)][Int]$Rows=25,
        [ValidateRange(1,1000)][Int]$Columns=80,
        [String]$IniPath=$global:DlpAutoMainIni,
        [String[]]$Palette,
        [Switch]$Blink,
        [ValidateRange(0.0,86400.0)][Double]$FrameIntervalSeconds=1,
        [ValidateRange(0.0,86400.0)][Double]$FinalHoldSeconds=2,
        [ValidateRange(0.0,86400.0)][Double]$IdleTimeLimit=0,
        [String]$Title,
        [Switch]$Force
    )
    If (-Not $Path) { $Path = [IO.Path]::ChangeExtension($BilPath[0], '.cast') }
    $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $Colors = @(Get-DLPCastPalette -IniPath $IniPath -Palette $Palette)
    # Alle Eingaben vor dem Öffnen der Zieldatei prüfen.
    $Frames = New-Object 'System.Collections.Generic.List[String]'
    foreach ($File in $BilPath) {
        If ($File -notmatch '\.bil$') { throw "Keine BIL-Datei: $File" }
        $Bytes = Read-DLPCastBil -BilPath $File -Rows $Rows -Columns $Columns
        $Frames.Add((Convert-DLPCastBytesToAnsi -Bytes $Bytes -Rows $Rows -Columns $Columns -Palette $Colors -Blink:$Blink))
    }
    $Writer = New-DLPCastWriter -Path $Path -Force:$Force
    Try {
        Write-DLPCastHeader -Writer $Writer -Rows $Rows -Columns $Columns -Palette $Colors -Title $Title -IdleTimeLimit $IdleTimeLimit
        For ($i=0; $i -lt $Frames.Count; $i++) {
            $Interval = $FrameIntervalSeconds
            If ($i -eq 0) { $Interval = 0 }
            Write-DLPCastEvent -Writer $Writer -Interval $Interval -Code o -Data $Frames[$i]
        }
        If ($FinalHoldSeconds -gt 0) { Write-DLPCastEvent -Writer $Writer -Interval $FinalHoldSeconds -Code o -Data '' }
    } Finally { $Writer.Dispose() }
    $Path
}

# Live-Aufzeichnung. Der Zustand ist global, damit auch dot-gesourcte bzw.
# getrennt geladene Automatisierungsfunktionen auf denselben Recorder zugreifen.
Function Get-DLPCastState {
    Get-Variable -Name DlpAutoScreenRecording -Scope Global -ValueOnly -ErrorAction Ignore
}

Function Test-DLPCastForeground {
    Param([String]$App)
    If (-Not ([System.Management.Automation.PSTypeName]'DLPCastWindowApi').Type) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class DLPCastWindowApi {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
}
'@
    }
    $Handle = [DLPCastWindowApi]::GetForegroundWindow()
    If ($Handle -eq [IntPtr]::Zero) { Return $false }
    foreach ($Process in (Get-Process)) {
        If ($Process.MainWindowHandle -eq $Handle -and $Process.MainWindowTitle -eq $App) { Return $true }
    }
    $false
}

Function Read-DLPCastLiveBil {
    Param($State)
    $RegPath = 'SOFTWARE\easy - innovative software\Delapro\Settings'
    $Key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($RegPath, $true)
    If (-Not $Key) { throw 'DeLaPro-Registry-Schlüssel fehlt.' }
    Try {
        $HadValue = $Key.GetValueNames() -contains 'ScreenCapture'
        If ($HadValue) {
            $OldValue = $Key.GetValue('ScreenCapture', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $OldKind = $Key.GetValueKind('ScreenCapture')
        }
    } Finally { $Key.Close() }
    $Temp = [IO.Path]::Combine([IO.Path]::GetTempPath(), ('DLPcast-' + [Guid]::NewGuid().ToString('N') + '.bil'))
    Try {
        $null = Save-DLPScreenCapture -Path $Temp -App $State.App -TimeOut $State.TimeOut -ErrorAction Stop
        # Wait-FileAvailable prüft nur Existenz. Ggf. laufenden Schreibvorgang abwarten.
        $Watch = [Diagnostics.Stopwatch]::StartNew()
        While ($true) {
            Try {
                $Bytes = Read-DLPCastBil -BilPath $Temp -Rows $State.Rows -Columns $State.Columns
                Return ,$Bytes
            } Catch {
                If ($Watch.Elapsed -ge $State.TimeOut) { throw }
                Start-Sleep -Milliseconds 30
            }
        }
    } Finally {
        Try {
            $Key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($RegPath, $true)
            If (-Not $Key) { throw 'DeLaPro-Registry-Schlüssel fehlt beim Wiederherstellen.' }
            Try {
                If ($HadValue) { $Key.SetValue('ScreenCapture', $OldValue, $OldKind) }
                Else { $Key.DeleteValue('ScreenCapture', $false) }
            } Finally { $Key.Close() }
        } Finally {
            Remove-Item -LiteralPath $Temp -Force -ErrorAction SilentlyContinue
        }
    }
}

Function Write-DLPCastTimedEvent {
    Param($State, [String]$Code, [AllowEmptyString()][String]$Data, [Double]$AtSeconds)
    $At = [Math]::Max($State.LastEventSeconds, [Math]::Round($AtSeconds, 6))
    $Interval = [Math]::Round($At - $State.LastEventSeconds, 6)
    Write-DLPCastEvent -Writer $State.Writer -Interval $Interval -Code $Code -Data $Data
    $State.LastEventSeconds = $At
}

<#
.SYNOPSIS
    Startet die Aufzeichnung. Automatische Bilder nach Send-Key, sofern gepatcht.
.PARAMETER Manual
    Keine automatischen Bilder. Aufruf von Add-DLPScreenRecordingFrame erforderlich.
.PARAMETER SettleMilliseconds
    Zusätzliche Wartezeit nach Send-Key, damit DeLaPro die Maske aktualisieren kann.
#>
Function Start-DLPScreenRecording {
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory=$true)][ValidatePattern('\.cast$')][String]$Path,
        [String]$Title,
        [String]$App=$global:DlpAutoApp,
        [ValidateRange(1,1000)][Int]$Rows=$(If ($global:DlpAutoTuiRows) { $global:DlpAutoTuiRows } Else { 25 }),
        [ValidateRange(1,1000)][Int]$Columns=$(If ($global:DlpAutoTuiColumns) { $global:DlpAutoTuiColumns } Else { 80 }),
        [String]$IniPath=$global:DlpAutoMainIni,
        [String[]]$Palette,
        [Switch]$Blink,
        [ValidateRange(0,60000)][Int]$SettleMilliseconds=100,
        [TimeSpan]$TimeOut=[TimeSpan]::FromSeconds(5),
        [ValidateRange(0.0,86400.0)][Double]$IdleTimeLimit=0,
        [Switch]$Manual,
        [Switch]$Force
    )
    If (Get-DLPCastState) { throw 'Es läuft bereits eine DeLaPro-Aufzeichnung.' }
    If (-Not $App) { throw 'Bitte Initialize-Automation ausführen oder -App angeben.' }
    If ($TimeOut.TotalMilliseconds -le 0) { throw 'TimeOut muss positiv sein.' }
    If (-Not (Get-Command Save-DLPScreenCapture -ErrorAction SilentlyContinue)) { throw 'DLPAutoCommon.PS1 zuerst laden.' }
    If (-Not $Manual) {
        $SendKey = Get-Command Send-Key -ErrorAction Stop
        If ($SendKey.Definition -notmatch 'Invoke-DLPScreenRecordingAfterKey') {
            throw 'Send-Key-Hook fehlt. Patch anwenden oder -Manual verwenden.'
        }
    }
    $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    If ((Test-Path -LiteralPath $Path) -and -Not $Force) { throw "Zieldatei existiert: $Path (ggf. -Force verwenden)." }
    $State = [PSCustomObject]@{
        Path=$Path; App=$App; Rows=$Rows; Columns=$Columns
        Palette=@(Get-DLPCastPalette -IniPath $IniPath -Palette $Palette)
        Blink=[Bool]$Blink; SettleMilliseconds=$SettleMilliseconds; TimeOut=$TimeOut
        Automatic=(-Not $Manual); Busy=$true; Writer=$null; Clock=$null
        LastEventSeconds=0.0; LastFrame=$null; Frames=0; Failures=0
        MediaType=$null
    }
    Try {
        $Bytes = Read-DLPCastLiveBil -State $State
        $Ansi = Convert-DLPCastBytesToAnsi -Bytes $Bytes -Rows $Rows -Columns $Columns -Palette $State.Palette -Blink:$Blink
        $State.Writer = New-DLPCastWriter -Path $Path -Force:$Force
        Write-DLPCastHeader -Writer $State.Writer -Rows $Rows -Columns $Columns -Palette $State.Palette -Title $Title -IdleTimeLimit $IdleTimeLimit -DlpExtension
        Write-DLPCastEvent -Writer $State.Writer -Interval 0 -Code o -Data $Ansi
        $State.LastFrame = [Convert]::ToBase64String($Bytes)
        $State.Frames = 1
        $State.Clock = [Diagnostics.Stopwatch]::StartNew()
        $State.Busy = $false
        $global:DlpAutoScreenRecording = $State
        Write-Verbose "DeLaPro-Aufzeichnung gestartet: $Path"
    } Catch {
        If ($State.Writer) { $State.Writer.Dispose() }
        throw
    }
}

<#
.SYNOPSIS
    Erfasst eine zusätzliche Maske, z.B. nach einer Wartezeit oder Mausaktion.
    Identische Masken werden übersprungen; -ForceFrame speichert sie trotzdem.
#>
Function Add-DLPScreenRecordingFrame {
    [CmdletBinding()]
    Param([Switch]$ForceFrame, [Switch]$OnlyForeground)
    $State = Get-DLPCastState
    If (-Not $State) { throw 'Keine DeLaPro-Aufzeichnung aktiv.' }
    If ($State.Busy) { Return }
    $State.Busy = $true
    Try {
        If ($State.SettleMilliseconds -gt 0) { Start-Sleep -Milliseconds $State.SettleMilliseconds }
        If ($OnlyForeground -and -Not (Test-DLPCastForeground -App $State.App)) { Return }
        # Zeitpunkt vor dem Export: I/O-Verzögerung nicht dem vorherigen Bild zurechnen.
        $At = $State.Clock.Elapsed.TotalSeconds
        $Bytes = Read-DLPCastLiveBil -State $State
        $Signature = [Convert]::ToBase64String($Bytes)
        If (-Not $ForceFrame -and $Signature -ceq $State.LastFrame) { Return }
        $Ansi = Convert-DLPCastBytesToAnsi -Bytes $Bytes -Rows $State.Rows -Columns $State.Columns -Palette $State.Palette -Blink:$State.Blink
        Write-DLPCastTimedEvent -State $State -Code o -Data $Ansi -AtSeconds $At
        $State.LastFrame = $Signature
        $State.Frames++
    } Finally { $State.Busy = $false }
}

Function Invoke-DLPScreenRecordingAfterKey {
    # Interner Hook: kein Pipeline-Output; Fehler sollen Send-Key nicht abbrechen.
    $State = Get-DLPCastState
    If (-Not $State -or -Not $State.Automatic -or $State.Busy) { Return }
    Try {
        If (Test-DLPCastForeground -App $State.App) { Add-DLPScreenRecordingFrame -OnlyForeground -ErrorAction Stop }
    } Catch {
        $State.Failures++
        $State.Automatic = $false
        # Aufzeichnungsfehler einmal melden, Automatisierung nicht unterbrechen.
        Write-Warning "Automatische DeLaPro-Aufnahme deaktiviert: $($_.Exception.Message)" -WarningAction Continue
    }
}

Function Add-DLPScreenRecordingMarker {
    [CmdletBinding()]
    Param([Parameter(Mandatory=$true)][AllowEmptyString()][String]$Text)
    $State = Get-DLPCastState
    If (-Not $State -or $State.Busy) { throw 'Keine freie DeLaPro-Aufzeichnung aktiv.' }
    Write-DLPCastTimedEvent -State $State -Code m -Data $Text -AtSeconds $State.Clock.Elapsed.TotalSeconds
}


# DLP extension v1. The three layers (media, overlay, highlight) are independent.
# Explicit annotation calls do not capture a screen, send keys or wait.
Function Get-DLPCastAnnotationState {
    $State = Get-DLPCastState
    If (-Not $State) { Return }
    If ($State.Busy) { throw 'Bildschirmaufnahme läuft gerade; DLP-Ereignis nicht geschrieben.' }
    $State
}

Function Write-DLPCastExtensionEvent {
    Param($State, [System.Collections.IDictionary]$Payload)
    $Json = ConvertTo-Json -InputObject $Payload -Depth 8 -Compress
    Write-DLPCastTimedEvent -State $State -Code dlp -Data $Json -AtSeconds $State.Clock.Elapsed.TotalSeconds
}

<#
.SYNOPSIS
    Blendet einen Erklärungstext auf der Aufzeichnungs-Zeitachse ein.
.DESCRIPTION
    Klartext, kein HTML. Ersetzt das vorherige Overlay. Ohne aktive Aufnahme
    keine Aktion. DurationSeconds > 0: automatische Ausblendung beim Abspielen
    (keine Wartezeit im Skript); 0: bis Hide, Ersatz oder Aufzeichnungsende.
#>
Function Show-DLPScreenRecordingOverlay {
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory=$true)][ValidateNotNullOrEmpty()][String]$Text,
        [ValidateSet('top','center','bottom')][String]$Position='bottom',
        [ValidateRange(0.0,86400.0)][Double]$DurationSeconds=0
    )
    $State = Get-DLPCastAnnotationState
    If (-Not $State) { Return }
    $Payload = [ordered]@{ action='overlay'; visible=$true; text=$Text; position=$Position.ToLowerInvariant() }
    If ($DurationSeconds -gt 0) { $Payload['duration'] = $DurationSeconds }
    Write-DLPCastExtensionEvent -State $State -Payload $Payload
}

Function Hide-DLPScreenRecordingOverlay {
    [CmdletBinding()]
    Param()
    $State = Get-DLPCastAnnotationState
    If (-Not $State) { Return }
    Write-DLPCastExtensionEvent -State $State -Payload ([ordered]@{ action='overlay'; visible=$false })
}

<#
.SYNOPSIS
    Markiert einen rechteckigen Bereich in Terminal-Zellen (1-basiert).
.DESCRIPTION
    Row/Column sind die linke obere Zelle. Width/Height sind Anzahl der Zellen.
    Überschreitungen der aktuellen Bildschirmgröße werden abgewiesen. Die
    Hervorhebung ist eine separate Ebene, keine Änderung der BIL/ANSI-Daten.
#>
Function Show-DLPScreenRecordingHighlight {
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory=$true)][ValidateRange(1,1000)][Int]$Row,
        [Parameter(Mandatory=$true)][ValidateRange(1,1000)][Int]$Column,
        [Parameter(Mandatory=$true)][ValidateRange(1,1000)][Int]$Width,
        [ValidateRange(1,1000)][Int]$Height=1,
        [String]$Text,
        [ValidatePattern('^#[0-9A-Fa-f]{6}$')][String]$Color='#FFD54F',
        [ValidateRange(0.0,1.0)][Double]$DimOpacity=0.35,
        [ValidateRange(0.0,86400.0)][Double]$DurationSeconds=0
    )
    $State = Get-DLPCastAnnotationState
    If (-Not $State) { Return }
    If (($Row + $Height - 1) -gt $State.Rows -or ($Column + $Width - 1) -gt $State.Columns) {
        throw "Highlight liegt außerhalb der Bildschirmgröße ($($State.Columns)x$($State.Rows))."
    }
    $Payload = [ordered]@{
        action='highlight'; visible=$true; target='terminal'
        row=$Row; column=$Column; width=$Width; height=$Height
        color=$Color.ToUpperInvariant(); dimOpacity=$DimOpacity
    }
    If ($Text) { $Payload['text'] = $Text }
    If ($DurationSeconds -gt 0) { $Payload['duration'] = $DurationSeconds }
    Write-DLPCastExtensionEvent -State $State -Payload $Payload
}

Function Hide-DLPScreenRecordingHighlight {
    [CmdletBinding()]
    Param()
    $State = Get-DLPCastAnnotationState
    If (-Not $State) { Return }
    Write-DLPCastExtensionEvent -State $State -Payload ([ordered]@{ action='highlight'; visible=$false })
}

<#
.SYNOPSIS
    Referenziert ein PDF oder Rasterbild relativ zur CAST-Datei.
.DESCRIPTION
    Phase 2.1: Datei vorher manuell bereitstellen (z.B. assets/Rechnung.pdf).
    Kein Kopieren, keine URLs, keine absoluten Pfade und kein Verzeichniswechsel.
    Der relative Dateipfad wird segmentweise URL-kodiert.
#>
Function Show-DLPScreenRecordingMedia {
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory=$true)][ValidateNotNullOrEmpty()][String]$Path,
        [ValidateRange(1,1000000)][Int]$Page=1,
        [ValidateRange(0.1,10.0)][Double]$Zoom=1
    )
    $State = Get-DLPCastAnnotationState
    If (-Not $State) { Return }
    $Relative = $Path.Replace('\','/')
    If ($Relative.StartsWith('./')) { $Relative = $Relative.Substring(2) }
    $Parts = @($Relative.Split('/'))
    If ($Relative -match '[:\x00-\x1f\x7f]' -or ($Parts | Where-Object { $_ -eq '' -or $_ -eq '.' -or $_ -eq '..' -or $_ -match '[. ]$' })) {
        throw 'Medienpfad muss relativ zur CAST-Datei sein, ohne URLs oder ..-Segmente.'
    }
    $Extension = [IO.Path]::GetExtension($Relative).ToLowerInvariant()
    $Type = Switch ($Extension) {
        '.pdf' { 'pdf' }
        { $_ -in @('.png','.jpg','.jpeg','.gif','.webp') } { 'image' }
        Default { throw "Medientyp in Phase 2.1 nicht unterstützt: $Extension" }
    }
    If ($Type -ne 'pdf' -and $PSBoundParameters.ContainsKey('Page')) { throw 'Page ist nur für PDF zulässig.' }
    $LocalPath = Join-Path (Split-Path -Parent $State.Path) $Relative
    If (-Not (Test-Path -LiteralPath $LocalPath -PathType Leaf)) { throw "Mediendatei fehlt: $LocalPath (Phase 2.1 kopiert keine Dateien)." }
    $Src = (@($Parts | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/')
    $Payload = [ordered]@{ action='show'; type=$Type; src=$Src; zoom=$Zoom }
    If ($Type -eq 'pdf') { $Payload['page'] = $Page }
    Write-DLPCastExtensionEvent -State $State -Payload $Payload
    $State.MediaType = $Type
}

Function Update-DLPScreenRecordingMedia {
    [CmdletBinding()]
    Param([ValidateRange(1,1000000)][Int]$Page, [ValidateRange(0.1,10.0)][Double]$Zoom)
    $State = Get-DLPCastAnnotationState
    If (-Not $State) { Return }
    If (-Not $State.MediaType) { throw 'Kein Medium aktiv.' }
    $Payload = [ordered]@{ action='update' }
    If ($PSBoundParameters.ContainsKey('Page')) {
        If ($State.MediaType -ne 'pdf') { throw 'Page ist nur für PDF zulässig.' }
        $Payload['page'] = $Page
    }
    If ($PSBoundParameters.ContainsKey('Zoom')) { $Payload['zoom'] = $Zoom }
    If ($Payload.Count -eq 1) { throw 'Page oder Zoom angeben.' }
    Write-DLPCastExtensionEvent -State $State -Payload $Payload
}

Function Hide-DLPScreenRecordingMedia {
    [CmdletBinding()]
    Param()
    $State = Get-DLPCastAnnotationState
    If (-Not $State) { Return }
    Write-DLPCastExtensionEvent -State $State -Payload ([ordered]@{ action='hide' })
    $State.MediaType = $null
}

<#
.SYNOPSIS
    Beendet die Aufzeichnung, schreibt die Restzeit und gibt die CAST-Datei zurück.
    DeLaPro selbst wird nicht beendet. Kein künstliches Exit-Status-Ereignis.
#>
Function Stop-DLPScreenRecording {
    [CmdletBinding()]
    Param([ValidateRange(0.0,86400.0)][Double]$FinalHoldSeconds=2)
    $State = Get-DLPCastState
    If (-Not $State) { throw 'Keine DeLaPro-Aufzeichnung aktiv.' }
    If ($State.Busy) { throw 'Bildschirmaufnahme läuft gerade.' }
    $State.Busy = $true
    Try {
        $At = [Math]::Max($State.Clock.Elapsed.TotalSeconds, ($State.LastEventSeconds + $FinalHoldSeconds))
        Write-DLPCastTimedEvent -State $State -Code o -Data '' -AtSeconds $At
    } Finally {
        Try { $State.Writer.Dispose() } Finally {
            $State.Clock.Stop()
            $global:DlpAutoScreenRecording = $null
        }
    }
    If ($State.Failures -gt 0) { Write-Warning 'Aufzeichnung unvollständig: automatische Aufnahme wurde nach einem Fehler deaktiviert.' -WarningAction Continue }
    Write-Verbose "$($State.Frames) Bildschirmmasken aufgezeichnet."
    $State.Path
}
