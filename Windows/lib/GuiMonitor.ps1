# ============================================================
#   GuiMonitor.ps1 - la schermata "Monitor risorse"
#
#   I numeri li legge un runspace a parte (Monitor.ps1), che parte
#   con la finestra: ogni 15 secondi quando la schermata e' chiusa,
#   ogni 2 quando si guarda. Aprendola, la storia c'e' gia'.
#
#   La struttura si costruisce una volta e poi se ne aggiornano i
#   valori: riscriverla a ogni lettura farebbe perdere il fuoco
#   della tastiera e i clic fatti in quel momento.
# ============================================================

Set-StrictMode -Version 1.0

$script:Risorse = [ordered]@{
    Cpu   = @{ Nome = 'Processore'; Icona = 'E950'; Chi = 'Chi usa il processore';        Frase = 'Esegue i calcoli. Un picco breve e'' normale, conta se resta alto a lungo.' }
    Ram   = @{ Nome = 'Memoria';    Icona = 'E964'; Chi = 'Chi occupa la memoria';        Frase = 'E'' lo spazio di lavoro dei programmi aperti. Se finisce, Windows usa il disco e tutto rallenta.' }
    Disco = @{ Nome = 'Disco';      Icona = 'EDA2'; Chi = 'Chi legge e scrive';           Frase = 'Quanto tempo il disco passa a lavorare. Al 100% i programmi restano in attesa.' }
    Rete  = @{ Nome = 'Rete';       Icona = 'E774'; Chi = 'Chi e'' collegato a Internet'; Frase = 'I dati che passano adesso, non la velocita'' massima della tua linea. Windows non dice quanti ne usa ogni programma: si contano le connessioni aperte.' }
    Gpu   = @{ Nome = 'Grafica';    Icona = 'E7F4'; Chi = 'Chi usa la scheda grafica';    Frase = 'Disegna finestre, video e giochi.' }
}
$script:RigheMonitor = 6
$script:SecondiStoria = 1800   # quanto indietro si ricorda

# Le risorse per cui Windows tiene il conto dall'accensione, programma
# per programma. Memoria e connessioni hanno senso solo adesso.
$script:TotaliMonitor = @{ Cpu = 'CpuTot'; Disco = 'DiscoTot'; Gpu = 'GpuTot' }

# ------------------------------------------------------------
#   Il codice che legge. Si regola da solo: se le letture sono
#   lente, aspetta di piu' fra l'una e l'altra.
# ------------------------------------------------------------
$script:CodiceMonitor = @'
try {
    . (Join-Path $radice 'lib\Monitor.ps1')
    $giro = $sync.MonGiro
    $stato = New-StatoMonitor
    while (-not $sync.MonFerma -and $sync.MonGiro -eq $giro) {
        $sync.MonVivo = [DateTime]::UtcNow
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $guardato = [bool]$sync.Monitor
        if (-not ($guardato -and $sync.MonPausa)) {
            $c = Read-Monitor -Stato $stato -ConConnessioni:($guardato -and $sync.MonRisorsa -eq 'Rete')
            # Il nome vero dei programmi che non conosciamo, una volta sola.
            foreach ($r in @('Cpu','Ram','Disco','Rete','Gpu','CpuTot','DiscoTot','GpuTot')) {
                foreach ($p in @($c.Programmi.Values | Where-Object { $_[$r] -gt 0 } | Sort-Object { [double]$_[$r] } -Descending | Select-Object -First 7)) {
                    if ($script:ProgrammiNoti.ContainsKey($p.Processo) -or $stato.Descrizioni.ContainsKey($p.Processo)) { continue }
                    $d = ''
                    try { $d = [string](Get-Process -Id $p.Id -ErrorAction Stop).Description } catch { }
                    $stato.Descrizioni[$p.Processo] = $d
                }
            }
            $c.Descrizioni = $stato.Descrizioni.Clone()
            if ($null -ne $c.Cpu -and $sync.MonGiro -eq $giro) { $sync.MonCoda.Enqueue($c) }
        }
        $attesa = [math]::Max(2000 - $sw.ElapsedMilliseconds, $sw.ElapsedMilliseconds)
        if ($stato.Giro -eq 1) { $attesa = 900 } elseif (-not $guardato) { $attesa = 15000 }
        $fino = [DateTime]::UtcNow.AddMilliseconds($attesa)
        while ([DateTime]::UtcNow -lt $fino -and -not $sync.MonFerma -and $sync.MonGiro -eq $giro -and $guardato -eq [bool]$sync.Monitor) { Start-Sleep -Milliseconds 100 }
    }
} catch {
    if ($sync.MonGiro -eq $giro) { $sync.MonErrore = $_.Exception.Message }
} finally {
    if ($stato -and $stato.Sessione) { Remove-CimSession $stato.Sessione -ErrorAction SilentlyContinue }
}
'@

$script:CodiceStato = @'
try {
    foreach ($m in @('Common','Core','Disco','Tasks','Analysis','Monitor')) { . (Join-Path $radice "lib\$m.ps1") }
    if ($configPath) { Import-Configurazione $configPath }
    $sync.StatoSistema = Get-StatoSistema
} catch { $sync.StatoSistema = @{ Voci = @(); SaluteBatteria = $null; Ora = Get-Date } }
'@

function Start-RunspaceGui {
    param([string]$Codice)
    $s = $script:Sync
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.ThreadOptions  = 'ReuseThread'
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('sync', $s)
    $rs.SessionStateProxy.SetVariable('radice', $s.Radice)
    $rs.SessionStateProxy.SetVariable('configPath', (Join-Path $s.Radice 'Toolbox.conf'))
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($Codice)
    return @{ Ps = $ps; Rs = $rs; Handle = $ps.BeginInvoke() }
}

function Close-RunspaceGui {
    param($Lavoro)
    try { [void]$Lavoro.Ps.EndInvoke($Lavoro.Handle) } catch { }
    try { $Lavoro.Ps.Dispose(); $Lavoro.Rs.Close(); $Lavoro.Rs.Dispose() } catch { }
}

function Start-MonitorGui {
    $s = $script:Sync
    $s.MonFerma = $false; $s.MonErrore = ''
    if (-not $s.MonLavoro) {
        $s.MonGiro = [int]$s.MonGiro + 1; $s.MonVivo = [DateTime]::UtcNow
        $s.MonLavoro = Start-RunspaceGui $script:CodiceMonitor
    }
    # Lo stato del sistema costa di piu': si legge solo se si guarda.
    if (-not $s.Monitor) { return }
    $s.Registratore = Get-Registratore -Radice $s.Radice
    $s.RegLetto = [datetime]::MinValue
    $vecchio = (-not $s.StatoSistema -or ((Get-Date) - $s.StatoSistema.Ora).TotalMinutes -gt 10)
    if ($vecchio -and -not $s.StatoLavoro) { $s.StatoLavoro = Start-RunspaceGui $script:CodiceStato }
}

function Stop-MonitorGui { $script:Sync.MonFerma = $true }

# Chiamata dal timer della finestra: raccoglie le letture arrivate e
# chiude i runspace che hanno finito.
function Update-MonitorGui {
    $s = $script:Sync
    if ($s.StatoLavoro -and $s.StatoLavoro.Handle.IsCompleted) {
        Close-RunspaceGui $s.StatoLavoro; $s.StatoLavoro = $null
        if ($s.Monitor) { Update-LatoMonitor }
    }
    if ($s.MonLavoro -and $s.MonLavoro.Handle.IsCompleted) {
        Close-RunspaceGui $s.MonLavoro; $s.MonLavoro = $null
        if ($s.Monitor -and $s.MonErrore) { Show-ErroreMonitor }
    }
    # Dopo lo standby una lettura puo' restare bloccata per sempre, senza
    # errori: il lettore si abbandona e se ne avvia un altro. BeginStop non
    # aspetta; se un giorno si sblocca, vede che il giro e' cambiato ed esce.
    if ($s.MonLavoro -and -not $s.MonFerma -and ([DateTime]::UtcNow - $s.MonVivo).TotalSeconds -gt 60) {
        Write-Log 'Monitor: nessuna lettura da oltre un minuto, riparto' 'INFO'
        try { [void]$s.MonLavoro.Ps.BeginStop($null, $null) } catch { }
        $s.MonLavoro = $null
        Start-MonitorGui
    }
    $nuove = $false
    while ($s.MonCoda.Count -gt 0) {
        $c = $s.MonCoda.Dequeue()
        # Dei campioni passati servono solo i numeri, non i programmi.
        if ($s.MonStoria.Count -gt 0) { $s.MonStoria[$s.MonStoria.Count - 1].Programmi = $null }
        [void]$s.MonStoria.Add($c)
        $nuove = $true
    }
    if (-not $nuove) { return }
    Limit-StoriaMonitor $s.MonStoria
    if (-not $s.Monitor) { return }
    Update-CentroMonitor
    Update-LatoMonitor
}

# Gli ultimi due minuti restano fitti, prima basta una lettura ogni
# quindici secondi: mezz'ora di storia in meno di duecento letture.
function Limit-StoriaMonitor {
    param($Storia)
    $ora = $Storia[$Storia.Count - 1].Ora
    while ($Storia.Count -gt 2 -and ($ora - $Storia[0].Ora).TotalSeconds -gt $script:SecondiStoria + 15) { $Storia.RemoveAt(0) }
    for ($i = 1; $i -lt $Storia.Count - 1 -and ($ora - $Storia[$i].Ora).TotalSeconds -gt 125; ) {
        if (($Storia[$i].Ora - $Storia[$i - 1].Ora).TotalSeconds -lt 14) { $Storia.RemoveAt($i) } else { $i++ }
    }
}

# I minuti mostrati nei grafici: crescono con la storia raccolta.
function Get-MinutiMonitor {
    $st = $script:Sync.MonPunti
    if (-not $st -or $st.Count -lt 2) { return 2 }
    $m = ($st[$st.Count - 1].Ora - $st[0].Ora).TotalMinutes
    foreach ($k in @(2, 4, 10, 20, 30)) { if ($m -le $k * 1.02) { return $k } }
    # Oltre la mezz'ora (registratore) a mezz'ore intere, fino a un giorno.
    return [math]::Min(1440, 30 * [math]::Ceiling($m / 30))
}

# Le scritte sotto il grafico: oltre la mezz'ora, l'ora del giorno.
function Format-AsseMonitor {
    param([double]$Minuti, [double]$Finestra, [datetime]$Ora)
    if ($Finestra -gt 30) { return ('{0:HH:mm}' -f $Ora.AddMinutes(-$Minuti)) }
    return (Format-Conta $Minuti 'minuto fa' 'minuti fa')
}

# I punti dei grafici: prima quelli del registratore, se e' acceso,
# poi le letture fatte da quando la finestra e' aperta. Il file si
# rilegge ogni cinque minuti: il resto lo coprono le letture nuove.
function Update-PuntiMonitor {
    $s = $script:Sync
    $st = $s.MonStoria
    if ($s.Registratore -and $s.Registratore.Acceso -and ((Get-Date) - $s.RegLetto).TotalMinutes -ge 5) {
        $s.RegLetto = Get-Date
        $nuovi = Import-Registro -File (Join-Path $s.Radice 'logs\risorse.csv')
        if ($nuovi.Count -gt 0) { $s.RegPunti = $nuovi }
    }
    $p = New-Object System.Collections.ArrayList
    if ($st.Count -gt 0 -and $s.RegPunti) {
        $limite = $st[0].Ora.AddSeconds(-20)
        foreach ($r in $s.RegPunti) { if ($r.Ora -lt $limite) { [void]$p.Add($r) } else { break } }
    }
    $p.AddRange($st)
    $s.MonPunti = $p
}

function Show-ErroreMonitor {
    $s = $script:Sync
    Write-Log ('Monitor: ' + $s.MonErrore) 'WARN'
    $s.MonCentro.Content = ConvertFrom-XamlGui ('<StackPanel>' + (Get-TestataXaml 'Il monitor non riesce a leggere i dati di Windows' $s.MonErrore) + '</StackPanel>')
    $s.MonPezzi = $null
}

# ------------------------------------------------------------
#   Struttura
# ------------------------------------------------------------
function Get-GraficoXaml {
    param([string]$Nome)
    return '<Grid Margin="0,4,0,0"><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="70"/></Grid.ColumnDefinitions><Grid.RowDefinitions><RowDefinition Height="112"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>' +
        '<Grid x:Name="' + $Nome + '_tela" Background="Transparent">' +
        '<Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0" VerticalAlignment="Top"/><Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0" VerticalAlignment="Center"/><Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0" VerticalAlignment="Bottom"/>' +
        '<Canvas ClipToBounds="True"><Polygon x:Name="' + $Nome + '_area" Fill="@ACCENTOT@" Opacity="0.13"/><Polyline x:Name="' + $Nome + '_linea" Stroke="@ACCENTOT@" StrokeThickness="2" StrokeLineJoin="Round"/></Canvas>' +
        '<Canvas><Ellipse x:Name="' + $Nome + '_punto" Width="10" Height="10" Fill="@ACCENTOT@" Stroke="@FONDO@" StrokeThickness="2" Visibility="Hidden"/>' +
        '<Rectangle x:Name="' + $Nome + '_filo" Width="1" Height="112" Fill="@TESTO3@" Visibility="Hidden"/>' +
        '<Border x:Name="' + $Nome + '_lett" Background="@RIALZO@" BorderBrush="@BORDO2@" BorderThickness="1" CornerRadius="4" Padding="8,2" Visibility="Hidden"><TextBlock x:Name="' + $Nome + '_testo" FontSize="12"/></Border></Canvas></Grid>' +
        '<TextBlock x:Name="' + $Nome + '_max" Grid.Column="1" Margin="8,-8,0,0" FontSize="12" Foreground="@TESTO3@" VerticalAlignment="Top"/><TextBlock x:Name="' + $Nome + '_meta" Grid.Column="1" Margin="8,0,0,0" FontSize="12" Foreground="@TESTO3@" VerticalAlignment="Center"/><TextBlock Text="0" Grid.Column="1" Margin="8,0,0,-8" FontSize="12" Foreground="@TESTO3@" VerticalAlignment="Bottom"/>' +
        '<Grid Grid.Row="1" Margin="0,6,0,0"><TextBlock x:Name="' + $Nome + '_da" FontSize="12" Foreground="@TESTO3@"/><TextBlock x:Name="' + $Nome + '_mezzo" FontSize="12" Foreground="@TESTO3@" HorizontalAlignment="Center"/><TextBlock Text="adesso" FontSize="12" Foreground="@TESTO3@" HorizontalAlignment="Right"/></Grid></Grid>'
}

function New-CentroMonitor {
    $s = $script:Sync
    $x = '<StackPanel><Border x:Name="V" CornerRadius="8" BorderThickness="1" Padding="14,12"><DockPanel><TextBlock x:Name="V_ico" DockPanel.Dock="Left" Style="{DynamicResource Ico}" FontSize="19" VerticalAlignment="Top" Margin="0,4,13,0"/>' +
         '<StackPanel><TextBlock x:Name="V_titolo" Style="{DynamicResource H2}" Text="Lettura in corso..."/><TextBlock x:Name="V_testo" Style="{DynamicResource Sub}" Margin="0,4,0,0"/><TextBlock x:Name="V_aiuto" Style="{DynamicResource Sub}" Margin="0,4,0,0"/></StackPanel></DockPanel></Border>' +
         '<Border Margin="0,16,0,18" BorderBrush="@BORDO@" BorderThickness="1" CornerRadius="8" Background="@PANNELLO@"><UniformGrid Rows="1">'
    $i = 0
    foreach ($r in $script:Risorse.Keys) {
        $x += '<Border x:Name="T_' + $r + '" BorderBrush="@BORDO@" BorderThickness="' + $(if ($i) { '1,0,0,0' } else { '0' }) + '"><Button Tag="risorsa:' + $r + '" Style="{DynamicResource Riga}" Padding="12,10" AutomationProperties.Name="' + $script:Risorse[$r].Nome + '"><StackPanel>' +
              '<StackPanel Orientation="Horizontal">' + (Get-IconaXaml $script:Risorse[$r].Icona '@TESTO2@' 14) + '<TextBlock Margin="7,0,0,0" Foreground="@TESTO2@" Text="' + $script:Risorse[$r].Nome + '"/></StackPanel>' +
              '<TextBlock x:Name="T_' + $r + '_val" FontSize="20" FontWeight="SemiBold" Text="-"/>' +
              '<StackPanel Orientation="Horizontal"><TextBlock x:Name="T_' + $r + '_avv" Style="{DynamicResource Ico}" Text="&#xE7BA;" FontSize="11" Foreground="@AVVISO@" Margin="0,0,5,0" Visibility="Collapsed"/><TextBlock x:Name="T_' + $r + '_stato" FontSize="12" Foreground="@TESTO2@" TextTrimming="CharacterEllipsis"/></StackPanel>' +
              '<TextBlock x:Name="T_' + $r + '_tot" FontSize="12" Foreground="@TESTO3@" TextTrimming="CharacterEllipsis" ToolTip="Da quando il PC &#xE8; acceso"/><Canvas x:Name="T_' + $r + '_tela" Height="24" Margin="0,7,0,0" ClipToBounds="True"><Polygon x:Name="T_' + $r + '_area" Fill="@ACCENTOT@" Opacity="0.13"/><Polyline x:Name="T_' + $r + '_linea" Stroke="@ACCENTOT@" StrokeThickness="2" StrokeLineJoin="Round"/></Canvas></StackPanel></Button></Border>'
        $i++
    }
    $x += '</UniformGrid></Border><DockPanel x:Name="C_testa" Margin="0,0,0,8">' + (Get-PulsanteXaml 'Apri Gestione attivita''' 'apriuri:taskmgr.exe' '' 'DockPanel.Dock="Right" Margin="16,0,0,0"') +
          '<Border x:Name="C_periodo" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="16,0,0,0" BorderBrush="@BORDO2@" BorderThickness="1" CornerRadius="4" Padding="2"><StackPanel Orientation="Horizontal">' +
          '<RadioButton x:Name="P_acceso" Tag="periodo:acceso" Style="{DynamicResource Scelta}" Content="Dall''accensione"/><RadioButton x:Name="P_adesso" Tag="periodo:adesso" Style="{DynamicResource Scelta}" Content="Adesso"/></StackPanel></Border>' +
          '<StackPanel><TextBlock x:Name="C_titolo" Style="{DynamicResource H3}"/><TextBlock x:Name="C_sotto" Style="{DynamicResource Sub}" Margin="0,2,0,0"/></StackPanel></DockPanel>'
    $x += '<StackPanel x:Name="Lista">'
    $colonne = '<Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition x:Name="{0}_col" Width="170"/><ColumnDefinition Width="112"/><ColumnDefinition Width="22"/></Grid.ColumnDefinitions>'
    for ($k = 0; $k -lt $script:RigheMonitor; $k++) {
        $n = "R$k"
        $x += '<Border x:Name="' + $n + '" BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Visibility="Collapsed"><StackPanel><Button x:Name="' + $n + '_btn" Tag="chi:' + $k + '" Style="{DynamicResource Riga}" Padding="4,6"><Grid>' + ($colonne -f $n) +
              '<StackPanel><TextBlock x:Name="' + $n + '_nome" TextTrimming="CharacterEllipsis"/><TextBlock x:Name="' + $n + '_breve" FontSize="12" Foreground="@TESTO2@" TextTrimming="CharacterEllipsis"/></StackPanel>' +
              '<Grid Grid.Column="1" Height="8" Margin="14,0,0,0"><Border Background="@TRACCIA@" CornerRadius="4"/><Border x:Name="' + $n + '_barra" Background="@ACCENTOT@" CornerRadius="4" HorizontalAlignment="Left"/></Grid>' +
              '<TextBlock x:Name="' + $n + '_val" Grid.Column="2" FontWeight="SemiBold" HorizontalAlignment="Right" VerticalAlignment="Center"/>' +
              '<TextBlock x:Name="' + $n + '_fr" Grid.Column="3" Style="{DynamicResource Ico}" Text="&#xE70D;" FontSize="11" Foreground="@TESTO3@" HorizontalAlignment="Right"/></Grid></Button>' +
              '<StackPanel x:Name="' + $n + '_det" Margin="4,0,4,12" Visibility="Collapsed"><TextBlock x:Name="' + $n + '_spiega" Style="{DynamicResource Sub}"/><TextBlock x:Name="' + $n + '_aiuto" Style="{DynamicResource Sub}" Margin="0,5,0,0"/><TextBlock x:Name="' + $n + '_tecnico" Style="{DynamicResource Min}" Margin="0,5,0,0"/></StackPanel></StackPanel></Border>'
    }
    $x += '<Border x:Name="Resto" BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Padding="4,8" Visibility="Collapsed"><DockPanel><TextBlock x:Name="Resto_val" DockPanel.Dock="Right" Margin="0,0,22,0"/><TextBlock x:Name="Resto_nome" Foreground="@TESTO2@" TextTrimming="CharacterEllipsis"/></DockPanel></Border>' +
          '<TextBlock x:Name="C_vuoto" Style="{DynamicResource Sub}" Margin="4,8" Visibility="Collapsed"/></StackPanel>' +
          '<TextBlock Style="{DynamicResource H3}" x:Name="G_titolo" Margin="0,20,0,2"/><TextBlock x:Name="G_frase" Style="{DynamicResource Sub}" Margin="0,0,0,12"/>' +
          '<Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition x:Name="G_due" Width="0"/></Grid.ColumnDefinitions>' +
          '<StackPanel><TextBlock x:Name="G1_nome" FontSize="12" Foreground="@TESTO2@" Margin="0,0,0,8" Visibility="Collapsed"/>' + (Get-GraficoXaml 'G1') + '</StackPanel>' +
          '<StackPanel Grid.Column="1" Margin="20,0,0,0"><TextBlock x:Name="G2_nome" FontSize="12" Foreground="@TESTO2@" Margin="0,0,0,8"/>' + (Get-GraficoXaml 'G2') + '</StackPanel></Grid>' +
          '<StackPanel Margin="0,18,0,0"><CheckBox x:Name="G_reg" Tag="registro" Style="{DynamicResource Interruttore}" HorizontalAlignment="Left" Content="Registra da quando entri in Windows"/>' +
          '<TextBlock x:Name="G_reg_testo" Style="{DynamicResource Sub}" Margin="47,3,0,0"/></StackPanel></StackPanel>'

    $s.MonPezzi = ConvertFrom-XamlGui $x
    $s.MonCentro.Content = $s.MonPezzi
    foreach ($g in @('G1','G2')) {
        $t = $s.MonPezzi.FindName($g + '_tela')
        $t.Tag = $g
        $t.Add_MouseMove({  param($m, $e) Show-LetturaGrafico -Grafico ([string]$m.Tag) -X $e.GetPosition($m).X })
        $t.Add_MouseLeave({ param($m, $e) Show-LetturaGrafico -Grafico ([string]$m.Tag) -X -1 })
        $t.Add_SizeChanged({ Update-GraficiMonitor })
    }
    Update-RegistratoreGui
}

function Update-RegistratoreGui {
    $s = $script:Sync
    if (-not $s.MonPezzi) { return }
    $r = $s.Registratore
    if (-not $r) { $r = @{ Acceso = $false; Spostato = $false; Admin = $false } }
    $chk = $s.MonPezzi.FindName('G_reg')
    $chk.IsChecked = [bool]$r.Acceso
    $chk.IsEnabled = [bool]$r.Admin
    $t = $(if (-not $r.Acceso) { 'Spento: il grafico parte da quando apri il programma. Acceso, annota processore, memoria, disco e rete ogni 30 secondi da quando entri in Windows, anche a programma chiuso. Pesa meno dello 0,1% del processore e circa 100 MB di memoria.' }
           elseif ($r.Spostato) { 'Non registra: il programma e'' stato spostato in un''altra cartella. Spegnilo e riaccendilo.' }
           else { 'Acceso: annota ogni 30 secondi da quando entri in Windows, anche a programma chiuso. Le letture restano su questo PC e si cancellano quando lo spegni.' })
    if (-not $r.Admin) { $t += ' Per {0} apri il programma come amministratore.' -f $(if ($r.Acceso) { 'spegnerlo' } else { 'accenderlo' }) }
    $s.MonPezzi.FindName('G_reg_testo').Text = ConvertTo-Accenti $t
}

# Accende o spegne il registratore (Utilita' di pianificazione).
function Switch-RegistratoreGui {
    $s = $script:Sync
    $era = [bool]($s.Registratore -and $s.Registratore.Acceso)
    try {
        if ($era) { Disable-Registratore -Radice $s.Radice } else { Enable-Registratore -Radice $s.Radice }
        Write-Log ('Registratore delle risorse ' + $(if ($era) { 'spento' } else { 'acceso' })) 'INFO'
    } catch {
        Write-Log ('Registratore: ' + $_.Exception.Message) 'WARN'
        $null = Show-MessaggioGui -Icona Warning -Testo (ConvertTo-Accenti ('Non sono riuscito a {0} il registratore: {1}' -f $(if ($era) { 'spegnere' } else { 'accendere' }), $_.Exception.Message))
    }
    $s.Registratore = Get-Registratore -Radice $s.Radice
    $s.RegPunti = $null; $s.RegLetto = [datetime]::MinValue
    Update-RegistratoreGui
    Update-CentroMonitor
}

# ------------------------------------------------------------
#   Valori
# ------------------------------------------------------------
function Format-ValoreMonitor {
    param([string]$Risorsa, $Valore, [switch]$Programma)
    if ($null -eq $Valore) { return '-' }
    $n = [string][char]0xA0
    if ($Programma) {
        switch ($Risorsa) {
            'CpuTot'   { return (Format-DurataVera $Valore) }
            'GpuTot'   { return (Format-DurataVera $Valore) }
            'DiscoTot' { return (Format-Dim $Valore) }
            'Ram'   { return (Format-Dim $Valore) }
            'Disco' { return ((Format-Dim $Valore) + '/s') }
            'Rete'  { return (Format-Conta ([int]$Valore) 'connessione' 'connessioni') }
        }
        if ($Valore -lt 10) { return ('{0:N1}%' -f $Valore) }
        return ('{0:N0}%' -f $Valore)
    }
    if ($Risorsa -in @('Rete','Su')) { return (Format-Rete $Valore).Replace(' ', $n) }
    return ('{0:N0}%' -f $Valore)
}

function Get-CampoMonitor { param([string]$Risorsa) if ($Risorsa -eq 'Rete') { return 'Giu' } return $Risorsa }

function Get-ParolaMonitor {
    param([string]$Risorsa, $C)
    switch ($Risorsa) {
        'Rete' {
            if (-not $C.Scheda) { return @('Scollegata', $false) }
            if ($null -eq $C.Ping) { return @('Nessuna risposta', $false) }
            if ($C.Ping -ge 150) { return @('Risposta lenta', $false) }
            return @('Risponde bene', $true)
        }
        'Ram' {
            if ($C.Ram -ge 90) { return @('Quasi piena', $false) }
            if ($C.Ram -ge 75) { return @('Si sta riempiendo', $true) }
            return @('Spazio sufficiente', $true)
        }
        default {
            $v = $C[$Risorsa]
            if ($null -eq $v) { return @('Non leggibile', $true) }
            if ($v -ge $(if ($Risorsa -eq 'Cpu') { 85 } else { 90 })) { return @('Al limite', $false) }
            if ($v -ge 40) { return @('Al lavoro', $true) }
            return @('Tranquillo', $true)
        }
    }
}

# Il massimo della scala: 100 per le percentuali, un numero tondo
# sopra il valore piu' alto per la rete.
function Get-TettoMonitor {
    param([string]$Campo)
    if ($Campo -notin @('Giu','Su')) { return 100.0 }
    $m = 0.0
    foreach ($c in $script:Sync.MonPunti) { if ($c[$Campo] -gt $m) { $m = $c[$Campo] } }
    foreach ($t in @(0.1, 0.2, 0.5, 1, 2, 4, 6, 10, 20, 40, 60, 100, 150, 200, 300, 500, 1000, 2500, 5000)) { if ($t * 1e6 -ge $m * 1.05) { return $t * 1e6 } }
    return $m
}

function Set-LineaMonitor {
    param($Linea, $Area, [string]$Campo, [double]$L, [double]$A, [double]$Tetto)
    if ($L -lt 10) { return }
    $st = $script:Sync.MonPunti
    $ora = $st[$st.Count - 1].Ora
    $finestra = 60.0 * (Get-MinutiMonitor)
    # Con ore di storia le letture sono migliaia: un punto per pixel,
    # il piu' alto, cosi' i picchi restano. L'ultima lettura sempre.
    # Un buco di letture e' il PC in sospensione: la linea scende a zero.
    $p = New-Object System.Windows.Media.PointCollection
    $colonna = -1; $prima = $null
    for ($i = 0; $i -lt $st.Count; $i++) {
        $c = $st[$i]
        if ($null -eq $c[$Campo]) { continue }
        $x = $L * (1 - ($ora - $c.Ora).TotalSeconds / $finestra)
        $y = $A - 1 - [math]::Min(1.0, [double]$c[$Campo] / $Tetto) * ($A - 2)
        if ($prima -and ($c.Ora - $prima).TotalSeconds -gt 120 -and $p.Count -gt 0) {
            $p.Add((New-Object System.Windows.Point($p[$p.Count - 1].X, ($A - 1))))
            $p.Add((New-Object System.Windows.Point($x, ($A - 1))))
            $colonna = -1
        }
        $prima = $c.Ora
        if ([math]::Floor($x) -eq $colonna -and $i -lt $st.Count - 1) {
            $u = $p[$p.Count - 1]
            if ($y -lt $u.Y) { $p[$p.Count - 1] = New-Object System.Windows.Point($u.X, $y) }
            continue
        }
        $colonna = [math]::Floor($x)
        $p.Add((New-Object System.Windows.Point($x, $y)))
    }
    $Linea.Points = $p
    $q = New-Object System.Windows.Media.PointCollection
    if ($p.Count -gt 0) {
        $q.Add((New-Object System.Windows.Point($p[0].X, $A)))
        foreach ($k in $p) { $q.Add($k) }
        $q.Add((New-Object System.Windows.Point($p[$p.Count - 1].X, $A)))
    }
    $Area.Points = $q
}

function Update-GraficiMonitor {
    $s = $script:Sync
    if (-not $s.MonPezzi -or $s.MonStoria.Count -eq 0) { return }
    if (-not $s.MonPunti) { Update-PuntiMonitor }
    $f = { param($N) $s.MonPezzi.FindName($N) }
    $campi = @(Get-CampoMonitor $s.MonRisorsa)
    if ($s.MonRisorsa -eq 'Rete') { $campi += 'Su' }
    for ($i = 0; $i -lt $campi.Count; $i++) {
        $g = 'G{0}' -f ($i + 1); $campo = $campi[$i]
        $tela = & $f "${g}_tela"
        $tetto = Get-TettoMonitor $campo
        $ris = $(if ($campo -in @('Giu','Su')) { 'Rete' } else { $campo })
        $linea = & $f "${g}_linea"
        Set-LineaMonitor -Linea $linea -Area (& $f "${g}_area") -Campo $campo -L $tela.ActualWidth -A 112 -Tetto $tetto
        (& $f "${g}_max").Text  = Format-ValoreMonitor $ris $tetto
        (& $f "${g}_meta").Text = Format-ValoreMonitor $ris ($tetto / 2)
        $min = Get-MinutiMonitor
        $ora = $s.MonPunti[$s.MonPunti.Count - 1].Ora
        (& $f "${g}_da").Text    = Format-AsseMonitor $min $min $ora
        (& $f "${g}_mezzo").Text = Format-AsseMonitor ($min / 2) $min $ora
        $punto = & $f "${g}_punto"
        if ($linea.Points.Count -gt 0) {
            $u = $linea.Points[$linea.Points.Count - 1]
            [System.Windows.Controls.Canvas]::SetLeft($punto, $u.X - 5); [System.Windows.Controls.Canvas]::SetTop($punto, $u.Y - 5)
            $punto.Visibility = 'Visible'
        }
    }
}

# Il valore nel punto indicato dal mouse.
function Show-LetturaGrafico {
    param([string]$Grafico, [double]$X)
    $s = $script:Sync
    if (-not $s.MonPezzi -or $s.MonStoria.Count -eq 0) { return }
    if (-not $s.MonPunti) { Update-PuntiMonitor }
    $filo = $s.MonPezzi.FindName($Grafico + '_filo'); $lett = $s.MonPezzi.FindName($Grafico + '_lett')
    $l = $s.MonPezzi.FindName($Grafico + '_tela').ActualWidth
    if ($X -lt 0 -or $l -lt 10) { $filo.Visibility = 'Hidden'; $lett.Visibility = 'Hidden'; return }
    $campo = $(if ($Grafico -eq 'G2') { 'Su' } else { Get-CampoMonitor $s.MonRisorsa })
    $ora = $s.MonPunti[$s.MonPunti.Count - 1].Ora
    $finestra = 60.0 * (Get-MinutiMonitor)
    $cerca = (1 - $X / $l) * $finestra
    $vicino = $null; $dist = 1e9
    foreach ($c in $s.MonPunti) { $d = [math]::Abs(($ora - $c.Ora).TotalSeconds - $cerca); if ($d -lt $dist) { $dist = $d; $vicino = $c } }
    if ($dist -gt [math]::Max(20, 3 * $finestra / $l)) { $filo.Visibility = 'Hidden'; $lett.Visibility = 'Hidden'; return }
    $fa = [int]($ora - $vicino.Ora).TotalSeconds
    $px = $l * (1 - $fa / $finestra)
    $ris = $(if ($campo -in @('Giu','Su')) { 'Rete' } else { $campo })
    $s.MonPezzi.FindName($Grafico + '_testo').Text = '{0}: {1}' -f $(if ($fa -le 0) { 'adesso' } elseif ($fa -lt 120) { "$fa secondi fa" } elseif ($fa -lt 3600) { '{0} minuti fa' -f [int][math]::Round($fa / 60) } else { 'alle {0:HH:mm}' -f $vicino.Ora }), (Format-ValoreMonitor $ris $vicino[$campo])
    $lett.Measure((New-Object System.Windows.Size([double]::PositiveInfinity, [double]::PositiveInfinity)))
    [System.Windows.Controls.Canvas]::SetLeft($filo, $px)
    [System.Windows.Controls.Canvas]::SetTop($lett, 4)
    [System.Windows.Controls.Canvas]::SetLeft($lett, $(if ($px -gt $l / 2) { $px - $lett.DesiredSize.Width - 8 } else { $px + 8 }))
    $filo.Visibility = 'Visible'; $lett.Visibility = 'Visible'
}

function Update-CentroMonitor {
    $s = $script:Sync
    if (-not $s.MonPezzi) { New-CentroMonitor }
    if ($s.MonStoria.Count -eq 0) { return }
    Update-PuntiMonitor
    $f = { param($N) $s.MonPezzi.FindName($N) }
    $c = $s.MonStoria[$s.MonStoria.Count - 1]
    $desc = $(if ($c.Descrizioni) { $c.Descrizioni } else { @{} })

    # --- giudizio ---
    $g = Get-GiudizioMonitor -Storia $s.MonStoria -Descrizioni $desc
    $v = & $f 'V'
    $v.Background  = New-PennelloGui $(if ($g.Bene) { 'FONDO' } else { 'AVVISOV' })
    $v.BorderBrush = New-PennelloGui $(if ($g.Bene) { 'BORDO' } else { 'AVVISOB' })
    (& $f 'V_ico').Text = [string][char]$(if ($g.Bene) { 0xE73E } else { 0xE7BA })
    (& $f 'V_ico').Foreground = New-PennelloGui $(if ($g.Bene) { 'OK' } else { 'AVVISO' })
    (& $f 'V_titolo').Text = ConvertTo-Accenti $g.Titolo
    (& $f 'V_testo').Text  = ConvertTo-Accenti $g.Testo
    $aiuto = & $f 'V_aiuto'
    $aiuto.Visibility = $(if ($g.Aiuto) { 'Visible' } else { 'Collapsed' })
    $aiuto.Text = ConvertTo-Accenti ('Cosa puoi fare: ' + $g.Aiuto)
    # All'apertura si mostra subito la risorsa che ha un problema.
    if (-not $s.MonScelta -and $g.Risorsa -and $g.Risorsa -ne $s.MonRisorsa) { $s.MonRisorsa = $g.Risorsa; $s.MonAperti.Clear() }

    # --- le cinque risorse ---
    foreach ($r in $script:Risorse.Keys) {
        $campo = Get-CampoMonitor $r
        (& $f "T_${r}_val").Text = Format-ValoreMonitor $r $c[$campo]
        $p = Get-ParolaMonitor $r $c
        (& $f "T_${r}_stato").Text = $p[0]
        (& $f "T_${r}_avv").Visibility = $(if ($p[1]) { 'Collapsed' } else { 'Visible' })
        $tot = & $f "T_${r}_tot"
        $tot.Text = ''
        if ($c.Totali) {
            $tot.Text = switch ($r) {
                'Cpu'   { if ($null -ne $c.Totali.CpuMedia) { 'in media {0:N0}%' -f $c.Totali.CpuMedia } }
                'Ram'   { if ($c.Totali.PiccoMemoria -gt 0) { 'picco ' + (Format-Dim $c.Totali.PiccoMemoria) } }
                'Disco' { 'in tutto ' + (Format-Dim $c.Totali.DiscoByte) }
                'Rete'  { 'in tutto ' + (Format-Dim ($c.Totali.Giu + $c.Totali.Su)) }
                default { '' }
            }
        }
        (& $f "T_$r").Background = $(if ($r -eq $s.MonRisorsa) { New-PennelloGui 'ACCENTOV' } else { [System.Windows.Media.Brushes]::Transparent })
        Set-LineaMonitor -Linea (& $f "T_${r}_linea") -Area (& $f "T_${r}_area") -Campo $campo -L (& $f "T_${r}_tela").ActualWidth -A 24 -Tetto (Get-TettoMonitor $campo)
    }

    # --- chi la usa ---
    $r = $s.MonRisorsa; $info = $script:Risorse[$r]
    # Il conto dall'accensione, se la risorsa lo ha. Con un problema in
    # corso serve vedere chi lo causa adesso, a meno di scelta diversa.
    $periodo = $s.MonPeriodo
    if (-not $periodo) { $periodo = $(if (-not $g.Bene -and $g.Risorsa -eq $r) { 'adesso' } else { 'acceso' }) }
    $haTot = ($script:TotaliMonitor.ContainsKey($r) -and $c.Totali)
    $totale = ($haTot -and $periodo -eq 'acceso')
    (& $f 'C_periodo').Visibility = $(if ($haTot) { 'Visible' } else { 'Collapsed' })
    (& $f 'P_acceso').IsChecked = ($periodo -eq 'acceso')
    (& $f 'P_adesso').IsChecked = ($periodo -ne 'acceso')
    $voce = $(if ($totale) { $script:TotaliMonitor[$r] } else { $r })
    (& $f 'C_titolo').Text = ConvertTo-Accenti $(if ($totale) { switch ($r) { 'Cpu' { 'Chi ha usato il processore' } 'Disco' { 'Chi ha letto e scritto di piu'' sul disco' } default { 'Chi ha usato la scheda grafica' } } } else { $info.Chi })
    $sotto = switch ($r) {
        'Ram'   { '{0} usati su {1}. ' -f (Format-Dim $c.RamUsata), (Format-Dim $c.RamTotale) + $(if ($c.Swap -gt 500MB) { 'Altri {0} sono finiti sul disco.' -f (Format-Dim $c.Swap) } else { 'Ne restano {0} liberi.' -f (Format-Dim ($c.RamTotale - $c.RamUsata)) }) }
        'Disco' { 'Adesso passano {0} al secondo.' -f (Format-Dim $c.DiscoByte) }
        default { $info.Frase }
    }
    if ($totale) {
        $sotto = Format-Acceso $c.Totali
        if ($r -eq 'Cpu' -and $null -ne $c.Totali.CpuMedia) { $sotto += ' In media il processore e'' stato usato al {0:N0}%. I tempi sono sommati su tutti i processori.' -f $c.Totali.CpuMedia }
        if ($r -eq 'Disco') { $sotto += ' Il disco ha letto e scritto {0}. Ogni programma conta anche i dati di rete.' -f (Format-Dim $c.Totali.DiscoByte) }
        if ($r -eq 'Gpu') { $sotto += ' Contano solo i programmi ancora aperti.' }
    } elseif ($c.Totali) {
        if ($r -eq 'Ram' -and $c.Totali.PiccoMemoria -gt 0) { $sotto += ' Dall''accensione i programmi ne hanno chiesti fino a {0}.' -f (Format-Dim $c.Totali.PiccoMemoria) }
        if ($r -eq 'Rete') { $sotto = 'Da quando la rete e'' attiva: {0} ricevuti e {1} inviati. Windows non dice quanti ne usa ogni programma: si contano le connessioni aperte adesso.' -f (Format-Dim $c.Totali.Giu), (Format-Dim $c.Totali.Su) }
    }
    (& $f 'C_sotto').Text = ConvertTo-Accenti $sotto
    $classifica = @()
    if ($c.Programmi) { $classifica = @(Get-ClassificaMonitor -Campione $c -Risorsa $voce -Primi $script:RigheMonitor -Descrizioni $desc) }
    $s.MonClassifica = $classifica
    # La barra: parte del totale, o del primo quando un totale non c'e'.
    $base = switch ($voce) { 'CpuTot' { [math]::Max(1.0, $c.Totali.CpuUsato) } 'Ram' { [double]$c.RamTotale } 'Cpu' { 100.0 } 'Gpu' { 100.0 } default { if ($classifica.Count) { $classifica[0].Valore } else { 1.0 } } }
    $somma = [double]0
    for ($k = 0; $k -lt $script:RigheMonitor; $k++) {
        $n = "R$k"
        $riga = & $f $n
        if ($k -ge $classifica.Count) { $riga.Visibility = 'Collapsed'; continue }
        $p = $classifica[$k]; $somma += $p.Valore
        $riga.Visibility = 'Visible'
        (& $f "${n}_nome").Text  = ConvertTo-Accenti $p.Nome
        (& $f "${n}_breve").Text = ConvertTo-Accenti $p.Breve
        (& $f "${n}_val").Text   = Format-ValoreMonitor $voce $p.Valore -Programma
        (& $f "${n}_barra").Width = [math]::Max(4.0, [math]::Min(1.0, $p.Valore / $base) * 156)
        $ap = $s.MonAperti.ContainsKey($p.Processo)
        (& $f "${n}_fr").Text = [string][char]$(if ($ap) { 0xE70E } else { 0xE70D })
        (& $f "${n}_det").Visibility = $(if ($ap) { 'Visible' } else { 'Collapsed' })
        if ($ap) {
            (& $f "${n}_spiega").Text = ConvertTo-Accenti $p.Spiega
            (& $f "${n}_spiega").Visibility = $(if ($p.Spiega) { 'Visible' } else { 'Collapsed' })
            (& $f "${n}_aiuto").Text  = ConvertTo-Accenti ('Cosa puoi fare: ' + $p.Aiuto)
            (& $f "${n}_tecnico").Text = 'Nome del processo: ' + $p.Processo + $(if ($p.Istanze -gt 1) { ', {0} attivi insieme' -f $p.Istanze } else { '' })
        }
    }
    $vuoto = & $f 'C_vuoto'
    $vuoto.Visibility = $(if ($classifica.Count) { 'Collapsed' } else { 'Visible' })
    $vuoto.Text = ConvertTo-Accenti $(if ($r -eq 'Rete' -and -not $c.ConConnessioni) { 'Conteggio delle connessioni in corso...' } elseif ($r -eq 'Gpu' -and $null -eq $c.Gpu) { 'Questo PC non dice quanto lavora la scheda grafica.' } else { 'In questo momento nessun programma la usa.' })
    $tot = switch ($voce) { 'CpuTot' { [double]$c.Totali.CpuUsato } 'Cpu' { [double]$c.Cpu } 'Ram' { [double]$c.RamUsata } default { 0.0 } }
    $resto = & $f 'Resto'
    $resto.Visibility = $(if ($classifica.Count -and $tot -gt $somma) { 'Visible' } else { 'Collapsed' })
    (& $f 'Resto_nome').Text = ConvertTo-Accenti $(if ($totale) { 'Tutti gli altri, compresi quelli gia'' chiusi' } else { 'Tutti gli altri, compresa una parte di Windows' })
    (& $f 'Resto_val').Text = Format-ValoreMonitor $voce ([math]::Max(0.0, $tot - $somma)) -Programma

    # --- grafici ---
    $primo = $s.MonPunti[0]
    (& $f 'G_titolo').Text = $(if (-not $primo.Registrato) { 'Ultimi {0} minuti' -f (Get-MinutiMonitor) }
                               elseif ($primo.Ora.Date -eq (Get-Date).Date) { 'Dalle {0:HH:mm}' -f $primo.Ora }
                               else { 'Dal {0:dd/MM} alle {0:HH:mm}' -f $primo.Ora })
    (& $f 'G_frase').Text = ConvertTo-Accenti $(if ($r -in @('Ram','Disco')) { $info.Frase } else { '' })
    (& $f 'G_frase').Visibility = $(if ($r -in @('Ram','Disco')) { 'Visible' } else { 'Collapsed' })
    $rete = ($r -eq 'Rete')
    (& $f 'G_due').Width = $(if ($rete) { New-Object System.Windows.GridLength(1, 'Star') } else { New-Object System.Windows.GridLength(0) })
    (& $f 'G1_nome').Visibility = $(if ($rete) { 'Visible' } else { 'Collapsed' })
    (& $f 'G1_nome').Text = 'Ricevuti: ' + (Format-ValoreMonitor 'Rete' $c.Giu)
    (& $f 'G2_nome').Text = 'Inviati: ' + (Format-ValoreMonitor 'Rete' $c.Su)
    Update-GraficiMonitor
    $vista = '{0}|{1}|{2}|{3:N0}' -f $s.MonRisorsa, $periodo, (@($s.MonAperti.Keys) -join ','), $s.MonPezzi.ActualWidth
    $parti = @{}; foreach ($n in @('V','C_testa','Lista')) { $parti[$n] = & $f $n }
    Lock-AltezzeMonitor -Elementi $parti -Vista $vista -Chiave 'Centro' -Radice $s.MonPezzi
}

# ------------------------------------------------------------
#   Pagina ferma
#   Un testo che passa da tre righe a due, o una riga dell'elenco
#   che sparisce, farebbe saltare su e giu' tutto cio' che sta
#   sotto. Le parti quindi non si accorciano piu' finche' non
#   cambia cio' che si guarda (risorsa, periodo, righe aperte,
#   larghezza): crescono solo quando il contenuto non ci sta.
# ------------------------------------------------------------
function Lock-AltezzeMonitor {
    param([hashtable]$Elementi, [string]$Vista, [string]$Chiave, $Radice)
    $s = $script:Sync
    $m = $s.MonAltezze[$Chiave]
    if (-not $m -or $m.Vista -ne $Vista) { $m = @{ Vista = $Vista; Alte = @{} }; $s.MonAltezze[$Chiave] = $m }
    foreach ($k in $Elementi.Keys) { $Elementi[$k].MinHeight = $(if ($m.Alte.ContainsKey($k)) { $m.Alte[$k] } else { 0 }) }
    $Radice.UpdateLayout()
    foreach ($k in $Elementi.Keys) { $m.Alte[$k] = $Elementi[$k].ActualHeight }
}

# ------------------------------------------------------------
#   Colonna destra: batteria, spazio, connessione, sistema
#   Non contiene comandi da tenere sotto mano: si riscrive intera,
#   e solo se qualcosa e' cambiato.
# ------------------------------------------------------------
function Get-FattoXaml {
    param([string]$Nome, [string]$Valore, [string]$Frase = '', $Bene = $null, [string]$Quadretto = '')
    $i = ''
    if ($null -ne $Bene) { $i = Get-IconaXaml $(if ($Bene) { 'E73E' } else { 'E7BA' }) $(if ($Bene) { '@OK@' } else { '@AVVISO@' }) 12 'DockPanel.Dock="Left" Margin="0,0,8,0"' }
    elseif ($Quadretto)  { $i = '<Border DockPanel.Dock="Left" Width="10" Height="10" CornerRadius="2" Margin="0,0,8,0" Background="' + $Quadretto + '"/>' }
    $x = '<Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Padding="0,6"><StackPanel><DockPanel>' + $i + '<TextBlock DockPanel.Dock="Right" Margin="12,0,0,0" Text="' + (Get-TestoXaml $Valore) + '"/><TextBlock Foreground="@TESTO2@" TextTrimming="CharacterEllipsis" Text="' + (Get-TestoXaml $Nome) + '" ToolTip="' + (Get-TestoXaml $Nome) + '"/></DockPanel>'
    if ($Frase) { $x += '<TextBlock FontSize="12" Foreground="@TESTO3@" TextWrapping="Wrap" Text="' + (Get-TestoXaml $Frase) + '"/>' }
    return $x + '</StackPanel></Border>'
}

function Get-LatoMonitorXaml {
    param($C, $StatoSistema)
    $s = $script:Sync
    $tit = { param($T, $G) '<TextBlock Style="{DynamicResource H3}" Margin="0,0,0,6" Text="' + (Get-TestoXaml $T) + '"/>' + $(if ($G) { '<TextBlock FontSize="19" FontWeight="SemiBold" Margin="0,0,0,8" TextWrapping="Wrap" Text="' + (Get-TestoXaml $G) + '"/>' }) }
    $x = '<StackPanel>'

    $b = $C.Batteria
    if ($b) {
        $x += '<StackPanel Margin="0,0,0,24">' + (& $tit 'Batteria' ('{0}%, {1}' -f $b.Carica, $(if ($b.Alimentatore) { $(if ($b.Carica -ge 99) { 'carica' } else { 'con l''alimentatore' }) } else { 'in uso' }))) +
              '<Grid Height="10"><Border Background="@TRACCIA@" CornerRadius="4"/><Grid><Grid.ColumnDefinitions><ColumnDefinition MinWidth="4" Width="' + [math]::Max(1, $b.Carica) + '*"/><ColumnDefinition Width="' + [math]::Max(0, 100 - $b.Carica) + '*"/></Grid.ColumnDefinitions><Border CornerRadius="4" Background="' + $(if ($b.Carica -lt 20 -and -not $b.Alimentatore) { '@AVVISO@' } else { '@ACCENTOT@' }) + '"/></Grid></Grid>'
        $t = ''
        if ($b.Alimentatore) {
            if ($b.Minuti) { $t = 'Sara'' piena fra circa {0}.' -f (Format-Tempo $b.Minuti) }
            elseif ($b.Carica -lt 99) { $t = 'Adesso non si sta ricaricando: molti portatili si fermano prima del 100% per far durare di piu'' la batteria.' }
        }
        elseif ($b.Minuti) { $t = 'Dura ancora circa {0} se continui cosi''.' -f (Format-Tempo $b.Minuti) }
        else { $t = 'Windows sta ancora calcolando quanto dura.' }
        if (-not $b.Alimentatore -and $s.MonStoria.Count -gt 0 -and $C.Programmi) {
            $p = @(Get-ClassificaMonitor -Campione $C -Risorsa 'Cpu' -Primi 1 -Descrizioni $(if ($C.Descrizioni) { $C.Descrizioni } else { @{} }))[0]
            if ($p) { $t += ' A far lavorare di piu'' il PC e'' {0}.' -f $p.Nome }
        }
        $x += '<TextBlock Style="{DynamicResource Sub}" Margin="0,8,0,10" Text="' + (Get-TestoXaml $t) + '"/>'
        if ($null -ne $b.Watt -and $b.Watt -gt 0.3) {
            $x += Get-FattoXaml $(if ($b.Alimentatore) { 'Ricarica' } else { 'Consumo' }) ('{0:N1}{1}W' -f $b.Watt, [char]0xA0) $(if (-not $b.Alimentatore -and $b.Watt -gt 20) { 'Alto: con il PC tranquillo la carica dura molto di piu''.' } else { '' })
        }
        if ($StatoSistema -and $StatoSistema.SaluteBatteria) {
            $sb = $StatoSistema.SaluteBatteria
            $x += Get-FattoXaml 'Salute' "$sb%" ('Da carica tiene il {0}% di quando era nuova. Sotto il 60% conviene cambiarla.' -f $sb) ($sb -ge 60)
        }
        $x += '</StackPanel>'
    }

    $d = Get-DiscoOra
    $x += '<StackPanel Margin="0,0,0,24">' + (& $tit ('Spazio su ' + $env:SystemDrive) ('{0} liberi' -f (Format-Dim $d.Liberi)))
    if ($s.Occupazione) {
        $parti = Get-PartiSpazio $s.Occupazione $d
        $x += '<Border Margin="0,0,0,10">' + (Get-BarraXaml $parti 10) + '</Border>'
        foreach ($p in $parti) { if ($p.Colore -ne 'libero' -and $p.Byte -gt 0) { $x += Get-FattoXaml $p.Testo (Format-Dim $p.Byte) '' $null $script:ColoriSpazio[$p.Colore] } }
    } else {
        $x += Get-BarraXaml @(@{ Colore = 'usato'; Byte = [double]$d.Usati; Testo = 'Occupato' }, @{ Colore = 'libero'; Byte = [double]$d.Liberi; Testo = 'Libero' }) 10
    }
    $x += (Get-PulsanteXaml $(if ($s.Occupazione) { 'Vedi nel dettaglio' } else { 'Scopri cosa lo occupa' }) 'spazio' '' 'HorizontalAlignment="Left" Margin="0,10,0,0"') + '</StackPanel>'

    $x += '<StackPanel Margin="0,0,0,24">' + (& $tit 'Connessione' $(if ($C.Scheda) { $C.Scheda.Tipo } else { 'Nessuna rete' }))
    if ($C.Scheda) {
        if ($null -ne $C.Ping) {
            $x += Get-FattoXaml 'Risposta' ('{0}{1}ms' -f $C.Ping, [char]0xA0) $(if ($C.Ping -lt 50) { 'Veloce: sotto i 50 ms non si nota.' } elseif ($C.Ping -lt 150) { 'Normale per navigare e guardare video.' } else { 'Lenta: video e chiamate possono scattare.' }) ($C.Ping -lt 150)
        } else { $x += Get-FattoXaml 'Risposta' 'assente' 'Internet non risponde, oppure la rete blocca questo controllo.' $false }
        if ($C.Scheda.Velocita -gt 0) { $x += Get-FattoXaml 'Collegamento' (Format-Rete $C.Scheda.Velocita) 'Il massimo fra PC e router, non della linea Internet.' }
    }
    $x += '</StackPanel>'

    $x += '<StackPanel>' + (& $tit 'Sistema' '')
    if ($StatoSistema) { foreach ($v in $StatoSistema.Voci) { $x += Get-FattoXaml $v.Nome $v.Valore $v.Frase $v.Bene } }
    else { $x += '<TextBlock Style="{DynamicResource Sub}" Text="Lettura in corso..."/>' }
    return $x + '</StackPanel></StackPanel>'
}

function Update-LatoMonitor {
    $s = $script:Sync
    if ($s.MonStoria.Count -eq 0) { return }
    $x = Get-LatoMonitorXaml -C $s.MonStoria[$s.MonStoria.Count - 1] -StatoSistema $s.StatoSistema
    if ($x -eq $s.MonLatoXaml) { return }
    $s.MonLatoXaml = $x
    $radice = ConvertFrom-XamlGui $x
    $s.MonLato.Content = $radice
    # Ogni sezione si riconosce dal titolo (la batteria puo' mancare).
    $parti = @{}
    foreach ($sez in $radice.Children) { if ($sez -is [System.Windows.Controls.Panel] -and $sez.Children.Count -and $sez.Children[0] -is [System.Windows.Controls.TextBlock]) { $parti[$sez.Children[0].Text] = $sez } }
    Lock-AltezzeMonitor -Elementi $parti -Vista ('{0:N0}' -f $s.MonLato.ActualWidth) -Chiave 'Lato' -Radice $radice
}
