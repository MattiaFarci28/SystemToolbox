# ============================================================
#   Foto.ps1 - immagini della finestra, senza aprirla
#
#   Costruisce la finestra vera e la disegna in un file PNG, con i
#   dati inventati di Scene.ps1. Non tocca lo schermo e non esegue
#   nessuna operazione: serve a controllare l'aspetto dopo una
#   modifica, nei due temi e a piu' dimensioni e scale.
#
#   Uso:  powershell -STA -File Windows\test\Foto.ps1 [-Scene inizio,monitor]
# ============================================================
param(
    [string]$Cartella = '',
    [string[]]$Scene  = @(),
    [string[]]$Misure = @('1240x800'),
    [string[]]$Temi   = @('scuro'),
    [double]$Scala    = 1.0
)
$ErrorActionPreference = 'Stop'
$Radice = Split-Path $PSScriptRoot -Parent
if (-not $Cartella) { $Cartella = Join-Path $Radice 'logs\foto' }
New-Item -ItemType Directory -Path $Cartella -Force | Out-Null

foreach ($modulo in @('Common','Core','Disco','Tasks','Analysis','Monitor','ConsoleUI','GuiUI')) {
    . (Join-Path $Radice "lib\$modulo.ps1")
}
. (Join-Path $PSScriptRoot 'Scene.ps1')

# Con "powershell -File" un elenco arriva come una parola sola.
$Scene  = @($Scene  | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$Misure = @($Misure | ForEach-Object { $_ -split ',' })
$Temi   = @($Temi   | ForEach-Object { $_ -split ',' })
if ($Scene.Count -eq 0) { $Scene = $script:NomiScene }

foreach ($tema in $Temi) {
    foreach ($misura in $Misure) {
        $l, $a = $misura -split 'x' | ForEach-Object { [int]$_ }
        foreach ($scena in $Scene) {
            $foglio = New-Scena -Nome $scena -Radice $Radice -Tema $tema -Larghezza $l -Altezza $a
            $img = New-Object System.Windows.Media.Imaging.RenderTargetBitmap(
                       [int]($l * $Scala), [int]($a * $Scala), (96 * $Scala), (96 * $Scala), [System.Windows.Media.PixelFormats]::Pbgra32)
            $img.Render($foglio)
            $png = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
            $png.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($img))
            $file = Join-Path $Cartella ('{0}_{1}_{2}.png' -f $scena, $tema, $misura)
            $flusso = [System.IO.File]::Create($file)
            try { $png.Save($flusso) } finally { $flusso.Close() }
            Write-Host $file
            Get-TestiTagliati $foglio | ForEach-Object { Write-Host ('   ' + $_) -ForegroundColor Yellow }
        }
    }
}
