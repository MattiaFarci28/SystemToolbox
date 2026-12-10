# ============================================================
#   GuiUI.ps1 - Interfaccia grafica WPF
#
#   Nessuna logica di sistema: questo file disegna la finestra
#   e fa da ponte verso il motore. Task, analisi e rendering
#   sono gli stessi usati dal menu testuale.
#
#   Due scelte importanti:
#
#   1) Il lavoro gira in un RUNSPACE separato. Eseguirlo sul
#      thread della UI congelerebbe la finestra e Windows la
#      marcherebbe "Non risponde".
#
#   2) Il thread di lavoro NON tocca i controlli. Accoda
#      messaggi in una coda sincronizzata che un DispatcherTimer
#      svuota sul thread della UI. E' piu' robusto di
#      Dispatcher.Invoke, che con chiamate frequenti puo'
#      bloccarsi a vicenda con il thread chiamante.
#
#   Dal lavoro arrivano due cose: il testo, uguale a quello della
#   console, e i risultati voce per voce, con cui si disegnano le
#   schede.
#
#   Il trucco che evita di riscrivere il rendering: nel runspace
#   di lavoro viene definita una funzione Write-Host che
#   sostituisce il cmdlet. Le funzioni Show-* di ConsoleUI.ps1
#   continuano a chiamare Write-Host senza saperlo e il loro
#   output, colori compresi, finisce nel pannello della GUI.
# ============================================================

Set-StrictMode -Version 1.0

$script:Sync     = $null
$script:Pennelli = @{}
$script:Colori   = @{}

# Il contenuto delle schede e il monitor stanno in due file a parte.
. (Join-Path $PSScriptRoot 'GuiPagine.ps1')
. (Join-Path $PSScriptRoot 'GuiMonitor.ps1')

# ------------------------------------------------------------
#   Accenti
#   I file dello strumento sono in solo ASCII e scrivono "e'" al
#   posto della lettera accentata: in console e' una scelta
#   prudente, in una finestra e' solo brutto. Qui si convertono le
#   parole note, e nient'altro: una regola generica rovinerebbe i
#   percorsi che Windows cita fra apostrofi nei messaggi di errore.
#   Il collaudo controlla che l'elenco copra tutti i testi.
# ------------------------------------------------------------
$script:ParoleAccentate = New-Object System.Text.RegularExpressions.Regex(
    '(?<![A-Za-z\\/.:_-])(e|piu|puo|gia|cio|cioe|ne|da|si|cosi|meta|sara|verra|fallira|chiudera|partira|[a-z]*che|[a-z]*ita)''(?![A-Za-z])',
    ([System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant))

function ConvertTo-Accenti {
    param([string]$Testo)
    if (-not $Testo -or $Testo.IndexOf("'") -lt 0) { return $Testo }
    # Le tabelle sono allineate con gli spazi e ogni accento accorcia
    # il testo di un carattere: lo si restituisce agli spazi che
    # seguono, cosi' le colonne restano al loro posto.
    $pezzi = [regex]::Split($Testo, '( {2,})')
    for ($i = 0; $i -lt $pezzi.Count; $i += 2) {
        $prima = $pezzi[$i]
        $trovate = $script:ParoleAccentate.Matches($prima)
        if ($trovate.Count -eq 0) { continue }
        $nuovo = New-Object System.Text.StringBuilder($prima)
        for ($k = $trovate.Count - 1; $k -ge 0; $k--) {
            $m = $trovate[$k]
            $fine = $m.Index + $m.Length - 2
            $parola = $m.Groups[1].Value.ToLowerInvariant()
            $codice = switch ($parola[$parola.Length - 1]) {
                'a' { 0xE0 } 'i' { 0xEC } 'o' { 0xF2 } 'u' { 0xF9 }
                'e' { if ($parola -eq 'ne' -or $parola.EndsWith('che')) { 0xE9 } else { 0xE8 } }
            }
            # Le maiuscole accentate stanno 32 posizioni prima.
            if ([char]::IsUpper($prima[$fine])) { $codice -= 0x20 }
            [void]$nuovo.Remove($fine, 2).Insert($fine, [char]$codice)
        }
        $pezzi[$i] = $nuovo.ToString()
        if (($i + 1) -lt $pezzi.Count) { $pezzi[$i + 1] += ' ' * ($prima.Length - $pezzi[$i].Length) }
    }
    return ($pezzi -join '')
}

# ------------------------------------------------------------
#   Messaggi e domande
#   Un solo punto da cui passano tutti, con lo stesso aspetto
#   della finestra. Show-DialogoGui restituisce il valore del
#   pulsante scelto, oppure stringa vuota se si chiude.
# ------------------------------------------------------------
function New-DialogoGui {
    param([string]$Titolo, [string]$Testo = '', $Voci = @(), $Pulsanti, [string]$Icona = '')
    $x = '<Border Background="@BARRA@" BorderBrush="@BORDO2@" BorderThickness="1" CornerRadius="8" TextElement.Foreground="@TESTO@"><Grid><Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>' +
         '<ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False"><StackPanel Margin="22,20,22,20">'
    $tit = '<TextBlock Style="{DynamicResource H2}" FontSize="18" Text="' + (Get-TestoXaml $Titolo) + '"/>'
    if ($Icona) { $tit = '<DockPanel>' + (Get-IconaXaml $Icona '@AVVISO@' 18 'DockPanel.Dock="Left" VerticalAlignment="Top" Margin="0,4,12,0"') + $tit + '</DockPanel>' }
    $x += $tit
    if ($Testo) { $x += '<TextBlock Style="{DynamicResource Sub}" Margin="0,6,0,0" Text="' + (Get-TestoXaml $Testo) + '"/>' }
    if (@($Voci).Count -gt 0) {
        $x += '<StackPanel Margin="0,14,0,0">'
        foreach ($v in @($Voci)) { $x += '<Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Padding="0,9"><StackPanel><TextBlock TextWrapping="Wrap" Text="' + (Get-TestoXaml $v.Nome) + '"/><TextBlock Style="{DynamicResource Min}" Margin="0,2,0,0" Text="' + (Get-TestoXaml $v.Frase) + '"/></StackPanel></Border>' }
        $x += '</StackPanel>'
    }
    $x += '</StackPanel></ScrollViewer><Border Grid.Row="1" BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Background="@PANNELLO@" CornerRadius="0,0,8,8" Padding="20,13"><StackPanel Orientation="Horizontal" HorizontalAlignment="Right">'
    foreach ($p in @($Pulsanti)) {
        $prim = [bool]$p.Primario
        $x += '<Button Margin="8,0,0,0" Tag="' + $p.Valore + '" Content="' + (Get-TestoXaml $p.Testo) + '"' + $(if ($prim) { ' Style="{DynamicResource Primario}" Padding="16,6"' } else { ' Padding="14,6"' }) + '/>'
    }
    return $x + '</StackPanel></Border></Grid></Border>'
}

function Show-DialogoGui {
    param([string]$Titolo, [string]$Testo = '', $Voci = @(), $Pulsanti, [string]$Icona = '')
    $s = $script:Sync
    $w = New-Object System.Windows.Window
    $w.Resources = $s.Finestra.Resources
    $w.Content = ConvertFrom-XamlGui (New-DialogoGui -Titolo $Titolo -Testo $Testo -Voci $Voci -Pulsanti $Pulsanti -Icona $Icona)
    $w.Title = ConvertTo-Accenti $Titolo
    $w.WindowStyle = 'None'; $w.ResizeMode = 'NoResize'; $w.AllowsTransparency = $true
    $w.Background = [System.Windows.Media.Brushes]::Transparent
    $w.FontFamily = $s.Finestra.FontFamily; $w.FontSize = 13; $w.UseLayoutRounding = $true
    $w.Width = 560; $w.SizeToContent = 'Height'; $w.ShowInTaskbar = $false
    [System.Windows.Media.TextOptions]::SetTextFormattingMode($w, 'Display')
    if ($s.Finestra.IsVisible) {
        $w.Owner = $s.Finestra; $w.WindowStartupLocation = 'CenterOwner'
        $w.MaxHeight = [math]::Max(320, $s.Finestra.ActualHeight - 80)
        $s.Finestra.Content.Opacity = 0.45
    } else { $w.WindowStartupLocation = 'CenterScreen'; $w.MaxHeight = 700 }
    $w.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
        param($m, $e)
        if ($e.OriginalSource.Tag -is [string]) { $m.Tag = $e.OriginalSource.Tag; $m.Close() }
    })
    $w.Add_KeyDown({ param($m, $e) if ($e.Key -eq 'Escape') { $m.Close() } })
    # La tastiera parte dal primo pulsante, che e' sempre quello prudente.
    $w.Add_ContentRendered({ param($m, $e) [void]$m.MoveFocus((New-Object System.Windows.Input.TraversalRequest('First'))) })
    try { [void]$w.ShowDialog() } finally { $s.Finestra.Content.Opacity = 1 }
    return [string]$w.Tag
}

# Le due forme piu' comuni. Restituisce $true per la risposta positiva.
function Show-MessaggioGui {
    param(
        [Parameter(Mandatory=$true)][string]$Testo,
        [string]$Titolo = 'System Toolbox',
        [ValidateSet('OK','YesNo')][string]$Pulsanti = 'OK',
        [ValidateSet('Information','Question','Warning')][string]$Icona = 'Information',
        [string]$Si = 'Procedi', [string]$No = 'Annulla', $Voci = @()
    )
    $tasti = @(@{ Testo = 'Chiudi'; Valore = 'si' })
    if ($Pulsanti -eq 'YesNo') { $tasti = @(@{ Testo = $No; Valore = 'no' }, @{ Testo = $Si; Valore = 'si'; Primario = $true }) }
    return ((Show-DialogoGui -Titolo $Titolo -Testo $Testo -Voci $Voci -Pulsanti $tasti -Icona $(if ($Icona -eq 'Warning') { 'E7BA' } else { '' })) -eq 'si')
}

# ------------------------------------------------------------
#   Console: nascondere/mostrare la finestra nera di appoggio
# ------------------------------------------------------------
function Initialize-ConsoleApi {
    if (-not ('ToolboxNativo.Console' -as [type])) {
        Add-Type -Namespace 'ToolboxNativo' -Name 'Console' -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr hWnd, int nCmdShow);
'@
    }
}

function Hide-ConsoleWindow {
    try {
        Initialize-ConsoleApi
        $h = [ToolboxNativo.Console]::GetConsoleWindow()
        if ($h -ne [IntPtr]::Zero) { [ToolboxNativo.Console]::ShowWindow($h, 0) | Out-Null }
    } catch { }
}

function Show-ConsoleWindow {
    try {
        Initialize-ConsoleApi
        $h = [ToolboxNativo.Console]::GetConsoleWindow()
        if ($h -ne [IntPtr]::Zero) { [ToolboxNativo.Console]::ShowWindow($h, 5) | Out-Null }
    } catch { }
}


# ------------------------------------------------------------
#   TEMA
#   Lo XAML usa segnaposto al posto dei colori: la palette viene
#   sostituita prima di caricare la finestra. E' molto meno
#   fragile di un rifacimento con DynamicResource, e permette di
#   seguire il tema chiaro o scuro di Windows.
#
#   La preferenza si legge da AppsUseLightTheme, la stessa chiave
#   che usa Windows per le applicazioni.
# ------------------------------------------------------------
function Get-TemaWindows {
    switch ($script:CFG['tema']) {
        'chiaro' { return 'chiaro' }
        'scuro'  { return 'scuro' }
    }
    try {
        $v = (Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize' `
                               -Name AppsUseLightTheme -ErrorAction Stop).AppsUseLightTheme
        if ($v -eq 1) { return 'chiaro' }
    } catch { }
    return 'scuro'
}

# I colori della finestra. Quelli dei gruppi dello spazio (S...) sono
# scelti per restare distinguibili anche da chi e' daltonico.
function Get-Palette {
    param([string]$Tema)
    if ($Tema -eq 'chiaro') {
        return @{
            FONDO='#F4F4F7'; BARRA='#FFFFFF'; PANNELLO='#FAFAFC'; RIALZO='#FFFFFF'; PASSA='#ECECF2'
            BORDO='#DCDCE4'; BORDO2='#B9B9C6'; TESTO='#1A1A20'; TESTO2='#55555F'; TESTO3='#6A6A76'
            ACCENTO='#2563EB'; ACCENTOT='#1D4ED8'; ACCENTOV='#E6EEFE'
            OK='#15803D'; AVVISO='#8A5A00'; RIAVVIO='#A21CAF'; ROSSO='#B91C1C'; AVVISOV='#FBF0DA'; AVVISOB='#DDBB76'
            USATO='#9A9DAF'; TRACCIA='#E2E2EA'; OUT='#FFFFFF'; OUTTESTO='#26262E'
            SFILE='#1BAF7A'; SPROG='#6250D6'; SWIN='#E87BA4'; SPUL='#2A78D6'; SPUL2='#A9CDF8'
        }
    }
    return @{
        FONDO='#15151A'; BARRA='#1D1D25'; PANNELLO='#1A1A21'; RIALZO='#22222B'; PASSA='#2B2B36'
        BORDO='#2C2C38'; BORDO2='#41414F'; TESTO='#F2F2F6'; TESTO2='#A6A6B4'; TESTO3='#8B8B9A'
        ACCENTO='#2563EB'; ACCENTOT='#7FB0FF'; ACCENTOV='#18233D'
        OK='#4ADE80'; AVVISO='#E0AE4E'; RIAVVIO='#E391F2'; ROSSO='#F87171'; AVVISOV='#2C2413'; AVVISOB='#6B5320'
        USATO='#5C6073'; TRACCIA='#2A2A35'; OUT='#0F0F13'; OUTTESTO='#C6C6CF'
        SFILE='#199E70'; SPROG='#9085E9'; SWIN='#D55181'; SPUL='#3987E5'; SPUL2='#A9CDF8'
    }
}

function New-PennelloGui {
    param([string]$Nome)
    $k = 'gui:' + $Nome
    if (-not $script:Pennelli.ContainsKey($k)) {
        $p = New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString($script:Colori[$Nome]))
        $p.Freeze()
        $script:Pennelli[$k] = $p
    }
    return $script:Pennelli[$k]
}

function Expand-Palette {
    param([string]$Xaml, [hashtable]$Palette)
    foreach ($k in $Palette.Keys) { $Xaml = $Xaml.Replace('@' + $k + '@', $Palette[$k]) }
    return $Xaml
}

# ------------------------------------------------------------
#   ICONA
#   Disegnata a runtime invece di distribuire un file .ico: la
#   cartella resta fatta di soli script, e non c'e' un binario da
#   spiegare o da cui diffidare.
#   E' un quadrato arrotondato con le iniziali, nel blu di
#   accento della finestra.
# ------------------------------------------------------------
function New-IconaFinestra {
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $lato = 64
        $bmp = New-Object System.Drawing.Bitmap($lato, $lato)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode     = [System.Drawing.Drawing2D]::SmoothingMode.AntiAlias
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias

        $perc = New-Object System.Drawing.Drawing2D.GraphicsPath
        $r = 14; $d = $r * 2
        $perc.AddArc(0, 0, $d, $d, 180, 90)
        $perc.AddArc($lato - $d, 0, $d, $d, 270, 90)
        $perc.AddArc($lato - $d, $lato - $d, $d, $d, 0, 90)
        $perc.AddArc(0, $lato - $d, $d, $d, 90, 90)
        $perc.CloseFigure()

        $pennello = New-Object System.Drawing.SolidBrush(
                        [System.Drawing.ColorTranslator]::FromHtml('#2563EB'))
        $g.FillPath($pennello, $perc)

        $font = New-Object System.Drawing.Font('Segoe UI', 26, [System.Drawing.FontStyle]::Bold)
        $fmt = New-Object System.Drawing.StringFormat
        $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
        $g.DrawString('ST', $font, [System.Drawing.Brushes]::White,
                      (New-Object System.Drawing.RectangleF(0, 2, $lato, $lato)), $fmt)
        $g.Dispose()

        $hbmp = $bmp.GetHbitmap()
        $img = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHBitmap(
                   $hbmp, [IntPtr]::Zero, [System.Windows.Int32Rect]::Empty,
                   [System.Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
        # L'handle GDI va rilasciato a mano, altrimenti resta appeso.
        [ToolboxNativo.Gdi]::DeleteObject($hbmp) | Out-Null
        $bmp.Dispose()
        return $img
    } catch { return $null }
}

function Initialize-GdiApi {
    if (-not ('ToolboxNativo.Gdi' -as [type])) {
        Add-Type -Namespace 'ToolboxNativo' -Name 'Gdi' -MemberDefinition @'
[DllImport("gdi32.dll")] public static extern bool DeleteObject(System.IntPtr o);
'@
    }
}

# ------------------------------------------------------------
#   Colori: dai nomi ConsoleColor usati da ConsoleUI.ps1 a
#   pennelli WPF leggibili su fondo scuro.
# ------------------------------------------------------------
function New-PennelloConsole {
    param([string]$Nome = 'Gray')
    if ($script:Pennelli.ContainsKey($Nome)) { return $script:Pennelli[$Nome] }

    # Questi valori NON sono segnaposto dello XAML: qui siamo in
    # codice PowerShell e la sostituzione della palette non passa.
    # Su fondo chiaro i toni pensati per il fondo scuro diventano
    # illeggibili, quindi la tabella e' doppia.
    if ($script:TemaCorrente -eq 'chiaro') {
        $mappa = @{
            'Black'      = '#1A1A20'; 'DarkBlue'    = '#1D4ED8'
            'DarkGreen'  = '#15803D'; 'DarkCyan'    = '#0E7490'
            'DarkRed'    = '#B91C1C'; 'DarkMagenta' = '#7E22CE'
            'DarkYellow' = '#A16207'; 'Gray'        = '#26262E'
            'DarkGray'   = '#6A6A76'; 'Blue'        = '#1D4ED8'
            'Green'      = '#15803D'; 'Cyan'        = '#0E7490'
            'Red'        = '#B91C1C'; 'Magenta'     = '#A21CAF'
            'Yellow'     = '#A16207'; 'White'       = '#0F0F14'
        }
        $hex = '#26262E'
    } else {
        $mappa = @{
            'Black'      = '#3A3A44'; 'DarkBlue'    = '#3B82F6'
            'DarkGreen'  = '#4ADE80'; 'DarkCyan'    = '#5EEAD4'
            'DarkRed'    = '#F87171'; 'DarkMagenta' = '#D8B4FE'
            'DarkYellow' = '#D9A441'; 'Gray'        = '#C6C6CF'
            'DarkGray'   = '#7E7E8C'; 'Blue'        = '#60A5FA'
            'Green'      = '#4ADE80'; 'Cyan'        = '#38D6EE'
            'Red'        = '#F87171'; 'Magenta'     = '#E879F9'
            'Yellow'     = '#FBBF24'; 'White'       = '#F4F4F7'
        }
        $hex = '#C6C6CF'
    }
    if ($mappa.ContainsKey($Nome)) { $hex = $mappa[$Nome] }
    $pennello = New-Object System.Windows.Media.SolidColorBrush(
                    [System.Windows.Media.ColorConverter]::ConvertFromString($hex))
    $pennello.Freeze()
    $script:Pennelli[$Nome] = $pennello
    return $pennello
}

# ============================================================
#   CODICE ESEGUITO NEL RUNSPACE DI LAVORO
#   Variabili iniettate: sync, radice, logPath, modo, taskIds,
#   dryRun, rapida
# ============================================================
$script:CodiceWorker = @'
$ErrorActionPreference = 'Continue'
try {
    # Il runspace di lavoro ha uno spazio dei nomi tutto suo: qui va
    # caricato lo STESSO elenco di moduli di Toolbox.ps1, altrimenti
    # le funzioni che mancano si scoprono solo a video, a meta' di
    # un'analisi. Common.ps1 va per primo: gli altri lo usano.
    . (Join-Path $radice 'lib\Common.ps1')
    . (Join-Path $radice 'lib\Core.ps1')
    . (Join-Path $radice 'lib\Disco.ps1')
    . (Join-Path $radice 'lib\Tasks.ps1')
    . (Join-Path $radice 'lib\Analysis.ps1')
    . (Join-Path $radice 'lib\Monitor.ps1')
    . (Join-Path $radice 'lib\ConsoleUI.ps1')
    Set-LogPath $logPath
    Initialize-Storico $storicoPath
    if ($configPath) { Import-Configurazione $configPath }

    # Le righe del report vanno nell'elenco condiviso con la finestra:
    # quello di questo runspace sparirebbe con lui, e "Esporta report"
    # direbbe sempre che non c'e' niente da esportare. Il nome serve
    # solo a dire ad Add-Report che il report e' richiesto.
    $script:TB_REPBUF = $sync.Report
    $script:TB_REPORT = 'finestra'

    # Sostituisce il cmdlet Write-Host: le funzioni gia' scritte
    # per la console finiscono cosi' nel pannello della finestra.
    function Write-Host {
        param(
            [Parameter(Position = 0, ValueFromPipeline = $true)] $Object,
            [switch] $NoNewline,
            $ForegroundColor,
            $BackgroundColor,
            $Separator
        )
        $testo = ''
        if ($null -ne $Object) { $testo = [string]$Object }
        $colore = 'Gray'
        if ($ForegroundColor) { $colore = [string]$ForegroundColor }
        # I titoli delle sezioni dicono a che punto e' l'analisi.
        if ($testo -cmatch '^  \[([A-Z][^\]]{3,})\]$') {
            $n = $matches[1].ToLower()
            $sync.Coda.Enqueue(@{ Tipo = 'sezione'; Nome = ($n.Substring(0, 1).ToUpper() + $n.Substring(1)) })
        }
        $sync.Coda.Enqueue(@{ Tipo = 'seg'; Testo = $testo; Colore = $colore; ACapo = (-not $NoNewline) })
    }

    # Il risultato di un'operazione, ridotto a cio' che la finestra
    # mostra: i file piu' grandi uno per uno, gli altri sommati.
    function ConvertTo-EsitoGui {
        param($R)
        $voci = @($R.Voci | Where-Object { $_.Byte -gt 0 } | Sort-Object Byte -Descending)
        $altre = [long]0
        foreach ($v in @($voci | Select-Object -Skip 8)) { $altre += $v.Byte }
        $errori = @($R.Errors)
        if ($R.HardFail) { $errori = @([string]$R.HardFail) + $errori }
        return @{
            Esito = $R.Esito; Byte = [double]$R.Bytes; Secondi = $R.Durata.TotalSeconds; Saltati = [int]$R.Skipped
            Errori = $errori; Note = @($R.Notes | Where-Object { $_ })
            Voci = @($voci | Select-Object -First 8 | ForEach-Object { @{ Percorso = $_.Percorso; Nome = $(if ($_.Nome) { $_.Nome } else { $_.Percorso }); Byte = [double]$_.Byte } })
            Altre = [math]::Max(0, $voci.Count - 8); AltreByte = [double]$altre
        }
    }

    Set-DetailHandler -Handler { param($m) Write-Host ('      ' + $m) -ForegroundColor DarkGray }

    if ($modo -eq 'analisi') {
        $titolo = 'Analisi completa del sistema'
        if ($rapida) { $titolo = 'Analisi rapida' }
        Write-Title $titolo
        Write-Log ('--- ' + $titolo + ' (GUI)') 'STEP'
        Show-Analisi -Rapida:$rapida | Out-Null
        $sync.Coda.Enqueue(@{ Tipo = 'analisi'; Dati = $script:DatiAnalisi })
        if ($script:DatiOccupazione) { $sync.Coda.Enqueue(@{ Tipo = 'spazio'; Dati = $script:DatiOccupazione }) }
    }
    elseif ($modo -eq 'spazio') {
        Write-Title 'Che cosa occupa il disco'
        Write-Log '--- Misura dello spazio (GUI)' 'STEP'
        # Qui l'ha chiesta la persona: si da' il tempo anche ai dischi lenti.
        $o = Show-Occupazione -SecondiMax 240
        if ($o) { $sync.Coda.Enqueue(@{ Tipo = 'spazio'; Dati = $o }) }
    }
    elseif ($modo -eq 'diagnosi') {
        $tipo = [string]$taskIds[0]
        Write-Title 'Diagnosi guidata'
        Write-Log ('--- Diagnosi guidata (GUI): ' + $tipo) 'STEP'
        Show-Diagnosi -Tipo $tipo
        $sync.Coda.Enqueue(@{ Tipo = 'diagnosi'; Dati = $script:DatiDiagnosi; Proposta = $script:DiagProposta })
        if ($script:DatiOccupazione) { $sync.Coda.Enqueue(@{ Tipo = 'spazio'; Dati = $script:DatiOccupazione }) }
    }
    else {
        $tasks = @()
        foreach ($id in $taskIds) {
            $t = Get-Task -Id $id
            if ($t) { $tasks += $t }
        }
        $totale = $tasks.Count
        $spazioPrima = Get-FreeSpace
        $viste = New-VociViste
        $risultati = New-Object System.Collections.ArrayList
        $n = 0

        Write-Title 'Esecuzione'
        foreach ($t in $tasks) {
            if ($sync.Annulla) {
                Write-Host ''
                Write-Host '  Interrotto su richiesta: le operazioni rimanenti non sono state eseguite.' -ForegroundColor Yellow
                Write-Log 'Interrotto dall utente' 'WARN'
                break
            }
            $n++
            $sync.Coda.Enqueue(@{ Tipo = 'op'; Fase = 'inizio'; Id = $t.Id })
            Write-Host ''
            Write-Step ('{0}/{1}' -f $n, $totale) $t.Nome
            $r = Invoke-Task -Task $t -DryRun:$dryRun
            if ($dryRun) { Remove-VociGiaViste -Risultato $r -Viste $viste }
            $risultati.Add($r) | Out-Null
            $sync.Coda.Enqueue(@{ Tipo = 'op'; Fase = 'fine'; Id = $t.Id; Esito = (ConvertTo-EsitoGui $r) })
            switch ($r.Esito) {
                'OK'       { Write-Ok   '[completato]' }
                'PARZIALE' { Write-Warn ('[completato con {0} avvisi]' -f $r.Errors.Count) }
                'FALLITO'  { Write-Err  '[non riuscito]' }
            }
        }

        $delta = (Get-FreeSpace) - $spazioPrima
        if ($dryRun -or $delta -lt 0) { $delta = -1 }
        Show-TaskSummary -Risultati @($risultati) -SpazioReale $delta

        $serveRiavvio = [bool](@($risultati | Where-Object { $_.Reboot }).Count -gt 0)
        $sync.Coda.Enqueue(@{
            Tipo     = 'esiti'
            Reboot   = $serveRiavvio
        })
    }
}
catch {
    $sync.Coda.Enqueue(@{ Tipo = 'seg'; Testo = ('  ERRORE NON GESTITO: ' + $_.Exception.Message); Colore = 'Red'; ACapo = $true })
    $sync.Coda.Enqueue(@{ Tipo = 'seg'; Testo = ('  ' + $_.ScriptStackTrace); Colore = 'DarkGray'; ACapo = $true })
}
finally {
    if ($script:TB_EXIT -gt $sync.Esito) { $sync.Esito = $script:TB_EXIT }
    $sync.Coda.Enqueue(@{ Tipo = 'fine' })
}
'@

# ============================================================
#   XAML
#   Solo l'ossatura: il contenuto delle schede e' in GuiPagine.ps1.
#   I nomi fra chiocciole sono i colori di Get-Palette.
# ============================================================
$script:Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="System Toolbox" Height="800" Width="1240"
        MinHeight="600" MinWidth="936"
        WindowStartupLocation="CenterScreen" Background="@FONDO@" Foreground="@TESTO@"
        FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True"
        TextOptions.TextFormattingMode="Display">
  <Window.TaskbarItemInfo><TaskbarItemInfo x:Name="Avanzamento"/></Window.TaskbarItemInfo>
  <Window.Resources>

    <!-- Cio' che si puo' togliere: righe diagonali, riconoscibili anche senza colore -->
    <DrawingBrush x:Key="Tratteggio" TileMode="Tile" Viewport="0,0,8,8" ViewportUnits="Absolute">
      <DrawingBrush.Drawing>
        <DrawingGroup>
          <GeometryDrawing Brush="@SPUL@" Geometry="M0,0 H8 V8 H0 Z"/>
          <GeometryDrawing Brush="@SPUL2@" Geometry="M0,8 L8,0 H4.6 L0,4.6 Z M8,8 V4.6 L4.6,8 Z"/>
        </DrawingGroup>
      </DrawingBrush.Drawing>
    </DrawingBrush>

    <Style x:Key="Fuoco">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Rectangle Margin="-3" Stroke="@ACCENTOT@" StrokeThickness="2" RadiusX="5" RadiusY="5"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Ico" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="H2" TargetType="TextBlock">
      <Setter Property="FontSize" Value="20"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="H3" TargetType="TextBlock">
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="Sub" TargetType="TextBlock">
      <Setter Property="Foreground" Value="@TESTO2@"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="LineHeight" Value="18"/>
    </Style>
    <Style x:Key="Min" TargetType="TextBlock">
      <Setter Property="Foreground" Value="@TESTO2@"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>

    <Style TargetType="Button">
      <Setter Property="Foreground" Value="@TESTO@"/>
      <Setter Property="Background" Value="@RIALZO@"/>
      <Setter Property="BorderBrush" Value="@BORDO2@"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="12,6"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="HorizontalContentAlignment" Value="Center"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Fuoco}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="4" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="@PASSA@"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Primario" TargetType="Button">
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="Background" Value="@ACCENTO@"/>
      <Setter Property="BorderBrush" Value="@ACCENTO@"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="18,9"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Fuoco}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="4" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Opacity" Value="0.88"/></Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="bd" Property="Background" Value="@TRACCIA@"/>
                <Setter TargetName="bd" Property="BorderBrush" Value="@TRACCIA@"/>
                <Setter Property="Foreground" Value="@TESTO3@"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Pulsanti senza bordo: testata e strumenti -->
    <Style x:Key="Piatto" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Foreground" Value="@TESTO2@"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="Padding" Value="10,6"/>
    </Style>
    <Style x:Key="Link" TargetType="Button">
      <Setter Property="Foreground" Value="@ACCENTOT@"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Fuoco}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border Background="Transparent"><TextBlock x:Name="t" Text="{TemplateBinding Content}"/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t" Property="TextDecorations" Value="Underline"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Mini" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Foreground" Value="@TESTO3@"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="0"/>
      <Setter Property="Width" Value="24"/>
      <Setter Property="Height" Value="24"/>
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="11"/>
    </Style>
    <!-- Righe e riquadri che si possono premere -->
    <Style x:Key="Riga" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="4,7"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Fuoco}"/>
    </Style>

    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="@TESTO@"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Fuoco}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Border x:Name="q" Width="18" Height="18" CornerRadius="4" BorderThickness="1" BorderBrush="@TESTO3@" Background="@RIALZO@" VerticalAlignment="Center">
                <TextBlock x:Name="g" Text="&#xE73E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="11" Foreground="#FFFFFF"
                           HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Hidden"/>
              </Border>
              <ContentPresenter Grid.Column="1" Margin="10,0,0,0" VerticalAlignment="Center"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="q" Property="BorderBrush" Value="@ACCENTOT@"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="q" Property="Background" Value="@ACCENTO@"/><Setter TargetName="q" Property="BorderBrush" Value="@ACCENTO@"/>
                <Setter TargetName="g" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="{x:Null}">
                <Setter TargetName="q" Property="Background" Value="@ACCENTO@"/><Setter TargetName="q" Property="BorderBrush" Value="@ACCENTO@"/>
                <Setter TargetName="g" Property="Visibility" Value="Visible"/><Setter TargetName="g" Property="Text" Value="&#xE738;"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Interruttore" TargetType="CheckBox">
      <Setter Property="Foreground" Value="@TESTO@"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Fuoco}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="b" Width="38" Height="20" CornerRadius="10" BorderThickness="1" BorderBrush="@TESTO3@" Background="@RIALZO@">
                <Ellipse x:Name="p" Width="12" Height="12" Fill="@TESTO2@" HorizontalAlignment="Left" Margin="3,0,0,0"/>
              </Border>
              <ContentPresenter Margin="9,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="@AVVISO@"/><Setter TargetName="b" Property="BorderBrush" Value="@AVVISO@"/>
                <Setter TargetName="p" Property="Fill" Value="#FFFFFF"/><Setter TargetName="p" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="p" Property="Margin" Value="0,0,3,0"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Scheda" TargetType="RadioButton">
      <Setter Property="Foreground" Value="@TESTO2@"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Fuoco}"/>
      <Setter Property="GroupName" Value="schede"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" Background="Transparent" BorderThickness="0,0,0,2" BorderBrush="Transparent" Padding="10,11,10,9" Margin="0,0,4,-1">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="@TESTO@"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="@ACCENTOT@"/>
                <Setter Property="Foreground" Value="@TESTO@"/><Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Due scelte affiancate -->
    <Style x:Key="Scelta" TargetType="RadioButton">
      <Setter Property="Foreground" Value="@TESTO2@"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Fuoco}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" Background="Transparent" CornerRadius="3" Padding="9,3"><ContentPresenter/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="@TESTO@"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="@ACCENTOV@"/><Setter Property="Foreground" Value="@ACCENTOT@"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="12"/>
      <Setter Property="MinWidth" Value="0"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True">
                <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton>
                <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
                <Track.Thumb>
                  <Thumb><Thumb.Template><ControlTemplate TargetType="Thumb">
                    <Border Background="Transparent"><Border x:Name="m" Background="@BORDO2@" CornerRadius="3" Margin="3,2"/></Border>
                    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="m" Property="Background" Value="@TESTO3@"/></Trigger></ControlTemplate.Triggers>
                  </ControlTemplate></Thumb.Template></Thumb>
                </Track.Thumb>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/><Setter Property="Height" Value="12"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Grid Background="Transparent">
                  <Track x:Name="PART_Track">
                    <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageLeftCommand" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton>
                    <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageRightCommand" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
                    <Track.Thumb>
                      <Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="@BORDO2@" CornerRadius="3" Margin="2,3"/></ControlTemplate></Thumb.Template></Thumb>
                    </Track.Thumb>
                  </Track>
                </Grid>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>

    <!-- La barra di scorrimento sta sopra il margine: quando compare, il
         contenuto non si stringe e non si sposta niente. -->
    <Style TargetType="ScrollViewer">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollViewer">
            <Grid Background="{TemplateBinding Background}">
              <ScrollContentPresenter x:Name="PART_ScrollContentPresenter" Margin="{TemplateBinding Padding}" CanContentScroll="{TemplateBinding CanContentScroll}"/>
              <ScrollBar x:Name="PART_VerticalScrollBar" HorizontalAlignment="Right" Value="{TemplateBinding VerticalOffset}" Maximum="{TemplateBinding ScrollableHeight}"
                         ViewportSize="{TemplateBinding ViewportHeight}" Visibility="{TemplateBinding ComputedVerticalScrollBarVisibility}"/>
              <ScrollBar x:Name="PART_HorizontalScrollBar" Orientation="Horizontal" VerticalAlignment="Bottom" Value="{TemplateBinding HorizontalOffset}" Maximum="{TemplateBinding ScrollableWidth}"
                         ViewportSize="{TemplateBinding ViewportWidth}" Visibility="{TemplateBinding ComputedHorizontalScrollBarVisibility}"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ToolTip">
      <Setter Property="Background" Value="@RIALZO@"/>
      <Setter Property="Foreground" Value="@TESTO@"/>
      <Setter Property="BorderBrush" Value="@BORDO2@"/>
      <Setter Property="Padding" Value="9,6"/>
      <Setter Property="MaxWidth" Value="420"/>
    </Style>
  </Window.Resources>

  <Grid Background="@FONDO@">
    <Grid.RowDefinitions>
      <RowDefinition Height="60"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- testata -->
    <Border Background="@BARRA@" BorderBrush="@BORDO@" BorderThickness="0,0,0,1" Padding="16,0">
      <DockPanel LastChildFill="False">
        <Image x:Name="ImgLogo" Width="38" Height="38" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
        <StackPanel VerticalAlignment="Center" Margin="12,0,0,0">
          <TextBlock Text="System Toolbox" FontSize="18" FontWeight="SemiBold"/>
          <TextBlock Text="Pulizia, analisi e manutenzione" FontSize="12" Foreground="@TESTO2@"/>
        </StackPanel>
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnMonitor" Tag="monitor" Style="{StaticResource Piatto}" ToolTip="Chi sta usando processore, memoria, disco e rete">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE9D2;" Style="{StaticResource Ico}"/><TextBlock Text="Monitor risorse" Margin="8,0,0,0"/></StackPanel>
          </Button>
          <Button x:Name="BtnAvvio" Tag="avvio" Style="{StaticResource Piatto}" ToolTip="Apre Impostazioni, App, Avvio: si spengono o riattivano i programmi che partono con Windows">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE7B5;" Style="{StaticResource Ico}"/><TextBlock Text="Programmi all'avvio" Margin="8,0,0,0"/></StackPanel>
          </Button>
          <Button x:Name="BtnLog" Tag="log" Style="{StaticResource Piatto}" ToolTip="Apre la cartella con il registro di ogni sessione">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE7C3;" Style="{StaticResource Ico}"/><TextBlock Text="Apri log" Margin="8,0,0,0"/></StackPanel>
          </Button>
          <StackPanel Orientation="Horizontal" Margin="10,0,0,0" VerticalAlignment="Center">
            <TextBlock x:Name="IcoAdmin" Text="&#xE73E;" Style="{StaticResource Ico}" FontSize="13" Foreground="@OK@"/>
            <TextBlock x:Name="TxtAdmin" Text="Amministratore" Margin="6,0,0,0" FontSize="12" Foreground="@OK@"/>
          </StackPanel>
        </StackPanel>
      </DockPanel>
    </Border>

    <!-- operazioni e schede -->
    <Grid x:Name="Corpo" Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition x:Name="ColSinistra" Width="400" MinWidth="330"/>
        <ColumnDefinition Width="4"/>
        <ColumnDefinition Width="*" MinWidth="560"/>
      </Grid.ColumnDefinitions>

      <Border Background="@PANNELLO@">
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <Border BorderBrush="@BORDO@" BorderThickness="0,0,0,1" Padding="16,12,16,10">
            <StackPanel>
              <StackPanel Orientation="Horizontal">
                <Button x:Name="BtnConsigliata" Tag="preset:Consigliata" ToolTip="Pulizia sicura e rete: la manutenzione di routine, ogni una o due settimane">
                  <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE735;" Style="{StaticResource Ico}" FontSize="13"/><TextBlock Text="Selezione consigliata" Margin="8,0,0,0"/></StackPanel>
                </Button>
                <Button x:Name="BtnNessuna" Tag="preset:Nessuna" Content="Deseleziona tutto" Style="{StaticResource Link}" Margin="14,0,0,0"/>
              </StackPanel>
              <Border Background="@RIALZO@" BorderBrush="@BORDO2@" BorderThickness="1" CornerRadius="4" Padding="10,6" Margin="0,10,0,0">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <TextBlock Text="&#xE721;" Style="{StaticResource Ico}" FontSize="13" Foreground="@TESTO3@" Margin="0,0,8,0"/>
                  <TextBlock x:Name="TxtCercaVuoto" Grid.Column="1" Text="Cerca fra le operazioni" Foreground="@TESTO3@" IsHitTestVisible="False" VerticalAlignment="Center" Margin="2,0,0,0"/>
                  <TextBox x:Name="TxtCerca" Grid.Column="1" Background="Transparent" Foreground="@TESTO@" BorderThickness="0" Padding="0" CaretBrush="@TESTO@"
                           AutomationProperties.Name="Cerca fra le operazioni" VerticalAlignment="Center"/>
                </Grid>
              </Border>
            </StackPanel>
          </Border>
          <ScrollViewer x:Name="ElencoScorri" Grid.Row="1" VerticalScrollBarVisibility="Auto" Focusable="False">
            <StackPanel x:Name="PanelTask" Margin="8,4,12,16"/>
          </ScrollViewer>
        </Grid>
      </Border>

      <GridSplitter x:Name="Divisorio" Grid.Column="1" Width="4" Background="@BORDO@" HorizontalAlignment="Stretch" Focusable="False"/>

      <Grid Grid.Column="2">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <Border BorderBrush="@BORDO@" BorderThickness="0,0,0,1" Padding="20,0">
          <StackPanel Orientation="Horizontal">
            <RadioButton x:Name="Sch_inizio" Tag="scheda:inizio" Content="Inizio" Style="{StaticResource Scheda}" IsChecked="True"/>
            <RadioButton x:Name="Sch_operazioni" Tag="scheda:operazioni" Style="{StaticResource Scheda}">
              <StackPanel Orientation="Horizontal"><TextBlock Text="Operazioni"/>
                <Border x:Name="BadgeOp" Background="@TRACCIA@" CornerRadius="9" Padding="6,1" MinWidth="20" Margin="7,0,0,0"><TextBlock x:Name="ContaOp" FontSize="11" FontWeight="SemiBold" Foreground="@TESTO@" HorizontalAlignment="Center"/></Border></StackPanel>
            </RadioButton>
            <RadioButton x:Name="Sch_analisi" Tag="scheda:analisi" Style="{StaticResource Scheda}">
              <StackPanel Orientation="Horizontal"><TextBlock Text="Analisi"/>
                <Border x:Name="BadgeAvv" Background="@AVVISOV@" CornerRadius="9" Padding="6,1" MinWidth="20" Margin="7,0,0,0" Visibility="Collapsed"><TextBlock x:Name="ContaAvv" FontSize="11" FontWeight="SemiBold" Foreground="@AVVISO@" HorizontalAlignment="Center"/></Border></StackPanel>
            </RadioButton>
            <RadioButton x:Name="Sch_spazio" Tag="scheda:spazio" Content="Spazio" Style="{StaticResource Scheda}"/>
            <RadioButton x:Name="Sch_testo" Tag="scheda:testo" Content="Testo completo" Style="{StaticResource Scheda}"/>
          </StackPanel>
        </Border>

        <ScrollViewer x:Name="PagScorri" Grid.Row="1" VerticalScrollBarVisibility="Auto" Focusable="False">
          <ContentControl x:Name="Pagina" Margin="24,18,24,24" MaxWidth="1000" HorizontalAlignment="Stretch" HorizontalContentAlignment="Stretch" Focusable="False"/>
        </ScrollViewer>

        <Grid x:Name="PanTesto" Grid.Row="1" Background="@OUT@" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <Border BorderBrush="@BORDO@" BorderThickness="0,0,0,1" Padding="14,5">
            <StackPanel Orientation="Horizontal">
              <Button Tag="copia" Style="{StaticResource Piatto}"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE8C8;" Style="{StaticResource Ico}"/><TextBlock Text="Copia tutto" Margin="8,0,0,0"/></StackPanel></Button>
              <Button x:Name="BtnPulisciOut" Tag="pulisci" Style="{StaticResource Piatto}"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE74D;" Style="{StaticResource Ico}"/><TextBlock Text="Pulisci" Margin="8,0,0,0"/></StackPanel></Button>
              <Button Tag="report" Style="{StaticResource Piatto}"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE74E;" Style="{StaticResource Ico}"/><TextBlock Text="Esporta report" Margin="8,0,0,0"/></StackPanel></Button>
            </StackPanel>
          </Border>
          <TextBlock x:Name="TestoVuoto" Grid.Row="1" Margin="24,18" Style="{StaticResource Sub}" VerticalAlignment="Top"
                     Text="Qui compare il testo completo di analisi e operazioni, come nella versione da console."/>
          <RichTextBox x:Name="RtbOut" Grid.Row="1" IsReadOnly="True" IsDocumentEnabled="True" Background="Transparent" Foreground="@OUTTESTO@"
                       BorderThickness="0" FontFamily="Consolas" FontSize="12.5" Padding="12,10"
                       VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"/>
        </Grid>
      </Grid>
    </Grid>

    <!-- monitor: prende il posto di operazioni e schede -->
    <Grid x:Name="Mon" Grid.Row="1" Visibility="Collapsed">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition x:Name="ColMonitor" Width="340"/></Grid.ColumnDefinitions>
      <ScrollViewer x:Name="MonScorri" VerticalScrollBarVisibility="Auto" Focusable="False">
        <ContentControl x:Name="MonCentro" Margin="24,18,24,24" HorizontalContentAlignment="Stretch" Focusable="False"/>
      </ScrollViewer>
      <Border Grid.Column="1" Background="@PANNELLO@" BorderBrush="@BORDO@" BorderThickness="1,0,0,0">
        <ScrollViewer x:Name="MonLatoScorri" VerticalScrollBarVisibility="Auto" Focusable="False">
          <ContentControl x:Name="MonLato" Margin="20,18,20,24" HorizontalContentAlignment="Stretch" Focusable="False"/>
        </ScrollViewer>
      </Border>
    </Grid>

    <!-- barra in basso -->
    <Border x:Name="Piede" Grid.Row="2" Background="@BARRA@" BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Padding="16,11">
      <Grid MinHeight="42">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel VerticalAlignment="Center" Margin="0,0,12,0">
          <TextBlock x:Name="TxtConteggio" FontSize="15" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
          <TextBlock x:Name="TxtStato" FontSize="12" Foreground="@TESTO2@" TextWrapping="Wrap"/>
        </StackPanel>
        <CheckBox x:Name="ChkRipristino" Grid.Column="1" Tag="aggiorna" Margin="0,0,20,0">
          <StackPanel><TextBlock Text="Punto di ripristino prima"/><TextBlock x:Name="TxtRipristino" FontSize="12" Foreground="@TESTO2@"/></StackPanel>
        </CheckBox>
        <CheckBox x:Name="ChkSimula" Grid.Column="2" Tag="simula" Style="{StaticResource Interruttore}" Margin="0,0,20,0">
          <StackPanel><TextBlock Text="Simulazione"/><TextBlock x:Name="TxtSimula" FontSize="12" Foreground="@TESTO2@"/></StackPanel>
        </CheckBox>
        <StackPanel Grid.Column="3" Orientation="Horizontal">
          <Button x:Name="BtnPausa" Tag="pausa" Visibility="Collapsed" Margin="0,0,14,0" Padding="14,8">
            <StackPanel Orientation="Horizontal"><TextBlock x:Name="IcoPausa" Text="&#xE769;" Style="{StaticResource Ico}" FontSize="13"/><TextBlock x:Name="TxtPausa" Text="Pausa" Margin="8,0,0,0"/></StackPanel>
          </Button>
          <Button x:Name="BtnTorna" Tag="monitor" Style="{StaticResource Primario}" Visibility="Collapsed">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE72B;" Style="{StaticResource Ico}" FontSize="13"/><TextBlock Text="Torna alle operazioni" Margin="9,0,0,0"/></StackPanel>
          </Button>
          <Button x:Name="BtnInterrompi" Tag="interrompi" Visibility="Collapsed" Padding="22,9" FontWeight="SemiBold">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE71A;" Style="{StaticResource Ico}" FontSize="13"/><TextBlock Text="Interrompi" Margin="9,0,0,0"/></StackPanel>
          </Button>
          <Button x:Name="BtnEsegui" Tag="esegui" Style="{StaticResource Primario}" MinWidth="186">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE768;" Style="{StaticResource Ico}" FontSize="13"/><TextBlock x:Name="TxtEsegui" Margin="9,0,0,0"/></StackPanel>
          </Button>
        </StackPanel>
      </Grid>
    </Border>
  </Grid>
</Window>
'@


# ------------------------------------------------------------
#   STATO DELLA SESSIONE
#   Dimensioni della finestra, posizione del divisorio e ultima
#   selezione: senza, a ogni avvio si ricomincia da capo.
#   File di testo con chiave=valore, come la configurazione.
# ------------------------------------------------------------
function Get-PercorsoStato { return (Join-Path $script:Sync.Radice 'logs\stato-gui.txt') }

function Import-StatoGui {
    $f = Get-PercorsoStato
    if (-not (Test-Path -LiteralPath $f -ErrorAction SilentlyContinue)) { return }
    $s = $script:Sync
    foreach ($riga in (Get-Content -LiteralPath $f -ErrorAction SilentlyContinue)) {
        if ($riga -notmatch '=') { continue }
        $k = ($riga -split '=', 2)[0].Trim()
        $v = ($riga -split '=', 2)[1].Trim()
        switch ($k) {
            'larghezza' { $n=0; if ([int]::TryParse($v,[ref]$n) -and $n -ge 936)  { $s.Finestra.Width  = $n } }
            'altezza'   { $n=0; if ([int]::TryParse($v,[ref]$n) -and $n -ge 600)  { $s.Finestra.Height = $n } }
            'divisorio' { $n=0; if ([int]::TryParse($v,[ref]$n) -and $n -ge 330 -and $n -le 900) {
                              $s.LargElenco = [double]$n; Update-ColonneGui } }
            'selezione' {
                foreach ($id in ($v -split ' ')) {
                    if ($id -and $s.Caselle.ContainsKey($id)) { $s.Caselle[$id].IsChecked = $true }
                }
                $s.SelezioneRipristinata = $true
            }
        }
    }
}

function Export-StatoGui {
    $s = $script:Sync
    try {
        $sel = @(Get-SelezioneGui | ForEach-Object { $_.Id }) -join ' '
        $larg = [int]$s.LargElenco
        @(
            ('larghezza=' + [int]$s.Finestra.Width)
            ('altezza='   + [int]$s.Finestra.Height)
            ('divisorio=' + $larg)
            ('selezione=' + $sel)
        ) | Set-Content -LiteralPath (Get-PercorsoStato) -Encoding UTF8 -ErrorAction Stop
    } catch { }
}

# ------------------------------------------------------------
#   Nomi e colori dei gruppi, icone delle categorie
# ------------------------------------------------------------
$script:Livelli = [ordered]@{
    Sicuro       = @{ Nome = 'Sicure';       Uno = 'sicura';       Colore = '@OK@';      Frase = 'Cancellano solo file che Windows ricrea da solo. Si possono eseguire quando si vuole.' }
    Avanzato     = @{ Nome = 'Avanzate';     Uno = 'avanzata';     Colore = '@AVVISO@';  Frase = 'Hanno effetti collaterali: chiudono Esplora risorse, fermano servizi o durano decine di minuti. Chiedono conferma.' }
    Riavvio      = @{ Nome = 'Con riavvio';  Uno = 'con riavvio';  Colore = '@RIAVVIO@'; Frase = 'Hanno effetto dopo il riavvio. Servono a riparare una rete rotta, non come manutenzione periodica.' }
    Sconsigliato = @{ Nome = 'Sconsigliate'; Uno = 'sconsigliata'; Colore = '@ROSSO@';   Frase = 'C''e'' solo il Prefetch: cancellarlo rallenta i primi avvii e recupera pochi MB.' }
}
$script:Categorie = [ordered]@{ Pulizia = 'E74D'; Rete = 'E774'; Manutenzione = 'E90F'; Aggiornamenti = 'E895' }

function Get-LivelloGui {
    param($Task)
    if ($Task.ContainsKey('Sconsigliato') -and $Task.Sconsigliato) { return 'Sconsigliato' }
    return [string]$Task.Livello
}

# ============================================================
#   OUTPUT
# ============================================================

function Add-SegmentoGui {
    param([string]$Testo = '', [string]$Colore = 'Gray', [bool]$ACapo = $true)
    $s = $script:Sync
    if (-not $s.Paragrafo) {
        $p = New-Object System.Windows.Documents.Paragraph
        $p.Margin = New-Object System.Windows.Thickness(0)
        $p.LineHeight = 16
        $s.Paragrafo = $p
    }
    if ($Testo.Length -gt 0) {
        $run = New-Object System.Windows.Documents.Run((ConvertTo-Accenti $Testo))
        $run.Foreground = New-PennelloConsole $Colore
        $s.Paragrafo.Inlines.Add($run)
    }
    if ($ACapo) {
        if ($s.Paragrafo.Inlines.Count -eq 0) {
            $s.Paragrafo.Inlines.Add((New-Object System.Windows.Documents.Run(' ')))
        }
        $s.RtbOut.Document.Blocks.Add($s.Paragrafo)
        $s.Paragrafo = $null
        # Tetto alla memoria: una sessione lunga produrrebbe altrimenti
        # decine di migliaia di blocchi.
        while ($s.RtbOut.Document.Blocks.Count -gt 5000) {
            $s.RtbOut.Document.Blocks.Remove($s.RtbOut.Document.Blocks.FirstBlock)
        }
        $s.TestoVuoto.Visibility = 'Collapsed'
    }
}

function Clear-OutputGui {
    $s = $script:Sync
    $s.RtbOut.Document.Blocks.Clear()
    $s.Paragrafo = $null
    $s.TestoVuoto.Visibility = 'Visible'
}

# Svuota la coda sul thread della UI. Chiamata dal DispatcherTimer.
function Update-OutputGui {
    $s = $script:Sync
    if (-not $s) { return }
    Update-MonitorGui
    $lavorati = 0; $pagina = $false
    while ($s.Coda.Count -gt 0 -and $lavorati -lt 600) {
        $m = $s.Coda.Dequeue()
        $lavorati++
        switch ($m.Tipo) {
            'seg'     { Add-SegmentoGui -Testo $m.Testo -Colore $m.Colore -ACapo $m.ACapo }
            'sezione' {
                $s.Sezione = $m.Nome
                $t = $null
                if ($s.Pagina.Content) { $t = $s.Pagina.Content.FindName('PassoAnalisi') }
                if ($t) { $t.Text = ConvertTo-Accenti $m.Nome }
            }
            'op'      {
                if ($m.Fase -eq 'inizio') { $s.OpCorrente = $m.Id }
                else { $s.Esiti[$m.Id] = $m.Esito }
                $pagina = $true
            }
            'esiti'   { $s.RebootRichiesto = [bool]$m.Reboot }
            'analisi' { $s.Analisi = $m.Dati; $s.Diagnosi = $null }
            'spazio'  { $s.Occupazione = $m.Dati }
            'diagnosi' {
                $s.Diagnosi = $m.Dati
                # La diagnosi suggerisce un insieme: lo si seleziona, ma a
                # eseguirlo e' sempre chi usa lo strumento.
                if ($m.Proposta) {
                    $ids = @(Get-TaskSet -Nome $m.Proposta | ForEach-Object { $_.Id })
                    Set-SelezioneGui -Ids $ids
                    $s.Diagnosi.Proposte = @($ids | ForEach-Object { (Get-Task -Id $_).Nome })
                }
            }
            'fine'    { $s.Finito = $true }
        }
    }
    if ($lavorati -gt 0) { $s.RtbOut.ScrollToEnd() }
    if ($pagina) { Update-PiedeGui; if ($s.Scheda -eq 'operazioni') { Show-PaginaGui } }
    if ($s.Finito -and $s.Coda.Count -eq 0 -and $s.InCorso) { Complete-LavoroGui }
}

# ============================================================
#   ESECUZIONE
# ============================================================

function Start-LavoroGui {
    param([string]$Modo, [string[]]$Ids = @(), [switch]$Rapida)

    $s = $script:Sync
    if ($s.InCorso) { return }

    $s.InCorso         = $true
    $s.Modo            = $Modo
    $s.Rapida          = [bool]$Rapida
    $s.Annulla         = $false
    $s.Finito          = $false
    $s.RebootRichiesto = $false
    $s.Sezione         = 'Raccolta dei dati...'

    if ($Modo -eq 'task') {
        $s.CorsaSimulata = [bool]$s.ChkSimula.IsChecked
        $s.CodaIds = @($Ids); $s.Esiti = @{}; $s.OpCorrente = ''; $s.Fase = 'corsa'
        foreach ($k in @($s.Aperti.Keys | Where-Object { $_ -like 'op:*' })) { $s.Aperti.Remove($k) }
        $s.Scheda = 'operazioni'
    } elseif ($Modo -eq 'spazio') { $s.Scheda = 'spazio' }
    else { $s.Scheda = 'analisi' }

    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.ThreadOptions  = 'ReuseThread'
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('sync',    $s)
    $rs.SessionStateProxy.SetVariable('radice',  $s.Radice)
    $rs.SessionStateProxy.SetVariable('logPath', $s.LogPath)
    # Lo storico e la configurazione vivono nel processo principale:
    # senza passarli, nel runspace resterebbero vuoti e il confronto
    # con l'esecuzione precedente non verrebbe mai scritto.
    $rs.SessionStateProxy.SetVariable('storicoPath', (Join-Path $s.Radice 'logs\storico.txt'))
    $rs.SessionStateProxy.SetVariable('configPath',  (Join-Path $s.Radice 'Toolbox.conf'))
    $rs.SessionStateProxy.SetVariable('modo',    $Modo)
    $rs.SessionStateProxy.SetVariable('taskIds', [string[]]$Ids)
    $rs.SessionStateProxy.SetVariable('dryRun',  [bool]$s.ChkSimula.IsChecked)
    $rs.SessionStateProxy.SetVariable('rapida',  [bool]$Rapida)

    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($script:CodiceWorker)

    $s.Ps       = $ps
    $s.Runspace = $rs
    $s.Handle   = $ps.BeginInvoke()
    Update-StatoGui
}

function Complete-LavoroGui {
    $s = $script:Sync
    try { if ($s.Ps -and $s.Handle) { $s.Ps.EndInvoke($s.Handle) | Out-Null } } catch { }
    try { if ($s.Ps) { $s.Ps.Dispose() } } catch { }
    try { if ($s.Runspace) { $s.Runspace.Close(); $s.Runspace.Dispose() } } catch { }
    $s.Ps = $null; $s.Runspace = $null; $s.Handle = $null
    $s.InCorso = $false

    if ($s.Modo -eq 'task') {
        $s.Fase = 'fine'; $s.OpCorrente = ''
        foreach ($id in @($s.Esiti.Keys)) {
            $e = $s.Esiti[$id]
            if ($s.CorsaSimulata) { $s.Misure[$id] = $e }
            else {
                # Cio' che e' stato pulito non e' piu' da pulire: la vecchia
                # misura non vale piu', e la composizione del disco si corregge.
                $s.Misure.Remove($id)
                Remove-VocePulita -Id $id
            }
        }
    }
    $s.UltimaAnalisi = Get-UltimaAnalisi -File (Join-Path $s.Radice 'logs\storico.txt')
    Update-StatoGui

    if ($s.RebootRichiesto -and -not $s.CorsaSimulata) {
        $testo = 'Alcune modifiche diventano effettive solo dopo il riavvio del computer. Riavviare adesso? Il riavvio parte fra 60 secondi e si puo'' annullare digitando "shutdown /a" in un prompt.'
        if (Show-MessaggioGui -Titolo 'Serve un riavvio' -Pulsanti YesNo -Si 'Riavvia fra un minuto' -No 'Piu'' tardi' -Icona Warning -Testo $testo) {
            Write-Log 'Riavvio avviato dalla GUI' 'INFO'
            Start-Process 'shutdown.exe' -ArgumentList '/r','/t','60','/c','Riavvio richiesto da System Toolbox.' -WindowStyle Hidden
        } else {
            Write-Log 'Riavvio rimandato dall utente (GUI)' 'INFO'
        }
    }

    # La finestra era stata chiusa durante il lavoro: ora che e' finito
    # (e dopo l'eventuale domanda sul riavvio) si chiude davvero.
    if ($s.ChiudiAlTermine) {
        $s.ChiudiAlTermine = $false
        $s.Finestra.Close()
    }
}

function Remove-VocePulita {
    param([string]$Id)
    $o = $script:Sync.Occupazione
    if (-not $o) { return }
    foreach ($g in $o.Gruppi) {
        if ($g.Chiave -ne 'pul') { continue }
        $tolta = [long]0
        foreach ($v in @($g.Voci)) { if ($v.Id -eq $Id) { $tolta += [long]$v.Byte } }
        $g.Voci = @($g.Voci | Where-Object { $_.Id -ne $Id })
        $g.Byte = [long]$g.Byte - $tolta
        $o.Usati = [long]$o.Usati - $tolta
    }
}

# ============================================================
#   ASPETTO DELLA FINESTRA IN OGNI MOMENTO
# ============================================================

function Show-PaginaGui {
    $s = $script:Sync
    $testo = ($s.Scheda -eq 'testo')
    $s.PanTesto.Visibility  = $(if ($testo) { 'Visible' } else { 'Collapsed' })
    $s.PagScorri.Visibility = $(if ($testo) { 'Collapsed' } else { 'Visible' })
    $s['Sch_' + $s.Scheda].IsChecked = $true
    if ($testo) { return }
    $xaml = switch ($s.Scheda) {
        'operazioni' { Get-PaginaOperazioni }
        'analisi'    { Get-PaginaAnalisi }
        'spazio'     { Get-PaginaSpazio }
        default      { Get-PaginaInizio }
    }
    # Stessa pagina: si resta dove si era. Pagina nuova: dall'inizio.
    $y = $(if ($s.SchedaVista -eq $s.Scheda) { $s.PagScorri.VerticalOffset } else { 0 })
    $s.Pagina.Content = ConvertFrom-XamlGui $xaml
    $s.SchedaVista = $s.Scheda
    $s.PagScorri.ScrollToVerticalOffset($y)
    $gira = $s.Pagina.Content.FindName('Gira')
    if ($gira -and [System.Windows.SystemParameters]::ClientAreaAnimation) {
        $gira.RenderTransform = New-Object System.Windows.Media.RotateTransform
        $an = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 360, (New-Object System.Windows.Duration([timespan]::FromSeconds(1.2))))
        $an.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
        $gira.RenderTransform.BeginAnimation([System.Windows.Media.RotateTransform]::AngleProperty, $an)
    }
}

# Tutto cio' che dipende dallo stato, in un colpo solo.
function Update-StatoGui {
    $s = $script:Sync
    $s.Corpo.Visibility = $(if ($s.Monitor) { 'Collapsed' } else { 'Visible' })
    $s.Mon.Visibility   = $(if ($s.Monitor) { 'Visible' } else { 'Collapsed' })
    $s.BtnMonitor.Foreground  = New-PennelloGui $(if ($s.Monitor) { 'ACCENTOT' } else { 'TESTO2' })
    $s.BtnMonitor.Background  = $(if ($s.Monitor) { New-PennelloGui 'ACCENTOV' } else { [System.Windows.Media.Brushes]::Transparent })
    $s.BtnMonitor.BorderBrush = $(if ($s.Monitor) { New-PennelloGui 'ACCENTOT' } else { [System.Windows.Media.Brushes]::Transparent })
    $libero = -not $s.InCorso
    foreach ($c in $s.Caselle.Values) { $c.IsEnabled = $libero }
    foreach ($c in $s.CaselleGruppo.Values) { $c.IsEnabled = $libero }
    $s.BtnConsigliata.IsEnabled = $libero
    $s.BtnNessuna.IsEnabled     = $libero
    $s.BtnPulisciOut.IsEnabled  = $libero
    $n = 0
    if ($s.Analisi -and -not $s.Diagnosi) { $n = @($s.Analisi.Avvisi).Count }
    $s.BadgeAvv.Visibility = $(if ($n) { 'Visible' } else { 'Collapsed' })
    $s.ContaAvv.Text = [string]$n
    Update-ConteggioGui
    Show-PaginaGui
}

# Cambia la selezione senza passare dai singoli clic.
function Set-SelezioneGui {
    param([string[]]$Ids = @(), [switch]$Aggiungi)
    $s = $script:Sync
    foreach ($id in $s.Caselle.Keys) {
        if ($Ids -contains $id) { $s.Caselle[$id].IsChecked = $true }
        elseif (-not $Aggiungi) { $s.Caselle[$id].IsChecked = $false }
    }
    if ($s.Fase -eq 'fine') { $s.Fase = 'scelta' }
}

function Get-PresetGui {
    param([string]$Nome)
    if ($Nome -eq 'Consigliata') { return @(@(Get-TaskSet -Nome 'PuliziaSicura') + @(Get-TaskSet -Nome 'RetePulizia') | ForEach-Object { $_.Id }) }
    return @(Get-TaskSet -Nome $Nome | ForEach-Object { $_.Id })
}

function Select-PresetGui {
    param([string]$Nome)
    Set-SelezioneGui -Ids (Get-PresetGui $Nome)
    Update-ConteggioGui
}

function Get-SelezioneGui {
    $s = $script:Sync
    $scelti = @()
    # L'ordine del registro conta: la pulizia va fatta prima della rete.
    foreach ($t in (Get-AllTask)) {
        if ($s.Caselle.ContainsKey($t.Id) -and $s.Caselle[$t.Id].IsChecked) { $scelti += $t }
    }
    return $scelti
}

# Caselle dei gruppi, contatori, spazio misurato e barra in basso.
function Update-ConteggioGui {
    $s = $script:Sync
    if (-not $s -or -not $s.TxtConteggio) { return }
    foreach ($k in $s.CaselleGruppo.Keys) {
        $ids = $s.IdsGruppo[$k]
        $n = @($ids | Where-Object { $s.Caselle[$_].IsChecked }).Count
        $s.CaselleGruppo[$k].IsChecked = $(if ($n -eq 0) { $false } elseif ($n -eq $ids.Count) { $true } else { $null })
        $s.ContiGruppo[$k].Text = '{0} di {1}' -f $n, $ids.Count
    }
    foreach ($id in $s.SpaziRiga.Keys) {
        $t = ''
        if ($s.Misure.ContainsKey($id) -and (Get-Task -Id $id).Categoria -eq 'Pulizia' -and -not (Get-Task -Id $id).ContainsKey('SenzaMisura')) {
            $t = $(if ($s.Misure[$id].Byte -gt 0) { Format-Dim $s.Misure[$id].Byte } else { 'vuota' })
        }
        $s.SpaziRiga[$id].Text = $t
    }
    $sel = @(Get-SelezioneGui | ForEach-Object { $_.Id })
    $cons = Get-PresetGui 'Consigliata'
    $uguale = ($sel.Count -eq $cons.Count -and @($sel | Where-Object { $cons -notcontains $_ }).Count -eq 0)
    $s.BtnConsigliata.Foreground  = New-PennelloGui $(if ($uguale) { 'ACCENTOT' } else { 'TESTO' })
    $s.BtnConsigliata.Background  = New-PennelloGui $(if ($uguale) { 'ACCENTOV' } else { 'RIALZO' })
    $s.BtnConsigliata.BorderBrush = New-PennelloGui $(if ($uguale) { 'ACCENTOT' } else { 'BORDO2' })
    $n = $(if ($s.Fase -eq 'scelta') { $sel.Count } else { @($s.CodaIds).Count })
    $s.ContaOp.Text = [string]$n
    $s.BadgeOp.Visibility = $(if ($n) { 'Visible' } else { 'Collapsed' })
    Update-PiedeGui
}

function Update-PiedeGui {
    $s = $script:Sync
    $corsa  = ($s.InCorso -and $s.Modo -eq 'task')
    $scelta = (-not $corsa -and -not $s.Monitor)
    $simula = [bool]$s.ChkSimula.IsChecked
    $vedi = { param($C, $Si) $C.Visibility = $(if ($Si) { 'Visible' } else { 'Collapsed' }) }
    & $vedi $s.ChkRipristino $scelta
    & $vedi $s.ChkSimula     $scelta
    & $vedi $s.BtnEsegui     $scelta
    & $vedi $s.BtnInterrompi $corsa
    & $vedi $s.BtnPausa      ($s.Monitor -and -not $corsa)
    & $vedi $s.BtnTorna      ($s.Monitor -and -not $corsa)
    $giallo = (($scelta -and $simula) -or ($corsa -and $s.CorsaSimulata))
    $s.Piede.Background  = New-PennelloGui $(if ($giallo) { 'AVVISOV' } else { 'BARRA' })
    $s.Piede.BorderBrush = New-PennelloGui $(if ($giallo) { 'AVVISOB' } else { 'BORDO' })

    # Avanzamento anche sull'icona nella barra delle applicazioni.
    $s.Avanzamento.ProgressState = $(if ($corsa) { 'Normal' } elseif ($s.InCorso) { 'Indeterminate' } else { 'None' })

    if ($corsa) {
        $fatte = $s.Esiti.Count; $tot = @($s.CodaIds).Count
        $s.Avanzamento.ProgressValue = $fatte / [math]::Max(1, $tot)
        $sec = 0
        foreach ($id in $s.CodaIds) { if (-not $s.Esiti.ContainsKey($id)) { $sec += [int](Get-Task -Id $id).Stima } }
        $s.TxtConteggio.Text = $(if ($s.CorsaSimulata) { 'Simulazione in corso' } else { 'Operazioni in corso' })
        $s.TxtStato.Text = ConvertTo-Accenti $(if ($s.ChiudiAlTermine) { 'La finestra si chiude appena finisce l''operazione in corso.' } elseif ($s.Annulla) { 'Si ferma appena finisce l''operazione in corso.' } else { '{0} di {1} completate{2}' -f $fatte, $tot, $(if ($sec -gt 0 -and -not $s.CorsaSimulata) { ', restano ' + (Format-Stima $sec) } else { '' }) })
        $s.BtnInterrompi.IsEnabled = -not $s.Annulla
        return
    }
    if ($s.Monitor) {
        $s.TxtConteggio.Text = $(if ($s.MonPausa) { 'Monitor in pausa' } else { 'Monitor attivo' })
        $s.TxtStato.Text = $(if ($s.MonPausa) { 'I valori sono fermi' } else { 'Legge soltanto, si aggiorna ogni pochi secondi' })
        $s.TxtPausa.Text = $(if ($s.MonPausa) { 'Riprendi' } else { 'Pausa' })
        $s.IcoPausa.Text = [string][char]$(if ($s.MonPausa) { 0xE768 } else { 0xE769 })
        return
    }

    $scelti    = @(Get-SelezioneGui)
    $consiglio = Get-ConsiglioRipristino -Tasks $scelti
    $attivo    = [bool]$s.ChkRipristino.IsChecked
    $costo     = (Get-Task -Id 'maint_restorepoint').Stima

    $s.ChkRipristino.IsEnabled = -not $simula
    $nota = $(if ($simula) { 'Non serve in simulazione' } elseif ($attivo) { 'Aggiunge ' + (Format-Stima $costo) } elseif ($scelti.Count -and $consiglio.Consigliato) { 'Consigliato per questa selezione' } else { 'Non serve per questa selezione' })
    $s.TxtRipristino.Text = $nota
    $s.TxtRipristino.Foreground = New-PennelloGui $(if (-not $simula -and -not $attivo -and $scelti.Count -and $consiglio.Consigliato) { 'AVVISO' } else { 'TESTO2' })
    $s.TxtSimula.Text = ConvertTo-Accenti $(if ($simula) { 'Nessun file verra'' cancellato' } else { 'Prova senza toccare niente' })

    $s.BtnEsegui.IsEnabled = ($scelti.Count -gt 0 -and -not $s.InCorso)
    $verbo = $(if ($simula) { 'Simula' } else { 'Esegui' })
    $s.TxtEsegui.Text = $(if ($scelti.Count) { '{0} {1}' -f $verbo, (Format-Conta $scelti.Count 'operazione' 'operazioni') } else { $verbo })
    $s.BtnEsegui.Background  = $(if ($simula) { [System.Windows.Media.Brushes]::Transparent } else { New-PennelloGui 'ACCENTO' })
    $s.BtnEsegui.BorderBrush = New-PennelloGui $(if ($simula) { 'AVVISO' } else { 'ACCENTO' })
    if ($simula -and $s.BtnEsegui.IsEnabled) { $s.BtnEsegui.Foreground = New-PennelloGui 'AVVISO' } else { $s.BtnEsegui.ClearValue([System.Windows.Controls.Control]::ForegroundProperty) }

    if ($s.InCorso) {
        $s.TxtConteggio.Text = $(switch ($s.Modo) { 'spazio' { 'Misura in corso' } 'diagnosi' { 'Diagnosi in corso' } default { 'Analisi in corso' } })
        $s.TxtStato.Text = 'Legge soltanto, non modifica nulla'
        return
    }
    if ($scelti.Count -eq 0) {
        $s.TxtConteggio.Text = 'Nessuna operazione scelta'
        $s.TxtStato.Text = 'Spunta qualcosa nell''elenco'
        return
    }
    $secondi = Get-StimaTotale -Tasks $scelti
    if ($attivo -and -not $simula) { $secondi += $costo }
    $spazio = [double]0
    foreach ($t in $scelti) { if ($s.Misure.ContainsKey($t.Id)) { $spazio += $s.Misure[$t.Id].Byte } }
    $st = Format-Stima $secondi
    $frase = $st.Substring(0, 1).ToUpper() + $st.Substring(1)
    if ($spazio -gt 0) { $frase += ', {0} da liberare' -f (Format-Dim $spazio) }
    if (@($scelti | Where-Object { $_.Livello -eq 'Riavvio' }).Count -gt 0) { $frase += ', poi serve il riavvio' }
    $s.TxtConteggio.Text = Format-Conta $scelti.Count 'operazione scelta' 'operazioni scelte'
    $s.TxtStato.Text = $frase
}

function Update-ColonneGui {
    $s = $script:Sync
    $max = [math]::Max(330.0, $s.Piede.ActualWidth - 4 - 560)
    $s.ColSinistra.Width = New-Object System.Windows.GridLength([math]::Min($max, [math]::Max(330.0, $s.LargElenco)))
}

# Il bordo basso sfuma dove il contenuto continua: si capisce che
# c'e' altro, e nessuna riga sembra tagliata a meta'.
function Update-SfumaGui {
    param($Scorri)
    $c = $Scorri.Template.FindName('PART_ScrollContentPresenter', $Scorri)
    if (-not $c) { return }
    $h = $Scorri.ViewportHeight
    if ($h -lt 80 -or ($Scorri.ExtentHeight - $Scorri.VerticalOffset - $h) -le 26) { $c.OpacityMask = $null; return }
    $b = New-Object System.Windows.Media.LinearGradientBrush
    $b.MappingMode = 'Absolute'
    $b.StartPoint = New-Object System.Windows.Point(0, ($h - 34))
    $b.EndPoint   = New-Object System.Windows.Point(0, $h)
    $b.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.Colors]::Black, 0)))
    $b.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.Colors]::Transparent, 1)))
    $b.Freeze()
    $c.OpacityMask = $b
}

# ============================================================
#   AZIONI
#   Ogni pulsante porta nel Tag "azione" oppure "azione:parametro".
# ============================================================
function Invoke-AzioneGui {
    param([string]$Tag, $Mittente = $null)
    $s = $script:Sync
    $az, $par = $Tag -split ':', 2
    $libero = -not $s.InCorso
    switch ($az) {
        'scheda'    { $s.Scheda = $par; Show-PaginaGui }
        'spazio'    { Set-MonitorGui $false; $s.Scheda = 'spazio'; Update-StatoGui }
        'monitor'   { Set-MonitorGui (-not $s.Monitor) }
        'pausa'     { $s.MonPausa = -not $s.MonPausa; Update-PiedeGui }
        'risorsa'   { $s.MonRisorsa = $par; $s.MonScelta = $true; $s.MonAperti.Clear(); Update-CentroMonitor }
        'periodo'   { $s.MonPeriodo = $par; $s.MonAperti.Clear(); Update-CentroMonitor }
        'registro'  { Switch-RegistratoreGui }
        'chi'       {
            $p = @($s.MonClassifica)[[int]$par]
            if ($p) { if ($s.MonAperti.ContainsKey($p.Processo)) { $s.MonAperti.Remove($p.Processo) } else { $s.MonAperti[$p.Processo] = $true }; Update-CentroMonitor }
        }
        'avvio'     { Show-AvvioGui }
        'log'       {
            $cartella = Split-Path $s.LogPath -Parent
            if (Test-Path -LiteralPath $cartella) { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $cartella) }
        }
        'preset'    { if ($libero) { Set-SelezioneGui -Ids $(if ($par -eq 'Nessuna') { @() } else { Get-PresetGui $par }); Update-ConteggioGui; Show-PaginaGui } }
        'aggiungi'  {
            if ($libero) {
                $ids = $(if (Get-Task -Id $par) { @($par) } else { Get-PresetGui $par })
                Set-SelezioneGui -Ids $ids -Aggiungi
                $s.Scheda = 'operazioni'; Update-ConteggioGui; Show-PaginaGui
            }
        }
        'operazione' { if ($s.Fase -eq 'fine') { $s.Fase = 'scelta' }; Update-ConteggioGui; if ($s.Scheda -eq 'operazioni') { Show-PaginaGui } }
        'gruppo'    {
            if ($libero) {
                $ids = $s.IdsGruppo[$par]
                $tutte = (@($ids | Where-Object { -not $s.Caselle[$_].IsChecked }).Count -eq 0)
                foreach ($id in $ids) { $s.Caselle[$id].IsChecked = -not $tutte }
                Invoke-AzioneGui 'operazione'
            }
        }
        'descrizione' {
            $d = $s.Descrizioni[$par]; $chiusa = ($d.Visibility -ne 'Visible')
            $d.Visibility = $(if ($chiusa) { 'Visible' } else { 'Collapsed' })
            $Mittente.Content = [string][char]$(if ($chiusa) { 0xE70E } else { 0xE70D })
        }
        'chiudi'    {
            $v = $s.RigheGruppo[$par]; $chiuso = $s.GruppiChiusi.ContainsKey($par)
            if ($chiuso) { $s.GruppiChiusi.Remove($par) } else { $s.GruppiChiusi[$par] = $true }
            $Mittente.Content = [string][char]$(if ($chiuso) { 0xE70E } else { 0xE70D })
            $v.Visibility = $(if ($chiuso) { 'Visible' } else { 'Collapsed' })
        }
        'apri'      { if ($s.Aperti.ContainsKey($par)) { $s.Aperti.Remove($par) } else { $s.Aperti[$par] = $true }; Show-PaginaGui }
        'aggiorna'  { Update-PiedeGui }
        'simula'    { if ($s.Fase -eq 'fine') { $s.Fase = 'scelta' }; Update-ConteggioGui; if ($s.Scheda -eq 'operazioni') { Show-PaginaGui } }
        'esegui'    { Invoke-EsecuzioneGui }
        'davvero'   { $s.ChkSimula.IsChecked = $false; $s.Fase = 'scelta'; Update-ConteggioGui; Show-PaginaGui }
        'nuova'     { $s.Fase = 'scelta'; Update-ConteggioGui; Show-PaginaGui }
        'interrompi' { $s.Annulla = $true; Update-PiedeGui; if ($s.Scheda -eq 'operazioni') { Show-PaginaGui } }
        'analisi'   { if ($libero) { Set-MonitorGui $false; Start-LavoroGui -Modo 'analisi' -Rapida:($par -eq 'rapida') } }
        'diagnosi'  { if ($libero) { Start-LavoroGui -Modo 'diagnosi' -Ids @($par) } }
        'misura'    { if ($libero) { Start-LavoroGui -Modo 'spazio' } }
        'report'    { Export-ReportGui }
        'pulisci'   { if ($libero) { Clear-OutputGui } }
        'copia'     {
            $r = New-Object System.Windows.Documents.TextRange($s.RtbOut.Document.ContentStart, $s.RtbOut.Document.ContentEnd)
            if ($r.Text.Trim()) { [System.Windows.Clipboard]::SetText($r.Text) }
        }
        'apriuri'   { Start-Process $par -ErrorAction Stop }
        'cartella'  { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $env:USERPROFILE) }
        'mostra'    {
            if (Test-Path -LiteralPath $par) { Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $par) }
            else { [void](Show-MessaggioGui -Titolo 'File non trovato' -Testo 'Il file non c''e'' piu'': e'' stato spostato o cancellato dopo la misura.') }
        }
    }
}

function Set-MonitorGui {
    param([bool]$Acceso)
    $s = $script:Sync
    if ($s.Monitor -eq $Acceso) { return }
    $s.Monitor = $Acceso
    if ($Acceso) {
        $s.MonScelta = $false; $s.MonPeriodo = ''; $s.MonPausa = $false; $s.MonAperti.Clear()
        New-CentroMonitor
        Start-MonitorGui
    }
    Update-StatoGui
    # Le letture c'erano gia': si vedono subito, senza aspettare la prossima.
    if ($Acceso) { Update-CentroMonitor; Update-LatoMonitor }
}

# ============================================================
#   COSTRUZIONE DELLA FINESTRA
# ============================================================

# L'elenco delle operazioni: per ogni categoria, un gruppo per
# livello. Il rischio si legge una volta sola, nel titolo del gruppo,
# e la casella del titolo sceglie tutto il gruppo.
function Initialize-ElencoGui {
    $s = $script:Sync
    $x = '<StackPanel>'
    foreach ($categoria in @('Pulizia','Rete','Manutenzione','Aggiornamenti')) {
        $x += '<StackPanel x:Name="Cat_' + $categoria + '"><StackPanel Orientation="Horizontal" Margin="8,14,0,5">' + (Get-IconaXaml $script:Categorie[$categoria] '@TESTO2@' 15) + '<TextBlock FontSize="14" FontWeight="SemiBold" Margin="8,0,0,0" Text="' + $categoria + '"/></StackPanel>'
        $tutte = @(Get-TaskByCategory -Categoria $categoria)
        foreach ($l in $script:Livelli.Keys) {
            $del = @($tutte | Where-Object { (Get-LivelloGui $_) -eq $l })
            if ($del.Count -eq 0) { continue }
            $k = $categoria + '_' + $l
            $s.IdsGruppo[$k] = @($del | ForEach-Object { $_.Id })
            $col = $script:Livelli[$l].Colore
            $x += '<StackPanel x:Name="Gru_' + $k + '"><DockPanel Margin="8,4,4,4"><Button DockPanel.Dock="Right" Style="{DynamicResource Mini}" Tag="chiudi:' + $k + '" Content="&#xE70E;" AutomationProperties.Name="' + (Get-TestoXaml "Mostra o nascondi $categoria, $($script:Livelli[$l].Nome)") + '"/>' +
                  '<TextBlock x:Name="Con_' + $k + '" DockPanel.Dock="Right" FontSize="12" Foreground="@TESTO3@" VerticalAlignment="Center" Margin="8,0,6,0"/>' +
                  '<CheckBox x:Name="Chk_' + $k + '" Tag="gruppo:' + $k + '" Foreground="' + $col + '" FontSize="12" FontWeight="SemiBold" Content="' + $script:Livelli[$l].Nome + '" ToolTip="' + (Get-TestoXaml $script:Livelli[$l].Frase) + '"/></DockPanel><StackPanel x:Name="Rig_' + $k + '">'
            foreach ($t in $del) {
                $x += '<Border x:Name="Riga_' + $t.Id + '" Background="Transparent" CornerRadius="4" Padding="12,4,4,4" ToolTip="' + (Get-TestoXaml 'Doppio clic per eseguire solo questa operazione') + '"><StackPanel><DockPanel>' +
                      '<Button DockPanel.Dock="Right" Style="{DynamicResource Mini}" Tag="descrizione:' + $t.Id + '" Content="&#xE70D;" ToolTip="Descrizione" AutomationProperties.Name="' + (Get-TestoXaml ('Descrizione di ' + $t.Nome)) + '"/>' +
                      '<TextBlock DockPanel.Dock="Right" FontSize="12" Foreground="@TESTO3@" VerticalAlignment="Center" MinWidth="40" TextAlignment="Right" Margin="8,0,6,0" Text="' + (Format-TempoBreve $t.Stima) + '"/>' +
                      '<TextBlock x:Name="Spa_' + $t.Id + '" DockPanel.Dock="Right" FontSize="12" Foreground="@ACCENTOT@" VerticalAlignment="Center" Margin="8,0,0,0"/>' +
                      '<CheckBox x:Name="Op_' + $t.Id + '" Tag="operazione:' + $t.Id + '" AutomationProperties.Name="' + (Get-TestoXaml $t.Nome) + '"><TextBlock TextWrapping="Wrap" Text="' + (Get-TestoXaml $t.Nome) + '"/></CheckBox></DockPanel>' +
                      '<TextBlock x:Name="Des_' + $t.Id + '" Style="{DynamicResource Min}" Margin="28,4,10,4" Visibility="Collapsed" Text="' + (Get-TestoXaml $t.Descrizione) + '"/></StackPanel></Border>'
            }
            $x += '</StackPanel></StackPanel>'
        }
        $x += '</StackPanel>'
    }
    $x += '<TextBlock x:Name="NessunaTrovata" Style="{DynamicResource Sub}" Margin="12,20" Visibility="Collapsed"/></StackPanel>'
    $r = ConvertFrom-XamlGui $x
    [void]$s.PanelTask.Children.Add($r)
    $s.Elenco = $r
    foreach ($k in $s.IdsGruppo.Keys) {
        $s.CaselleGruppo[$k] = $r.FindName('Chk_' + $k)
        $s.ContiGruppo[$k]   = $r.FindName('Con_' + $k)
        $s.RigheGruppo[$k]   = $r.FindName('Rig_' + $k)
    }
    foreach ($t in (Get-AllTask)) {
        $s.Caselle[$t.Id]     = $r.FindName('Op_' + $t.Id)
        $s.SpaziRiga[$t.Id]   = $r.FindName('Spa_' + $t.Id)
        $s.Descrizioni[$t.Id] = $r.FindName('Des_' + $t.Id)
        $riga = $r.FindName('Riga_' + $t.Id)
        $riga.Tag = $t.Id
        $riga.Add_MouseEnter({ param($m, $e) $m.Background = New-PennelloGui 'PASSA' })
        $riga.Add_MouseLeave({ param($m, $e) $m.Background = [System.Windows.Media.Brushes]::Transparent })
        # Doppio clic fuori dalla casella: solo quell'operazione, senza
        # toccare il resto della selezione.
        $riga.Add_MouseLeftButtonDown({ param($m, $e) if ($e.ClickCount -ge 2) { Invoke-SingolaGui ([string]$m.Tag) } })
    }
}

# Ricerca su nome e descrizione. Gruppi e categorie rimasti senza
# voci visibili spariscono.
function Update-FiltroGui {
    $s = $script:Sync
    $q = ([string]$s.TxtCerca.Text).Trim()
    # Maiuscole e accenti non contano: "unita" trova anche la parola accentata.
    $confronto = [System.Globalization.CultureInfo]::InvariantCulture.CompareInfo
    $come = [System.Globalization.CompareOptions]'IgnoreCase, IgnoreNonSpace'
    $s.TxtCercaVuoto.Visibility = $(if ([string]$s.TxtCerca.Text) { 'Collapsed' } else { 'Visible' })
    $tot = 0
    foreach ($categoria in $script:Categorie.Keys) {
        $inCategoria = 0
        foreach ($k in @($s.IdsGruppo.Keys | Where-Object { $_ -like ($categoria + '_*') })) {
            $n = 0
            foreach ($id in $s.IdsGruppo[$k]) {
                $t = Get-Task -Id $id
                $si = (-not $q -or $confronto.IndexOf((ConvertTo-Accenti ($t.Nome + ' ' + $t.Descrizione)), $q, $come) -ge 0)
                $s.Elenco.FindName('Riga_' + $id).Visibility = $(if ($si) { 'Visible' } else { 'Collapsed' })
                if ($si) { $n++ }
            }
            $s.Elenco.FindName('Gru_' + $k).Visibility = $(if ($n) { 'Visible' } else { 'Collapsed' })
            # Cercando, i gruppi chiusi si aprono: altrimenti non si vedrebbe niente.
            $s.RigheGruppo[$k].Visibility = $(if ($q -or -not $s.GruppiChiusi.ContainsKey($k)) { 'Visible' } else { 'Collapsed' })
            $inCategoria += $n
        }
        $s.Elenco.FindName('Cat_' + $categoria).Visibility = $(if ($inCategoria) { 'Visible' } else { 'Collapsed' })
        $tot += $inCategoria
    }
    $v = $s.Elenco.FindName('NessunaTrovata')
    $v.Visibility = $(if ($tot) { 'Collapsed' } else { 'Visible' })
    $v.Text = 'Nessuna operazione contiene "{0}".' -f $q
}

# Costruisce la finestra completa, senza mostrarla: la usano Start-Gui
# e le prove (test\Foto.ps1 e il collaudo), che cosi' vedono quella vera.
function New-FinestraGui {
    param(
        [Parameter(Mandatory=$true)][string]$Radice,
        [Parameter(Mandatory=$true)][string]$LogPath,
        [string]$Tema = '',
        [switch]$DryRun
    )

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml -ErrorAction Stop

    $script:TemaCorrente = $(if ($Tema) { $Tema } else { Get-TemaWindows })
    $script:Colori   = Get-Palette $script:TemaCorrente
    $script:Pennelli = @{}   # i colori dipendono dal tema
    $lettore   = New-Object System.Xml.XmlNodeReader ([xml](Expand-Palette $script:Xaml $script:Colori))
    $finestra  = [Windows.Markup.XamlReader]::Load($lettore)

    Initialize-GdiApi
    # Il logo vero, se c'e' accanto allo strumento; altrimenti
    # quello disegnato da codice, cosi' la finestra ha sempre
    # un'icona anche se il file viene perso in una copia.
    $icona = $null; $logo = $null
    $fileIcona = Join-Path $Radice 'icona.ico'
    if (Test-Path -LiteralPath $fileIcona -ErrorAction SilentlyContinue) {
        try {
            $dec = [System.Windows.Media.Imaging.BitmapDecoder]::Create([Uri]$fileIcona, 'None', 'OnLoad')
            $icona = $dec.Frames[0]
            # Nella testata serve la versione piu' grande contenuta nel file.
            $logo = @($dec.Frames | Sort-Object PixelWidth -Descending)[0]
        } catch { $icona = $null }
    }
    if (-not $icona) { $icona = New-IconaFinestra; $logo = $icona }
    if ($icona) { $finestra.Icon = $icona }

    $s = [hashtable]::Synchronized(@{})
    $s.Coda            = [System.Collections.Queue]::Synchronized((New-Object System.Collections.Queue))
    $s.Report          = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
    $s.Esito           = 0
    $s.Annulla         = $false
    $s.InCorso         = $false
    $s.Finito          = $false
    $s.RebootRichiesto = $false
    $s.ChiudiAlTermine = $false   # chiusura chiesta durante un lavoro
    $s.Paragrafo       = $null
    $s.Radice          = $Radice
    $s.LogPath         = $LogPath
    $s.Finestra        = $finestra
    $s.Ps = $null; $s.Runspace = $null; $s.Handle = $null

    # --- elenco ---
    foreach ($n in @('Caselle','CaselleGruppo','IdsGruppo','ContiGruppo','RigheGruppo','SpaziRiga','Descrizioni','GruppiChiusi')) { $s[$n] = @{} }

    # --- cosa si sta guardando ---
    $s.Scheda = 'inizio'; $s.SchedaVista = ''; $s.Aperti = @{}; $s.Sezione = ''
    $s.Modo = ''; $s.Rapida = $false
    $s.Fase = 'scelta'            # scelta, corsa, fine
    $s.CodaIds = @(); $s.Esiti = @{}; $s.OpCorrente = ''; $s.CorsaSimulata = $false
    $s.Misure = @{}               # spazio per operazione, dall'ultima simulazione
    $s.Analisi = $null; $s.Diagnosi = $null
    $s.UltimaAnalisi = Get-UltimaAnalisi -File (Join-Path $Radice 'logs\storico.txt')
    $s.Occupazione   = Import-Occupazione -File (Join-Path $Radice 'logs\spazio.json')

    # --- monitor ---
    $s.Monitor = $false; $s.MonFerma = $true; $s.MonPausa = $false; $s.MonErrore = ''; $s.MonLavoro = $null
    $s.MonCoda   = [System.Collections.Queue]::Synchronized((New-Object System.Collections.Queue))
    $s.MonStoria = New-Object System.Collections.ArrayList
    $s.MonRisorsa = 'Cpu'; $s.MonScelta = $false; $s.MonPeriodo = ''; $s.MonAperti = @{}; $s.MonClassifica = @(); $s.MonPezzi = $null; $s.MonLatoXaml = ''
    $s.StatoSistema = $null; $s.StatoLavoro = $null
    $s.MonAltezze = @{}; $s.Registratore = $null; $s.RegPunti = $null; $s.RegLetto = [datetime]::MinValue; $s.MonPunti = $null

    foreach ($nome in @('ImgLogo','BtnMonitor','BtnAvvio','BtnLog','IcoAdmin','TxtAdmin','Corpo','ColSinistra','Divisorio','BtnConsigliata','BtnNessuna',
                        'TxtCerca','TxtCercaVuoto','ElencoScorri','PanelTask','Sch_inizio','Sch_operazioni','Sch_analisi','Sch_spazio','Sch_testo',
                        'BadgeOp','ContaOp','BadgeAvv','ContaAvv','PagScorri','Pagina','PanTesto','BtnPulisciOut','TestoVuoto','RtbOut',
                        'Mon','ColMonitor','MonScorri','MonCentro','MonLatoScorri','MonLato','Piede','TxtConteggio','TxtStato',
                        'ChkRipristino','TxtRipristino','ChkSimula','TxtSimula','BtnPausa','IcoPausa','TxtPausa','BtnTorna','BtnInterrompi','BtnEsegui','TxtEsegui','Avanzamento')) {
        $s[$nome] = $finestra.FindName($nome)
        if ($null -eq $s[$nome]) { throw "elemento mancante nella finestra: $nome" }
    }
    $script:Sync = $s
    $s.ImgLogo.Source = $logo

    # Niente ritorno a capo automatico sotto i 660 punti: le tabelle a
    # larghezza fissa prodotte da ConsoleUI.ps1 resterebbero allineate
    # male. Sopra quella soglia il documento segue il pannello.
    $s.RtbOut.Document.PageWidth   = 660
    $s.RtbOut.Document.PagePadding = New-Object System.Windows.Thickness(0)
    $s.RtbOut.Add_SizeChanged({ param($m, $e) $m.Document.PageWidth = [math]::Max(660, $m.ActualWidth - 44) })

    $s.ChkSimula.IsChecked = [bool]$DryRun
    if (-not (Test-Admin)) {
        $s.TxtAdmin.Text       = 'Privilegi limitati'
        $s.IcoAdmin.Text       = [string][char]0xE7BA
        $s.TxtAdmin.Foreground = New-PennelloGui 'AVVISO'
        $s.IcoAdmin.Foreground = New-PennelloGui 'AVVISO'
    }

    Initialize-ElencoGui

    # ---------- eventi ----------
    # Un solo gestore per tutti i pulsanti, presenti e futuri. Un errore
    # qui non deve chiudere la finestra: si scrive nel log e si dice.
    $finestra.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
        param($m, $e)
        $b = $e.OriginalSource
        if ($b.Tag -isnot [string] -or -not $b.Tag) { return }
        try { Invoke-AzioneGui -Tag $b.Tag -Mittente $b }
        catch {
            Write-Log ('Azione {0}: {1}' -f $b.Tag, $_.Exception.Message) 'WARN'
            [void](Show-MessaggioGui -Titolo 'Azione non riuscita' -Icona Warning -Testo $_.Exception.Message)
        }
    })
    $s.TxtCerca.Add_TextChanged({ Update-FiltroGui })
    foreach ($n in @('ElencoScorri','PagScorri','MonScorri','MonLatoScorri')) {
        $s[$n].Add_ScrollChanged({ param($m, $e) if ($e.OriginalSource -eq $m) { Update-SfumaGui $m } })
    }
    # La larghezza scelta per l'elenco si ricorda; se la finestra e'
    # stretta l'elenco cede spazio alle schede, e lo riprende dopo.
    $s.LargElenco = 400.0
    # Si guarda la barra in basso: la griglia, quando il contenuto non ci
    # sta, dichiara la larghezza che vorrebbe e non quella che ha.
    $s.Piede.Add_SizeChanged({ Update-ColonneGui })
    $s.Divisorio.Add_DragCompleted({ $script:Sync.LargElenco = $script:Sync.ColSinistra.ActualWidth; Update-ColonneGui })
    $s.Stretta = $false
    $s.PagScorri.Add_SizeChanged({
        param($m, $e)
        $stretta = ($m.ActualWidth -lt 640)
        if ($stretta -ne $script:Sync.Stretta) { $script:Sync.Stretta = $stretta; if ($script:Sync.Scheda -eq 'analisi') { Show-PaginaGui } }
    })
    # Finestra stretta: la colonna destra del monitor cede spazio.
    $s.Mon.Add_SizeChanged({ param($m, $e) $script:Sync.ColMonitor.Width = New-Object System.Windows.GridLength($(if ($m.ActualWidth -lt 1080) { 280 } else { 340 })) })

    # ---------- timer di svuotamento coda ----------
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [timespan]::FromMilliseconds(80)
    $timer.Add_Tick({ Update-OutputGui })
    $s.Timer = $timer

    $finestra.Add_Loaded({
        $script:Sync.Timer.Start()
        Import-StatoGui
        Update-FiltroGui
        Update-StatoGui
        # Da subito, con calma: chi apre il monitor trova gia' la storia.
        Start-MonitorGui
    })

    $finestra.Add_Closing({
        param($mittente, $evento)
        $s2 = $script:Sync
        # Chiusura durante un lavoro: non si interrompe a meta'. Prima
        # si chiamava Ps.Stop(), che aspetta la fine del comando in
        # corso: con DISM, SFC o un aggiornamento la finestra restava
        # bloccata ("Non risponde") anche per molti minuti, e
        # l'operazione veniva troncata. Ora la finestra resta aperta,
        # si ferma dopo l'operazione in corso e poi si chiude da sola.
        if ($s2.InCorso) {
            $evento.Cancel = $true
            if ($s2.ChiudiAlTermine) { return }   # chiusura gia' richiesta
            $testo = $(if ($s2.Modo -eq 'task') { 'Un''operazione e'' ancora in corso e non va interrotta a meta''. Chiudere la finestra appena finisce? Le operazioni successive non verranno eseguite.' }
                       else { 'Il controllo in corso finisce fra poco. Chiudere la finestra appena termina?' })
            if (Show-MessaggioGui -Titolo 'Lavoro in corso' -Pulsanti YesNo -Si 'Chiudi appena finisce' -No 'Resta aperto' -Icona Warning -Testo $testo) {
                # Nel frattempo il lavoro puo' essere finito: allora si chiude subito.
                if (-not $s2.InCorso) { $evento.Cancel = $false }
                else { $s2.Annulla = $true; $s2.ChiudiAlTermine = $true; Update-PiedeGui; return }
            } else { return }
        }
        Stop-MonitorGui
        try { $s2.Timer.Stop() } catch { }
        Export-StatoGui
        Write-Log 'Finestra chiusa' 'INFO'
    })

    return $finestra
}

function Start-Gui {
    param(
        [Parameter(Mandatory=$true)][string]$Radice,
        [Parameter(Mandatory=$true)][string]$LogPath,
        [switch]$DryRun
    )
    $finestra = New-FinestraGui -Radice $Radice -LogPath $LogPath -DryRun:$DryRun

    # La selezione predefinita si applica solo se non ce n'e' una
    # salvata dalla sessione precedente: sovrascriverla sarebbe
    # esattamente il contrario di ricordarla.
    if (-not (Test-Path -LiteralPath (Get-PercorsoStato) -ErrorAction SilentlyContinue)) {
        Select-PresetGui -Nome 'Consigliata'
    }

    # La console di appoggio viene nascosta solo qui, un istante prima
    # di mostrare la finestra: se qualcosa fosse fallito prima, l'errore
    # resta visibile. Se ShowDialog stesso fallisce, e' il chiamante a
    # rimettere la console in primo piano (vedi Toolbox.ps1).
    Hide-ConsoleWindow
    $finestra.ShowDialog() | Out-Null
}

# ------------------------------------------------------------
#   Esportazione del report dalla finestra
#   L'elenco viene riempito dal thread di lavoro, dalle stesse
#   funzioni che disegnano: qui basta scegliere dove scrivere.
# ------------------------------------------------------------
function Export-ReportGui {
    $s = $script:Sync
    if ($s.Report.Count -eq 0) {
        [void](Show-MessaggioGui -Titolo 'Report vuoto' -Testo 'Non c''e'' ancora niente da esportare: esegui prima un''analisi o una pulizia.')
        return
    }
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = 'Pagina HTML (*.html)|*.html|Testo Markdown (*.md)|*.md'
    $dlg.FileName = ('toolbox_{0}.html' -f (Get-Date -Format 'yyyy-MM-dd_HH-mm'))
    $dlg.InitialDirectory = (Join-Path $s.Radice 'logs')
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

    # Una copia: un lavoro in corso puo' aggiungere righe mentre si scrive.
    Export-ReportFinestra -Percorso $dlg.FileName

    if (Test-Path -LiteralPath $dlg.FileName) {
        if (Show-MessaggioGui -Titolo 'Report esportato' -Pulsanti YesNo -Si 'Apri' -No 'Chiudi' -Testo ('Salvato in ' + $dlg.FileName)) {
            Start-Process $dlg.FileName
        }
    } else {
        [void](Show-MessaggioGui -Titolo 'Report non salvato' -Icona Warning -Testo 'Non riesco a scrivere in quella cartella: scegline un''altra.')
    }
}

function Export-ReportFinestra {
    param([Parameter(Mandatory=$true)][string]$Percorso)
    $s = $script:Sync
    $script:TB_REPBUF = New-Object System.Collections.ArrayList(,$s.Report.ToArray())
    $script:TB_EXIT   = [int]$s.Esito
    $script:TB_REPORT = $Percorso
    try { Export-Report } finally { $script:TB_REPORT = '' }
}

# ------------------------------------------------------------
#   Esecuzione di una singola operazione (doppio clic)
# ------------------------------------------------------------
function Invoke-SingolaGui {
    param([string]$Id)
    $s = $script:Sync
    if ($s.InCorso -or -not $Id) { return }
    $t = Get-Task -Id $Id
    if (-not $t) { return }
    $sim = [bool]$s.ChkSimula.IsChecked
    $icona = 'Question'
    if ($t.Livello -ne 'Sicuro' -and -not $sim) { $icona = 'Warning' }
    if (-not (Show-MessaggioGui -Titolo $(if ($sim) { 'Simulare solo questa operazione?' } else { 'Eseguire solo questa operazione?' }) -Pulsanti YesNo -Si $(if ($sim) { 'Simula' } else { 'Esegui' }) -No 'Annulla' -Icona $icona `
                                -Testo ('Tempo stimato: ' + (Format-Stima $t.Stima) + '.') -Voci @(@{ Nome = $t.Nome; Frase = $t.Descrizione }))) { return }
    Start-LavoroGui -Modo 'task' -Ids @($Id)
}

# ------------------------------------------------------------
#   Avvio con conferme
# ------------------------------------------------------------
function Invoke-EsecuzioneGui {
    $s = $script:Sync
    if ($s.InCorso) { return }
    $scelti = @(Get-SelezioneGui)
    if ($scelti.Count -eq 0) {
        [void](Show-MessaggioGui -Titolo 'Niente da fare' -Testo 'Seleziona almeno un''operazione.')
        return
    }

    $simula = [bool]$s.ChkSimula.IsChecked

    if (-not $simula) {
        $rischiosi = @($scelti | Where-Object {
            $_.Livello -ne 'Sicuro' -or ($_.ContainsKey('Sconsigliato') -and $_.Sconsigliato)
        })
        if ($rischiosi.Count -gt 0) {
            $rip = [bool]$s.ChkRipristino.IsChecked
            $tasti = @(@{ Testo = 'Annulla'; Valore = 'no' })
            if (-not $rip) { $tasti += @{ Testo = 'Crea il punto ed esegui'; Valore = 'punto' } }
            $tasti += @{ Testo = 'Esegui'; Valore = 'si'; Primario = $true }
            $r = Show-DialogoGui -Titolo $(if ($rischiosi.Count -eq 1) { 'Un''operazione ha un impatto sul sistema' } else { '{0} operazioni hanno un impatto sul sistema' -f $rischiosi.Count }) `
                    -Testo $(if ($rip) { 'Prima verra'' creato un punto di ripristino.' } else { 'Non hai chiesto un punto di ripristino: per queste operazioni e'' consigliato.' }) `
                    -Voci @($rischiosi | ForEach-Object { @{ Nome = $_.Nome; Frase = $_.Descrizione } }) -Pulsanti $tasti
            if ($r -eq 'punto') { $s.ChkRipristino.IsChecked = $true }
            elseif ($r -ne 'si') { return }
        }
    }

    $ids = @()
    if ($s.ChkRipristino.IsChecked -and -not $simula) { $ids += 'maint_restorepoint' }
    $ids += @($scelti | ForEach-Object { $_.Id } | Where-Object { $simula -or $_ -ne 'maint_restorepoint' -or $ids -notcontains 'maint_restorepoint' })

    Start-LavoroGui -Modo 'task' -Ids $ids
}

# ------------------------------------------------------------
#   Programmi all'avvio
#   Si apre Impostazioni > App > Avvio: e' la pagina che Microsoft
#   documenta per accenderli e spegnerli (vedi Open-ImpostazioniAvvio).
# ------------------------------------------------------------
function Show-AvvioGui {
    if (-not (Open-ImpostazioniAvvio)) {
        [void](Show-MessaggioGui -Titolo 'Programmi all''avvio' -Icona Warning -Testo 'Non riesco ad aprire Impostazioni > App > Avvio.')
    }
}
