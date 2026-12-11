<#
.SYNOPSIS
    Konvertiert eine DeLaPro-BIL-Bildschirmdatei in eine SVG-Vektorgrafik.
.DESCRIPTION
    DLPSource: CallCapture() in DLP_UTIL.PRG / DLP_UTI2.PRG ruft
    DLPCaptureScreen() in xHB_dummy.prg auf. STRG+F9 exportiert mittels
    SAVESCREEN() im VGA-kompatiblen Format je Zelle Zeichen und Farbattribut.
    MEMOWRIT() kann ein abschließendes DOS-EOF (0x1A) anhängen.
    Die BIL-Datei selbst enthält keine Zeilen-/Spaltenzahl oder RGB-Palette.
    ScreenHeight()/ScreenWidth() in wshadow.prg liefern derzeit 25 x 80 Zellen.
    Die Farben entsprechen SetVGAPalette() in DLP_UTIL.PRG / DLP_UTI2.PRG;
    individuelle Werte aus [VGAPalette] in DLP_MAIN.INI werden berücksichtigt.
    Die INI wird wegen der OEM-Zeichen in den Farbnamen als CP850 gelesen.
    Ein optionaler BOM wird von ReadAllLines automatisch erkannt.
    SVG enthält echte Texte und farbige Rechtecke, keine Rastergrafik.
    Die Wiedergabe der Schrift hängt vom SVG-Betrachter und der Schrift ab.
.PARAMETER BilPath
    Vorhandene BIL-Datei (2 Bytes pro Zelle, zeilenweise).
.PARAMETER Path
    SVG-Zieldatei. Standard: gleicher Name mit Extension .svg.
.PARAMETER Rows
    Zeilenanzahl des exportierten Bildschirms, standardmäßig 25.
.PARAMETER Columns
    Spaltenanzahl des exportierten Bildschirms, standardmäßig 80.
.PARAMETER IniPath
    DLP_MAIN.INI des exportierenden DeLaPro. Ohne Datei gelten Standardfarben.
.PARAMETER Palette
    Optional 16 RGB-Farben (#RRGGBB) in DeLaPro-Reihenfolge; überschreibt die INI.
.PARAMETER FontName
    SVG-Schriftart (monospaced), standardmäßig Consolas.
.PARAMETER CellWidth
    Breite einer Bildschirmzelle in SVG-Einheiten.
.PARAMETER CellHeight
    Höhe einer Bildschirmzelle in SVG-Einheiten.
.PARAMETER Blink
    Bit 7 als Blinkattribut statt als Hintergrundintensität behandeln.
    Blinkender Text wird in der statischen SVG sichtbar dargestellt.
.EXAMPLE
    Convert-DLPBilToSvg -BilPath 'C:\Temp\Maske-1.bil'
.EXAMPLE
    Convert-DLPBilToSvg -BilPath '.\Maske.bil' -Path '.\Maske.svg' -FontName 'Lucida Console'
#>
Function Convert-DLPBilToSvg {
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory=$true)]
        [ValidatePattern('\.bil$')]
        [String]$BilPath,
        [ValidatePattern('\.svg$')]
        [String]$Path,
        [ValidateRange(1,1000)]
        [Int]$Rows=25,
        [ValidateRange(1,1000)]
        [Int]$Columns=80,
        [String]$IniPath=$global:DlpAutoMainIni,
        [String[]]$Palette,
        [String]$FontName='Consolas',
        [ValidateRange(1,1000)]
        [Int]$CellWidth=10,
        [ValidateRange(4,1000)]
        [Int]$CellHeight=20,
        [Switch]$Blink
    )

    $BilPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BilPath)
    If (-Not $Path) {
        $Path = [IO.Path]::ChangeExtension($BilPath, '.svg')
    }
    $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $Bytes = [IO.File]::ReadAllBytes($BilPath)
    $Size = 2 * $Rows * $Columns
    If (($Bytes.Length -ne $Size) -and
        (($Bytes.Length -ne ($Size + 1)) -or ($Bytes[$Bytes.Length - 1] -ne 0x1A))) {
        throw "Ungültige BIL-Größe: $($Bytes.Length) Bytes, erwartet $Size (+ optionales EOF). Bitte Zeilen/Spalten prüfen."
    }

    # CP850 ist in InitXHarbour() explizit als DE850 eingestellt.
    # Windows PowerShell unterstützt OEM-Codepages direkt; .NET benötigt ggf. einen Provider.
    Try {
        $Encoding = [Text.Encoding]::GetEncoding(850)
    } Catch {
        [Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)
        $Encoding = [Text.Encoding]::GetEncoding(850)
    }

    If (-Not $Palette) {
        # Originalwerte aus SetVGAPalette(), nicht die Standard-DOS-Palette.
        $Palette = @('#000000','#0000AA','#00AA00','#00AAAA',
                     '#AA0000','#AA00AA','#AA5500','#DCDCDC',
                     '#808080','#448CFF','#55FF55','#55FFFF',
                     '#FF7864','#FF55FF','#FFFF69','#FFFFFF')
        $ColorNames = @('schwarz','blau','grün','türkis','rot','lila','braun','grau',
                        'dunkelgrau','hellblau','hellgrün','helltürkis','hellrot','hellila','gelb','weiß')
        If ($IniPath -and (Test-Path -LiteralPath $IniPath -PathType Leaf)) {
            $IniPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($IniPath)
            $InPalette = $false
            $Seen = @{}
            foreach ($Line in [IO.File]::ReadAllLines($IniPath, $Encoding)) {
                If ($Line -match '^\s*\[([^\]]+)\]') {
                    $InPalette = $Matches[1] -ieq 'VGAPalette'
                } ElseIf ($InPalette -and $Line -match '^\s*([^=]+?)\s*=\s*(.*?)\s*$') {
                    $Name = $Matches[1].Trim().ToLowerInvariant()
                    $Value = $Matches[2]
                    $Index = [Array]::IndexOf($ColorNames, $Name)
                    If ($Index -ge 0 -and -Not $Seen.ContainsKey($Name)) {
                        If ($Value -notmatch '^\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*$') {
                            throw "Ungültiger RGB-Wert in [VGAPalette]: $Name=$Value"
                        }
                        $R = [Int]$Matches[1]; $G = [Int]$Matches[2]; $B = [Int]$Matches[3]
                        If ($R -gt 255 -or $G -gt 255 -or $B -gt 255) {
                            throw "Ungültiger RGB-Wert in [VGAPalette]: $Name=$Value"
                        }
                        $Palette[$Index] = '#{0:X2}{1:X2}{2:X2}' -f $R,$G,$B
                        $Seen[$Name] = $true
                    }
                }
            }
        } Else {
            Write-Verbose 'Keine DLP_MAIN.INI vorhanden; verwende DeLaPro-Standardfarben.'
        }
    }
    If ($Palette.Count -ne 16 -or ($Palette | Where-Object { $_ -notmatch '^#[0-9A-Fa-f]{6}$' })) {
        throw 'Palette muss genau 16 RGB-Farben im Format #RRGGBB enthalten.'
    }

    # Die DOS-Grafikzeichen 1..31 werden von .NET sonst als Steuerzeichen
    # decodiert. Diese sind in XML unzulässig; im TUI sind es Symbole.
    $DosSymbols = ' ☺☻♥♦♣♠•◘○◙♂♀♪♫☼►◄↕‼¶§▬↨↑↓→←∟↔▲▼'
    $Chars = New-Object 'Char[]' 256
    For ($i=0; $i -lt 256; $i++) {
        If ($i -lt 32) {
            $Chars[$i] = $DosSymbols[$i]
        } ElseIf ($i -eq 127) {
            $Chars[$i] = [Char]0x2302
        } Else {
            $Chars[$i] = $Encoding.GetChars([Byte[]]@($i))[0]
        }
    }

    $Width = $Columns * $CellWidth
    $Height = $Rows * $CellHeight
    $FontSize = [Math]::Floor($CellHeight * 0.8)
    $Baseline = [Math]::Floor($CellHeight * 0.75)
    $Font = [Security.SecurityElement]::Escape($FontName)
    $Backgrounds = New-Object 'System.Collections.Generic.List[String]'
    $Texts = New-Object 'System.Collections.Generic.List[String]'

    # Benachbarte Zellen gleicher Farbe zusammenfassen. Dadurch bleibt die
    # SVG kompakt und der Text innerhalb eines Farblaufs durchsuchbar.
    For ($Row=0; $Row -lt $Rows; $Row++) {
        $Column = 0
        While ($Column -lt $Columns) {
            $Start = $Column
            $Attribute = $Bytes[2 * ($Row * $Columns + $Column) + 1]
            $Foreground = $Palette[$Attribute -band 15]
            $BackgroundIndex = ($Attribute -shr 4) -band 15
            If ($Blink) { $BackgroundIndex = $BackgroundIndex -band 7 }
            $Background = $Palette[$BackgroundIndex]
            $Text = New-Object Text.StringBuilder
            While ($Column -lt $Columns) {
                $Offset = 2 * ($Row * $Columns + $Column)
                If ($Bytes[$Offset + 1] -ne $Attribute) { Break }
                $null = $Text.Append($Chars[$Bytes[$Offset]])
                $Column++
            }
            $X = $Start * $CellWidth
            $Y = $Row * $CellHeight
            $RunWidth = ($Column - $Start) * $CellWidth
            $Backgrounds.Add(('<rect x="{0}" y="{1}" width="{2}" height="{3}" fill="{4}"/>' -f $X,$Y,$RunWidth,$CellHeight,$Background))
            If ($Text.ToString().Trim().Length -gt 0) {
                $Escaped = [Security.SecurityElement]::Escape($Text.ToString())
                $Texts.Add(('<text x="{0}" y="{1}" fill="{2}" textLength="{3}" lengthAdjust="spacingAndGlyphs">{4}</text>' -f $X,($Y + $Baseline),$Foreground,$RunWidth,$Escaped))
            }
        }
    }

    $Svg = @(
        '<?xml version="1.0" encoding="UTF-8"?>'
        ('<svg xmlns="http://www.w3.org/2000/svg" width="{0}" height="{1}" viewBox="0 0 {0} {1}" xml:space="preserve">' -f $Width,$Height)
        '<g shape-rendering="crispEdges">'
        $Backgrounds
        '</g>'
        ('<g font-family="{0}, monospace" font-size="{1}" style="font-kerning:none;font-variant-ligatures:none">' -f $Font,$FontSize)
        $Texts
        '</g>'
        '</svg>'
    )
    [IO.File]::WriteAllLines($Path, [String[]]$Svg, (New-Object Text.UTF8Encoding($false)))
    $Path
}

<#
.SYNOPSIS
    Speichert den aktuellen internen DeLaPro-Bildschirm als SVG.
.DESCRIPTION
    Verwendet Save-DLPScreenCapture aus DLPAutoCommon.PS1 (STRG+F9,
    Registry ScreenCapture) und konvertiert die erhaltene BIL-Datei.
    Die BIL-Datei bleibt als Original erhalten. Der Platzhalter {n} wird
    von DeLaPro aufgelöst; SVG und BIL erhalten dieselbe Nummer.
    Ohne Platzhalter werden die gleichnamigen Dateien überschrieben.
    Bei nummerierten Dateien wird eine bereits vorhandene SVG ohne BIL
    nicht überschrieben; in diesem Fall wird ein Fehler gemeldet.
    Zielverzeichnis muss bereits existieren.
.PARAMETER Path
    SVG-Dateiname mit optionalem Nummerierungsplatzhalter {n}.
.EXAMPLE
    Save-DLPScreenSvg -Path 'C:\Temp\Kundenmaske.svg'
.EXAMPLE
    Save-DLPScreenSvg -Path 'C:\Temp\Auftragspositionen-{n}.svg'
.LINK
    Save-DLPScreenCapture
.LINK
    Convert-DLPBilToSvg
#>
Function Save-DLPScreenSvg {
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory=$true)]
        [ValidatePattern('\.svg$')]
        [String]$Path,
        [Int]$Rows=25,
        [Int]$Columns=80,
        [String]$IniPath=$global:DlpAutoMainIni,
        [String[]]$Palette,
        [String]$FontName='Consolas',
        [Int]$CellWidth=10,
        [Int]$CellHeight=20,
        [Switch]$Blink,
        [timespan]$TimeOut=[timespan]::FromSeconds(5),
        [String]$App=$global:DlpAutoApp
    )

    $BilPath = Save-DLPScreenCapture -Path ([IO.Path]::ChangeExtension($Path, '.bil')) `
        -TimeOut $TimeOut -App $App
    $SvgPath = [IO.Path]::ChangeExtension($BilPath, '.svg')
    If ($Path.Contains('{n}') -and (Test-Path -LiteralPath $SvgPath)) {
        throw "Nummerierte SVG-Datei existiert bereits: $SvgPath (BIL wurde gespeichert)."
    }
    Convert-DLPBilToSvg -BilPath $BilPath -Path $SvgPath -Rows $Rows -Columns $Columns `
        -IniPath $IniPath -Palette $Palette -FontName $FontName -CellWidth $CellWidth `
        -CellHeight $CellHeight -Blink:$Blink
}
