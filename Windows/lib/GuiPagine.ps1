# ============================================================
#   GuiPagine.ps1 - il contenuto delle schede
#
#   Ogni pagina e' una funzione che, dallo stato della finestra,
#   scrive il suo XAML. Quando lo stato cambia la si riscrive per
#   intero: non resta mai un pezzo non aggiornato.
#
#   I pulsanti non hanno un gestore ciascuno: portano nel Tag il
#   nome dell'azione, e Invoke-AzioneGui (GuiUI.ps1) la esegue.
#
#   Ogni testo passa da Get-TestoXaml, che lo rende innocuo: nomi
#   di file e messaggi di Windows non devono poter diventare XAML.
# ============================================================

Set-StrictMode -Version 1.0

# ------------------------------------------------------------
#   Mattoni
# ------------------------------------------------------------
function Get-TestoXaml {
    param([string]$Testo, [switch]$Grezzo)
    if (-not $Grezzo) { $Testo = ConvertTo-Accenti $Testo }
    # Caratteri di controllo: non ammessi in XML.
    $t = [System.Security.SecurityElement]::Escape(($Testo -replace '[\x00-\x08\x0B\x0C\x0E-\x1F]', ''))
    # Una graffa all'inizio di un attributo aprirebbe un'espressione.
    if ($t.StartsWith('{')) { $t = '{}' + $t }
    return $t
}

# Numeri nello XAML: sempre con il punto, qualunque sia la lingua.
function Get-NumeroXaml { param([double]$Numero) return $Numero.ToString('0.###', [System.Globalization.CultureInfo]::InvariantCulture) }

function ConvertFrom-XamlGui {
    param([Parameter(Mandatory=$true)][string]$Xaml)
    $x = (Expand-Palette $Xaml $script:Colori).Trim()
    $x = ([regex]'^<([A-Za-z]+)').Replace($x, '<$1 xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"', 1)
    return [System.Windows.Markup.XamlReader]::Parse($x)
}

# Dimensione da leggere a colpo d'occhio. Lo spazio fra numero e
# unita' non va mai a capo.
function Format-Dim {
    param([double]$Byte)
    $n = [string][char]0xA0
    if ($Byte -ge 100GB)  { return ('{0:N0}{1}GB' -f ($Byte / 1GB), $n) }
    if ($Byte -ge 1GB)    { return ('{0:0.#}{1}GB' -f ($Byte / 1GB), $n) }
    if ($Byte -ge 10MB)   { return ('{0:N0}{1}MB' -f ($Byte / 1MB), $n) }
    if ($Byte -ge 1MB)    { return ('{0:0.#}{1}MB' -f ($Byte / 1MB), $n) }
    return ('{0:N0}{1}KB' -f [math]::Ceiling($Byte / 1KB), $n)
}

# Un percorso lungo si accorcia in mezzo: il nome del file, che e' cio'
# che interessa, resta sempre intero.
function Format-Percorso {
    param([string]$Percorso, [int]$Massimo = 58)
    if ($Percorso.Length -le $Massimo -or $Percorso.IndexOf('\') -lt 0) { return $Percorso }
    $p = $Percorso.Split('\')
    $coda = $p[$p.Count - 1]
    for ($i = $p.Count - 2; $i -gt 0; $i--) {
        if (($p[0].Length + 5 + $p[$i].Length + 1 + $coda.Length) -gt $Massimo) { break }
        $coda = $p[$i] + '\' + $coda
    }
    return $p[0] + '\...\' + $coda
}

function Format-TempoBreve {
    param([int]$Secondi)
    $n = [string][char]0xA0
    if ($Secondi -lt 60)  { return ('{0}{1}s' -f $Secondi, $n) }
    if ($Secondi -ge 600) { return ('{0}-{1}{2}min' -f [math]::Round($Secondi / 60 * 0.6), [math]::Round($Secondi / 60 * 1.4), $n) }
    return ('{0}{1}min' -f [math]::Round($Secondi / 60), $n)
}

# Quanto e' durata davvero: un numero solo, non la forchetta delle stime.
function Format-DurataVera {
    param([double]$Secondi)
    $n = [string][char]0xA0
    if ($Secondi -lt 59.95) { return ('{0:N1}{1}s' -f $Secondi, $n) }
    $min = [int][math]::Round($Secondi / 60)
    if ($min -lt 60) { return "$min${n}min" }
    return ('{0}{2}h {1}{2}min' -f [math]::Floor($min / 60), ($min % 60), $n)
}

function Format-Conta { param([int]$N, [string]$Uno, [string]$Tanti) if ($N -eq 1) { return "1 $Uno" } return ('{0:N0} {1}' -f $N, $Tanti) }

function Get-IconaXaml {
    param([string]$Codice, [string]$Colore = '@TESTO2@', [double]$Corpo = 15, [string]$Altro = '')
    return ('<TextBlock Text="&#x{0};" Style="{{DynamicResource Ico}}" Foreground="{1}" FontSize="{2}" {3}/>' -f $Codice, $Colore, (Get-NumeroXaml $Corpo), $Altro)
}

function Get-TestataXaml {
    param([string]$Titolo, [string]$Sotto = '', [string]$Destra = '')
    $d = ''
    if ($Destra) { $d = '<StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Top" Margin="16,0,0,0">' + $Destra + '</StackPanel>' }
    $s = ''
    if ($Sotto) { $s = '<TextBlock Style="{DynamicResource Sub}" Margin="0,4,0,0" Text="' + (Get-TestoXaml $Sotto) + '"/>' }
    return '<DockPanel>' + $d + '<StackPanel><TextBlock Style="{DynamicResource H2}" Text="' + (Get-TestoXaml $Titolo) + '"/>' + $s + '</StackPanel></DockPanel>'
}

function Get-PulsanteXaml {
    param([string]$Testo, [string]$Azione, [string]$Icona = '', [string]$Altro = '')
    $i = ''
    if ($Icona) { $i = (Get-IconaXaml $Icona '@TESTO@' 14 'Margin="0,0,8,0"') }
    return '<Button Tag="' + (Get-TestoXaml $Azione -Grezzo) + '" ' + $Altro + '><StackPanel Orientation="Horizontal">' + $i + '<TextBlock Text="' + (Get-TestoXaml $Testo) + '"/></StackPanel></Button>'
}

function Get-LinkXaml {
    param([string]$Testo, [string]$Azione)
    return '<Button Style="{DynamicResource Link}" FontSize="12" Margin="8,0,0,0" Tag="' + (Get-TestoXaml $Azione -Grezzo) + '" Content="' + (Get-TestoXaml $Testo) + '"/>'
}

# ------------------------------------------------------------
#   Disco: la barra e la legenda
# ------------------------------------------------------------
$script:ColoriSpazio = @{ file = '@SFILE@'; prog = '@SPROG@'; win = '@SWIN@'; pul = '{DynamicResource Tratteggio}'; altro = '@USATO@'; usato = '@USATO@'; libero = '@TRACCIA@' }

# Parti: elenco di @{ Colore; Byte; Testo }. La larghezza segue i byte.
function Get-BarraXaml {
    param($Parti, [double]$Altezza = 14)
    $parti = @($Parti | Where-Object { $_.Byte -gt 0 })
    $col = ''; $pez = ''
    for ($i = 0; $i -lt $parti.Count; $i++) {
        $p = $parti[$i]
        $col += '<ColumnDefinition MinWidth="7" Width="' + (Get-NumeroXaml ([math]::Max(0.001, $p.Byte / 1GB))) + '*"/>'
        $r = '0'
        if ($parti.Count -eq 1) { $r = '4' } elseif ($i -eq 0) { $r = '4,0,0,4' } elseif ($i -eq $parti.Count - 1) { $r = '0,4,4,0' }
        $m = $(if ($i -lt $parti.Count - 1) { '0,0,2,0' } else { '0' })
        $pez += '<Border Grid.Column="' + $i + '" CornerRadius="' + $r + '" Margin="' + $m + '" Background="' + $script:ColoriSpazio[$p.Colore] + '" ToolTip="' + (Get-TestoXaml ($p.Testo + ': ' + (Format-Dim $p.Byte))) + '"/>'
    }
    return '<Grid Height="' + (Get-NumeroXaml $Altezza) + '"><Grid.ColumnDefinitions>' + $col + '</Grid.ColumnDefinitions>' + $pez + '</Grid>'
}

function Get-LegendaXaml {
    param($Parti)
    $x = '<WrapPanel Margin="0,8,0,0">'
    foreach ($p in $Parti) {
        if ($p.Byte -le 0) { continue }
        $x += '<StackPanel Orientation="Horizontal" Margin="0,0,18,4"><Border Width="10" Height="10" CornerRadius="2" VerticalAlignment="Center" Background="' + $script:ColoriSpazio[$p.Colore] + '"/>' +
              '<TextBlock FontSize="12" Margin="6,0,0,0" Foreground="@TESTO2@" Text="' + (Get-TestoXaml $p.Testo) + '"/>' +
              '<TextBlock FontSize="12" Margin="5,0,0,0" FontWeight="SemiBold" Text="' + (Format-Dim $p.Byte) + '"/></StackPanel>'
    }
    return $x + '</WrapPanel>'
}

function Get-DiscoOra {
    try {
        $d = New-Object System.IO.DriveInfo($env:SystemDrive)
        return @{ Totale = [long]$d.TotalSize; Liberi = [long]$d.TotalFreeSpace; Usati = [long]($d.TotalSize - $d.TotalFreeSpace) }
    } catch { return @{ Totale = [long]1; Liberi = [long]0; Usati = [long]1 } }
}

function Get-PartiSpazio {
    param($Occupazione, $Disco)
    $parti = @()
    foreach ($g in $Occupazione.Gruppi) { $parti += @{ Colore = $g.Chiave; Byte = [double]$g.Byte; Testo = $script:GruppiSpazio[$g.Chiave].Nome } }
    $parti += @{ Colore = 'libero'; Byte = [double]$Disco.Liberi; Testo = 'Libero' }
    return $parti
}

function Get-DiscoXaml {
    param([switch]$Dettaglio, [switch]$SenzaCifre, [double]$Recuperabile = 0)
    $s = $script:Sync
    $d = Get-DiscoOra
    $x = '<StackPanel>'
    if (-not $SenzaCifre) {
        $x += '<DockPanel Margin="0,0,0,8"><TextBlock DockPanel.Dock="Right" VerticalAlignment="Bottom" Foreground="@TESTO2@" Text="' +
              (Get-TestoXaml ('occupato {0} di {1}' -f (Format-Al ($d.Usati / $d.Totale * 100)), (Format-Dim $d.Totale))) + '"/>' +
              '<TextBlock Style="{DynamicResource H2}" Text="' + (Get-TestoXaml ('Disco {0} {1} liberi' -f $env:SystemDrive, (Format-Dim $d.Liberi))) + '"/></DockPanel>'
    }
    if ($Dettaglio -and $s.Occupazione) {
        $parti = Get-PartiSpazio $s.Occupazione $d
        $x += (Get-BarraXaml $parti) + (Get-LegendaXaml @($parti | Where-Object { $_.Colore -ne 'libero' }))
    } else {
        $rec = [math]::Min($Recuperabile, $d.Usati)
        $parti = @(@{ Colore = 'usato'; Byte = $d.Usati - $rec; Testo = 'Occupato' },
                   @{ Colore = 'pul'; Byte = $rec; Testo = 'Recuperabile con la selezione' },
                   @{ Colore = 'libero'; Byte = [double]$d.Liberi; Testo = 'Libero' })
        $x += (Get-BarraXaml $parti) + (Get-LegendaXaml $parti)
    }
    return $x + '</StackPanel>'
}

# ============================================================
#   INIZIO
# ============================================================
function Get-PaginaInizio {
    $s = $script:Sync
    $fermo = $(if ($s.InCorso) { 'IsEnabled="False"' } else { '' })
    $u = $s.UltimaAnalisi
    $frase = 'Non hai ancora fatto un''analisi.'
    if ($u) {
        $quando = $(if ($u.Giorni -le 0) { 'oggi' } elseif ($u.Giorni -eq 1) { 'ieri' } else { '{0} giorni fa' -f $u.Giorni })
        $frase = 'Ultima analisi {0}, con {1}.' -f $quando, (Format-Conta $u.Avvisi 'avviso' 'avvisi')
        $delta = (Get-DiscoOra).Liberi - $u.Liberi
        if ([math]::Abs($delta) -ge 500MB) { $frase += ' Da allora ci sono {0} liberi in {1}.' -f (Format-Dim ([math]::Abs($delta))), $(if ($delta -gt 0) { 'piu''' } else { 'meno' }) }
    }
    $x = '<StackPanel>' + (Get-DiscoXaml -Dettaglio) +
         '<DockPanel Margin="0,8,0,20">' + (Get-PulsanteXaml $(if ($s.Occupazione) { 'Vedi cosa occupa spazio' } else { 'Misura cosa occupa spazio' }) 'scheda:spazio' 'EDA2' 'DockPanel.Dock="Right" Margin="16,0,0,0"') +
         '<TextBlock Style="{DynamicResource Sub}" VerticalAlignment="Center" Text="' + (Get-TestoXaml $frase) + '"/></DockPanel>'

    # --- le due analisi ---
    $x += '<StackPanel Orientation="Horizontal" Margin="0,0,0,8"><TextBlock Style="{DynamicResource H3}" Text="Controlla il PC"/>' +
          '<TextBlock Style="{DynamicResource Min}" Margin="8,0,0,0" VerticalAlignment="Center" Text="legge soltanto, non modifica nulla"/></StackPanel>' +
          '<Border BorderBrush="@BORDO@" BorderThickness="1" CornerRadius="8" Background="@PANNELLO@" Margin="0,0,0,20"><UniformGrid Columns="2">'
    $i = 0
    foreach ($a in @(
        @('Analisi completa', 'circa un minuto', 'Tutti i controlli, compresi salute dei dischi, aggiornamenti, driver, backup e spazio sul disco.', 'Avvia analisi completa', 'analisi:completa', 'E9D9'),
        @('Analisi rapida', 'circa 20 secondi', 'Sistema, spazio, memoria, processi, servizi, sicurezza e batteria.', 'Avvia analisi rapida', 'analisi:rapida', 'E945'))) {
        $x += '<Border Padding="18,15" BorderBrush="@BORDO@" BorderThickness="' + $(if ($i) { '1,0,0,0' } else { '0' }) + '"><DockPanel LastChildFill="True">' +
              (Get-PulsanteXaml $a[3] $a[4] $a[5] ('DockPanel.Dock="Bottom" HorizontalAlignment="Left" Margin="0,12,0,0" ' + $fermo)) +
              '<StackPanel><WrapPanel><TextBlock Style="{DynamicResource H3}" Text="' + $a[0] + '"/><TextBlock Style="{DynamicResource Min}" Margin="7,0,0,0" VerticalAlignment="Center" Text="' + $a[1] + '"/></WrapPanel>' +
              '<TextBlock Style="{DynamicResource Sub}" Margin="0,7,0,0" Text="' + (Get-TestoXaml $a[2]) + '"/></StackPanel></DockPanel></Border>'
        $i++
    }
    $x += '</UniformGrid></Border>'

    # --- diagnosi ---
    $x += '<TextBlock Style="{DynamicResource H3}" Margin="0,0,0,8" Text="Hai un problema preciso?"/><UniformGrid Columns="3" Margin="-4,0,-4,16">'
    foreach ($a in @(
        @('rete', 'Internet non va', 'Rete, indirizzo IP, router, DNS e siti sicuri', 'E774'),
        @('lento', 'Il PC e'' lento', 'Memoria, disco, processore e programmi all''avvio', 'EC4A'),
        @('disco', 'Il disco e'' pieno', 'Cosa lo occupa, cosa si toglie, i file piu'' grandi', 'EDA2'))) {
        $x += '<Button Tag="diagnosi:' + $a[0] + '" ' + $fermo + ' Margin="4,0,4,4" Padding="12,10" Background="@PANNELLO@" BorderBrush="@BORDO@" HorizontalContentAlignment="Stretch" VerticalAlignment="Stretch">' +
              '<DockPanel>' + (Get-IconaXaml $a[3] '@ACCENTOT@' 16 'DockPanel.Dock="Left" VerticalAlignment="Top" Margin="0,2,10,0"') +
              '<StackPanel><TextBlock FontWeight="SemiBold" TextWrapping="Wrap" Text="' + (Get-TestoXaml $a[1]) + '"/><TextBlock Style="{DynamicResource Min}" Margin="0,2,0,0" Text="' + (Get-TestoXaml $a[2]) + '"/></StackPanel></DockPanel></Button>'
    }
    $x += '</UniformGrid>'

    # --- cosa vogliono dire i gruppi ---
    $x += '<TextBlock Style="{DynamicResource H3}" Margin="0,0,0,6" Text="I gruppi di operazioni"/><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><Grid.RowDefinitions>' + ('<RowDefinition Height="Auto"/>' * $script:Livelli.Count) + '</Grid.RowDefinitions>'
    $i = 0
    foreach ($l in $script:Livelli.Keys) {
        $x += '<TextBlock Grid.Row="' + $i + '" FontWeight="SemiBold" Margin="0,3,18,3" Foreground="' + $script:Livelli[$l].Colore + '" Text="' + $script:Livelli[$l].Nome + '"/>' +
              '<TextBlock Grid.Row="' + $i + '" Grid.Column="1" Margin="0,3" Style="{DynamicResource Sub}" Text="' + (Get-TestoXaml $script:Livelli[$l].Frase) + '"/>'
        $i++
    }
    return $x + '</Grid></StackPanel>'
}

# ============================================================
#   OPERAZIONI: pronte, in corso, finite
# ============================================================
function Get-PaginaOperazioni {
    $s = $script:Sync
    $corsa = ($s.Fase -eq 'corsa'); $fine = ($s.Fase -eq 'fine')
    $elenco = @($(if ($s.Fase -eq 'scelta') { Get-SelezioneGui } else { $s.CodaIds | ForEach-Object { Get-Task -Id $_ } }))
    if ($elenco.Count -eq 0) {
        return '<StackPanel>' + (Get-TestataXaml 'Nessuna operazione scelta' 'Spunta le operazioni nell''elenco a sinistra, oppure parti da quelle consigliate.') +
               (Get-PulsanteXaml 'Usa la selezione consigliata' 'preset:Consigliata' '' 'HorizontalAlignment="Left" Margin="0,16,0,0"') + '</StackPanel>'
    }
    $sim = [bool]$(if ($s.Fase -eq 'scelta') { $false } else { $s.CorsaSimulata })
    $liberati = [double]0; $ko = 0; $parz = 0; $saltati = 0
    foreach ($e in $s.Esiti.Values) { $liberati += $e.Byte; $saltati += $e.Saltati; if ($e.Esito -eq 'FALLITO') { $ko++ } elseif ($e.Esito -eq 'PARZIALE') { $parz++ } }

    $x = '<StackPanel>'
    if ($corsa) {
        $fatte = $s.Esiti.Count
        $nome = $(if ($s.OpCorrente) { (Get-Task -Id $s.OpCorrente).Nome } else { 'preparazione' })
        $sotto = $(if ($s.Annulla) { 'Finisce l''operazione in corso, poi si ferma.' } elseif ($sim) { 'Nessun file viene cancellato.' } elseif ($liberati -gt 0) { '{0} liberati finora.' -f (Format-Dim $liberati) } else { 'Puoi continuare a usare il PC.' })
        $x += (Get-TestataXaml ('{0} {1} di {2}: {3}' -f $(if ($sim) { 'Simulazione' } else { 'Operazione' }), [math]::Min($fatte + 1, $elenco.Count), $elenco.Count, $nome) $sotto) +
              '<Grid Height="6" Margin="0,16,0,16"><Border Background="@TRACCIA@" CornerRadius="3"/><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="' + (Get-NumeroXaml ([math]::Max(0.01, $fatte))) + '*"/><ColumnDefinition Width="' + (Get-NumeroXaml ($elenco.Count - $fatte + 0.001)) + '*"/></Grid.ColumnDefinitions><Border Background="@ACCENTOT@" CornerRadius="3"/></Grid></Grid>'
    } elseif ($fine) {
        $nFatte = $s.Esiti.Count
        $coda = ''
        if ($saltati -gt 0 -and -not $sim) { $coda = ' {0} in uso e {1}: e'' normale, si toglieranno la prossima volta.' -f (Format-Conta $saltati 'elemento era' 'elementi erano'), $(if ($saltati -eq 1) { 'e'' stato saltato' } else { 'sono stati saltati' }) }
        if ($nFatte -lt $elenco.Count) { $coda += ' Interrotto su richiesta: {0} non eseguite.' -f ($elenco.Count - $nFatte) }
        $pul = '';
        if ($sim) { $pul = (Get-PulsanteXaml 'Passa all''esecuzione vera' 'davvero') }
        else { $pul = (Get-PulsanteXaml 'Esporta report' 'report' 'E74E') + (Get-PulsanteXaml 'Nuova selezione' 'nuova' '' 'Margin="8,0,0,0"') }
        if ($ko -gt 0)       { $t = Format-Conta $ko 'operazione non riuscita' 'operazioni non riuscite'; $so = 'Sotto trovi il motivo, voce per voce.' + $coda }
        elseif ($sim)        { $t = $(if ($liberati -gt 0) { 'Puoi liberare {0}' -f (Format-Dim $liberati) } else { 'Simulazione completata' }); $so = 'Era una simulazione: nessun file e'' stato cancellato.' + $coda }
        elseif ($parz -gt 0) { $t = $(if ($liberati -gt 0) { 'Liberati {0}' -f (Format-Dim $liberati) } else { 'Operazioni completate' }); $so = ('{0} con avvisi: il motivo e'' sotto.' -f (Format-Conta $parz 'operazione' 'operazioni')) + $coda }
        else                 { $t = $(if ($liberati -gt 0) { 'Liberati {0}' -f (Format-Dim $liberati) } else { 'Operazioni completate' }); $so = 'Tutto senza errori.' + $coda }
        $x += (Get-TestataXaml $t $so $pul) + '<Border Margin="0,18,0,18">' + (Get-DiscoXaml -Recuperabile $(if ($sim) { $liberati } else { 0 })) + '</Border>'
    } else {
        $rec = [double]0
        foreach ($t in $elenco) { if ($s.Misure.ContainsKey($t.Id)) { $rec += $s.Misure[$t.Id].Byte } }
        $x += (Get-TestataXaml (Format-Conta $elenco.Count 'operazione pronta' 'operazioni pronte') $(if ($rec -gt 0) { 'Verranno eseguite in quest''ordine.' } else { 'Verranno eseguite in quest''ordine. Per sapere prima quanto spazio si libera, attiva la simulazione.' })) +
              '<Border Margin="0,18,0,18">' + (Get-DiscoXaml -Recuperabile $rec) + '</Border>'
    }

    # --- tabella ---
    $col = '<Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/><ColumnDefinition Width="92"/><ColumnDefinition Width="100"/></Grid.ColumnDefinitions>'
    $tit = 'FontSize="12" Foreground="@TESTO3@"'
    $x += '<Grid Margin="0,0,0,6">' + $col + '<TextBlock Grid.Column="1" ' + $tit + ' Text="Operazione"/><TextBlock Grid.Column="2" ' + $tit + ' HorizontalAlignment="Right" Text="' + $(if (($fine -or $corsa) -and -not $sim) { 'Liberato' } else { 'Spazio' }) + '"/>' +
          '<TextBlock Grid.Column="3" ' + $tit + ' HorizontalAlignment="Right" Text="' + $(if ($fine) { 'Durata' } elseif ($corsa) { 'Tempo' } else { 'Tempo stimato' }) + '"/></Grid>'
    foreach ($t in $elenco) {
        $e = $s.Esiti[$t.Id]
        if ($s.Fase -eq 'scelta') { $e = $null }
        $ora = ($corsa -and $s.OpCorrente -eq $t.Id -and -not $e)
        $liv = $t.Livello
        if ($e) {
            $ico = switch ($e.Esito) { 'OK' { Get-IconaXaml 'E73E' '@OK@' } 'PARZIALE' { Get-IconaXaml 'E7BA' '@AVVISO@' } default { Get-IconaXaml 'E711' '@ROSSO@' } }
        } elseif ($ora) { $ico = Get-IconaXaml 'E72C' '@ACCENTOT@' 15 'x:Name="Gira" RenderTransformOrigin="0.5,0.5" HorizontalAlignment="Left"' }
        elseif ($corsa)  { $ico = Get-IconaXaml 'E823' '@TESTO3@' }
        elseif ($fine)   { $ico = Get-IconaXaml 'E738' '@TESTO3@' }
        else             { $ico = Get-IconaXaml $script:Categorie[$t.Categoria] '@TESTO3@' }
        $ico = $ico.Replace('Style="{DynamicResource Ico}"', 'Style="{DynamicResource Ico}" VerticalAlignment="Top" Margin="0,2,0,0"')

        $mis = $(if ($e) { $e } elseif ($s.Misure.ContainsKey($t.Id)) { $s.Misure[$t.Id] } else { $null })
        $spazio = '-'
        if ($t.Categoria -eq 'Pulizia' -and $mis) {
            if ($mis.Byte -gt 0) { $spazio = Format-Dim $mis.Byte }
            elseif ($t.ContainsKey('SenzaMisura') -and ($sim -or -not $e)) { $spazio = 'non si sa' }
            else { $spazio = $(if ($e -and -not $sim) { '0 MB' } else { 'vuota' }) }
        }
        $tempo = $(if ($e) { Format-DurataVera $e.Secondi } else { Format-TempoBreve $t.Stima })

        $riga = '<WrapPanel><TextBlock TextWrapping="Wrap" Text="' + (Get-TestoXaml $t.Nome) + '"/>'
        if ($liv -ne 'Sicuro') { $riga += '<TextBlock FontSize="12" Margin="8,1,0,0" Foreground="' + $script:Livelli[$liv].Colore + '" Text="' + $script:Livelli[$liv].Uno + '"/>' }
        $ap = $s.Aperti.ContainsKey('op:' + $t.Id)
        $voci = @(); $note = @()
        if ($mis) { $voci = @($mis.Voci); if ($e -and ($t.Categoria -ne 'Pulizia' -or $e.Esito -ne 'OK')) { $note = @($e.Note) } }
        if ($voci.Count -gt 0)      { $riga += Get-LinkXaml $(if ($ap) { 'Nascondi i file' } else { 'Mostra i file' }) ('apri:op:' + $t.Id) }
        elseif ($note.Count -gt 0)  { $riga += Get-LinkXaml $(if ($ap) { 'Nascondi i dettagli' } else { 'Mostra i dettagli' }) ('apri:op:' + $t.Id) }
        $riga += '</WrapPanel>'
        if ($s.Fase -eq 'scelta') { $riga += '<TextBlock Style="{DynamicResource Min}" Margin="0,2,0,0" Text="' + (Get-TestoXaml $t.Descrizione) + '"/>' }
        if ($e) { foreach ($m in @($e.Errori | Select-Object -First 4)) { $riga += '<TextBlock FontSize="12" Margin="0,3,0,0" TextWrapping="Wrap" Foreground="' + $(if ($e.Esito -eq 'FALLITO') { '@ROSSO@' } else { '@AVVISO@' }) + '" Text="' + (Get-TestoXaml $m) + '"/>' } }
        if ($ap -and ($voci.Count -gt 0 -or $note.Count -gt 0)) {
            $riga += '<Border Margin="0,7,0,3" Padding="10,7" Background="@OUT@" BorderBrush="@BORDO@" BorderThickness="1" CornerRadius="4"><StackPanel TextElement.FontFamily="Consolas" TextElement.FontSize="12">'
            if ($voci.Count -gt 0) {
                foreach ($v in $voci) {
                    $riga += '<DockPanel Margin="0,1"><TextBlock DockPanel.Dock="Right" Margin="20,0,0,0" Foreground="@TESTO2@" Text="' + (Format-Dim $v.Byte) + '"/><TextBlock Foreground="@TESTO2@" TextTrimming="CharacterEllipsis" ToolTip="' + (Get-TestoXaml $v.Percorso -Grezzo) + '" Text="' + (Get-TestoXaml (Format-Percorso $v.Nome $(if ($s.Stretta) { 36 } else { 70 })) -Grezzo) + '"/></DockPanel>'
                }
                if ($mis.Altre -gt 0) { $riga += '<DockPanel Margin="0,1"><TextBlock DockPanel.Dock="Right" Foreground="@TESTO2@" Text="' + (Format-Dim $mis.AltreByte) + '"/><TextBlock Foreground="@TESTO2@" Text="' + (Get-TestoXaml (Format-Conta $mis.Altre 'altro elemento' 'altri elementi')) + '"/></DockPanel>' }
            } else {
                foreach ($n in @($note | Select-Object -First 25)) { $riga += '<TextBlock Margin="0,1" TextWrapping="Wrap" Foreground="@TESTO2@" Text="' + (Get-TestoXaml $n) + '"/>' }
            }
            $riga += '</StackPanel></Border>'
        }
        $spento = ($corsa -and -not $e -and -not $ora)
        $x += '<Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Padding="0,8"' + $(if ($ora) { ' Background="@ACCENTOV@"' } else { '' }) + $(if ($spento) { ' Opacity="0.6"' } else { '' }) + '><Grid>' + $col + $ico +
              '<StackPanel Grid.Column="1">' + $riga + '</StackPanel><TextBlock Grid.Column="2" HorizontalAlignment="Right" Text="' + $spazio + '"/><TextBlock Grid.Column="3" HorizontalAlignment="Right" Text="' + $tempo + '"/></Grid></Border>'
    }
    return $x + '</StackPanel>'
}

# ============================================================
#   ANALISI E DIAGNOSI
# ============================================================

# Il rimedio da proporre per ogni tipo di avviso: testo e azione.
# Le pagine di Impostazioni sono quelle documentate da Microsoft:
# https://learn.microsoft.com/windows/apps/develop/launch/launch-settings
$script:Rimedi = @{
    spazio        = @('Seleziona la pulizia sicura', 'aggiungi:PuliziaSicura')
    aggiornamenti = @('Seleziona l''aggiornamento', 'aggiungi:upd_windows')
    ripristino    = @('Seleziona il punto di ripristino', 'aggiungi:maint_restorepoint')
    avvio         = @('Apri Impostazioni', 'avvio')
    memoria       = @('Guarda chi la usa', 'monitor')
    supporto      = @('Apri Windows Update', 'apriuri:ms-settings:windowsupdate')
    sicurezza     = @('Apri Sicurezza di Windows', 'apriuri:ms-settings:windowsdefender')
    energia       = @('Apri Alimentazione', 'apriuri:ms-settings:powersleep')
    backup        = @('Apri Backup', 'apriuri:ms-settings:backup')
    sensore       = @('Apri Archiviazione', 'apriuri:ms-settings:storagesense')
    driver        = @('Apri Gestione dispositivi', 'apriuri:devmgmt.msc')
    servizi       = @('Apri Servizi', 'apriuri:services.msc')
}

function Get-PaginaAnalisi {
    $s = $script:Sync
    $fermo = $(if ($s.InCorso) { 'IsEnabled="False"' } else { '' })
    if ($s.InCorso -and $s.Modo -in @('analisi','diagnosi')) {
        $tit = $(if ($s.Modo -eq 'diagnosi') { 'Diagnosi in corso' } elseif ($s.Rapida) { 'Analisi rapida in corso' } else { 'Analisi completa in corso' })
        return '<StackPanel>' + (Get-TestataXaml $tit 'Legge soltanto, non modifica nulla.') +
               '<ProgressBar Height="6" Margin="0,18,0,10" IsIndeterminate="True" Foreground="@ACCENTOT@" Background="@TRACCIA@" BorderThickness="0"/>' +
               '<TextBlock x:Name="PassoAnalisi" Style="{DynamicResource Sub}" Text="' + (Get-TestoXaml $s.Sezione) + '"/></StackPanel>'
    }
    if ($s.Diagnosi) {
        $d = $s.Diagnosi
        $t = switch ($d.Tipo) { 'rete' { 'Internet non va' } 'lento' { 'Il PC e'' lento' } default { 'Il disco e'' pieno' } }
        $x = '<StackPanel>' + (Get-TestataXaml $(if ($d.Conclusione) { ($d.Conclusione -split '\. ', 2)[0].TrimEnd('.') } else { $t }) ('Diagnosi: ' + $t)) + '<StackPanel Margin="0,16,0,0">'
        foreach ($p in $d.Passi) {
            $i = switch ($p.Esito) { 'ok' { Get-IconaXaml 'E73E' '@OK@' } 'ko' { Get-IconaXaml 'E7BA' '@AVVISO@' } default { Get-IconaXaml 'E946' '@TESTO3@' } }
            $x += '<Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Padding="0,9"><DockPanel><Border DockPanel.Dock="Left" Width="30" VerticalAlignment="Top" Padding="0,1,0,0">' + $i.Replace('VerticalAlignment', 'HorizontalAlignment="Left" VerticalAlignment') + '</Border><StackPanel><TextBlock TextWrapping="Wrap" Text="' + (Get-TestoXaml $p.Testo) + '"/>'
            if ($p.Consiglio) { $x += '<TextBlock Style="{DynamicResource Min}" Margin="0,2,0,0" Text="' + (Get-TestoXaml $p.Consiglio) + '"/>' }
            $x += '</StackPanel></DockPanel></Border>'
        }
        $x += '</StackPanel>'
        if ($d.Proposte) {
            $x += '<Border Margin="0,10,0,0" Padding="14,11" CornerRadius="8" Background="@ACCENTOV@"><TextBlock TextWrapping="Wrap" Text="' + (Get-TestoXaml ('Ho gia'' selezionato a sinistra: {0}. Per avviarle premi il pulsante in basso.' -f ($d.Proposte -join ', '))) + '"/></Border>'
        }
        $x += '<StackPanel Orientation="Horizontal" Margin="0,16,0,0">'
        if ($d.Tipo -eq 'lento') { $x += Get-PulsanteXaml 'Guarda chi sta consumando' 'monitor' 'E9D2' 'Margin="0,0,8,0"' }
        if ($d.Tipo -eq 'disco') { $x += Get-PulsanteXaml 'Vedi cosa occupa spazio' 'scheda:spazio' 'EDA2' 'Margin="0,0,8,0"' }
        if ($d.Tipo -eq 'lento') { $x += Get-PulsanteXaml 'Programmi all''avvio' 'avvio' 'E7B5' 'Margin="0,0,8,0"' }
        return $x + (Get-PulsanteXaml 'Testo completo' 'scheda:testo') + '</StackPanel></StackPanel>'
    }
    if (-not $s.Analisi) {
        return '<StackPanel>' + (Get-TestataXaml 'Nessuna analisi in questa sessione' 'L''analisi legge lo stato del PC e non modifica nulla.') + '<StackPanel Orientation="Horizontal" Margin="0,16,0,0">' +
               (Get-PulsanteXaml 'Avvia analisi completa' 'analisi:completa' 'E9D9' $fermo) + (Get-PulsanteXaml 'Avvia analisi rapida' 'analisi:rapida' 'E945' ('Margin="8,0,0,0" ' + $fermo)) + '</StackPanel></StackPanel>'
    }

    $a = $s.Analisi
    $avv = @($a.Avvisi)
    $sotto = ''
    if ($a.Confronto) {
        $c = $a.Confronto
        $sotto = 'Rispetto a {0}: {1} liberi in {2}' -f $(if ($c.Giorni -le 0) { 'oggi' } elseif ($c.Giorni -eq 1) { 'ieri' } else { '{0} giorni fa' -f $c.Giorni }), (Format-Dim ([math]::Abs($c.Delta))), $(if ($c.Delta -ge 0) { 'piu''' } else { 'meno' })
        $nuovi = @($avv | Where-Object { $_.Nuovo }).Count
        if ($nuovi) { $sotto += ', {0}' -f (Format-Conta $nuovi 'avviso nuovo' 'avvisi nuovi') }
        if ($a.Risolti) { $sotto += ', {0}' -f (Format-Conta $a.Risolti 'problema risolto' 'problemi risolti') }
        $sotto += '.'
    }
    if ($a.Rapida) { $sotto = ('Analisi rapida. Quella completa controlla anche dischi, aggiornamenti, driver e backup. ' + $sotto).Trim() }
    $tit = $(if ($avv.Count -eq 0) { 'Nessun problema trovato' } elseif ($avv.Count -eq 1) { 'Una cosa merita attenzione' } else { '{0} cose meritano attenzione' -f $avv.Count })
    $x = '<StackPanel>' + (Get-TestataXaml $tit $sotto ((Get-PulsanteXaml 'Testo completo' 'scheda:testo') + (Get-PulsanteXaml 'Esporta report' 'report' 'E74E' 'Margin="8,0,0,0"')))
    if ($avv.Count -gt 0) {
        $x += '<Border Margin="0,16,0,0" BorderBrush="@AVVISOB@" BorderThickness="1" CornerRadius="8" Background="@AVVISOV@"><StackPanel>'
        $i = 0
        foreach ($v in $avv) {
            $x += '<Border Padding="14,10" BorderBrush="@AVVISOB@" BorderThickness="' + $(if ($i) { '0,1,0,0' } else { '0' }) + '"><DockPanel>' + (Get-IconaXaml 'E7BA' '@AVVISO@' 15 'DockPanel.Dock="Left" Margin="0,0,11,0"')
            $r = $script:Rimedi[[string]$v.Tipo]
            if ($r) { $x += Get-PulsanteXaml $r[0] $r[1] '' 'DockPanel.Dock="Right" Margin="14,0,0,0"' }
            $x += '<TextBlock VerticalAlignment="Center" TextWrapping="Wrap"><Run Text="' + (Get-TestoXaml $v.Testo) + '"/>'
            if ($v.Nuovo) { $x += '<Run Text="  nuovo" FontSize="11" FontWeight="SemiBold" Foreground="@AVVISO@"/>' }
            $x += '</TextBlock></DockPanel></Border>'
            $i++
        }
        $x += '</StackPanel></Border>'
    }
    $x += '<TextBlock Style="{DynamicResource H3}" Margin="0,20,0,8" Text="Tutti i controlli"/><UniformGrid Columns="' + $(if ($s.Stretta) { 1 } else { 2 }) + '" Margin="0,0,-32,0">'
    # Due colonne indipendenti: una voce su due righe non allunga le altre.
    $meta = @('', ''); $i = 0
    foreach ($c in $a.Controlli) {
        $meta[$i % 2] += '<Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Padding="0,7" Margin="0,0,32,0"><DockPanel>' + (Get-IconaXaml $(if ($c.Bene) { 'E73E' } else { 'E7BA' }) $(if ($c.Bene) { '@OK@' } else { '@AVVISO@' }) 13 'DockPanel.Dock="Left" VerticalAlignment="Top" Margin="0,2,9,0"') +
              '<TextBlock DockPanel.Dock="Left" Width="132" TextWrapping="Wrap" Margin="0,0,8,0" Foreground="@TESTO2@" Text="' + (Get-TestoXaml $c.Nome) + '"/><TextBlock TextWrapping="Wrap" Text="' + (Get-TestoXaml $c.Valore) + '"/></DockPanel></Border>'
        $i++
    }
    if ($s.Stretta) { $meta = @(($meta[0] + $meta[1]), '') }
    return $x + '<StackPanel>' + $meta[0] + '</StackPanel><StackPanel>' + $meta[1] + '</StackPanel></UniformGrid></StackPanel>'
}

# ============================================================
#   SPAZIO
# ============================================================
function Get-PaginaSpazio {
    $s = $script:Sync
    if ($s.InCorso -and $s.Modo -eq 'spazio') {
        return '<StackPanel>' + (Get-TestataXaml 'Misura dello spazio in corso' 'Legge la dimensione di ogni file del disco: di solito basta meno di un minuto, con un disco lento fino a quattro.') +
               '<ProgressBar Height="6" Margin="0,18,0,0" IsIndeterminate="True" Foreground="@ACCENTOT@" Background="@TRACCIA@" BorderThickness="0"/></StackPanel>'
    }
    $fermo = $(if ($s.InCorso) { 'IsEnabled="False"' } else { '' })
    $o = $s.Occupazione
    if (-not $o) {
        return '<StackPanel>' + (Get-TestataXaml 'Cosa occupa il disco' 'Non e'' ancora stato misurato. La misura legge soltanto e non modifica nulla.') + '<Border Margin="0,16">' + (Get-DiscoXaml) + '</Border>' +
               (Get-PulsanteXaml 'Misura adesso' 'misura' 'E72C' ('HorizontalAlignment="Left" ' + $fermo)) + '</StackPanel>'
    }
    $d = Get-DiscoOra
    $us = [math]::Max(1.0, [double]$o.Usati)
    $max = @($o.Gruppi | Sort-Object { [double]$_.Byte } -Descending)[0]
    $voce = @($max.Voci)[0]
    $sotto = '{0} su {1}.' -f (Format-Dim $max.Byte), (Format-Dim $us)
    if ($voce) { $sotto += ' La voce piu'' grande e'' {0}, con {1}.' -f $voce.Nome, (Format-Dim $voce.Byte) }
    $sotto += ' Sul disco {0} restano {1} liberi.' -f $env:SystemDrive, (Format-Dim $d.Liberi)
    $quando = 'Misurato adesso.'
    try {
        $fa = (Get-Date) - [datetime]$o.Data
        if ($fa.TotalDays -ge 2) { $quando = 'Misurato {0} giorni fa.' -f [int]$fa.TotalDays } elseif ($fa.TotalHours -ge 1) { $quando = 'Misurato il {0:dd/MM} alle {0:HH:mm}.' -f [datetime]$o.Data }
    } catch { }
    if ($o.Parziale) { $quando += ' Il disco e'' lento e il tempo e'' scaduto: i valori sono minimi. "Misura di nuovo" ha piu'' tempo.' }
    $x = '<StackPanel>' + (Get-TestataXaml ('{0}: {1} dello spazio occupato' -f $script:GruppiSpazio[$max.Chiave].Nome, (Format-Parte ($max.Byte / $us))) $sotto (Get-PulsanteXaml 'Misura di nuovo' 'misura' 'E72C' $fermo)) +
         '<Border Margin="0,16,0,0">' + (Get-DiscoXaml -Dettaglio -SenzaCifre) + '</Border><TextBlock Style="{DynamicResource Min}" Margin="0,2,0,18" Text="' + (Get-TestoXaml $quando) + '"/>' +
         '<TextBlock Style="{DynamicResource H3}" Margin="0,0,0,8" Text="Cosa occupa spazio"/>'

    foreach ($g in $o.Gruppi) {
        if ($g.Byte -le 0) { continue }
        $k = $g.Chiave; $info = $script:GruppiSpazio[$k]; $voci = @($g.Voci); $ap = $s.Aperti.ContainsKey('sp:' + $k)
        $q = [math]::Max(0.0, [math]::Min(1.0, $g.Byte / $us))
        $sunto = $info.Frase
        if ($voci.Count -gt 0 -and $k -ne 'altro') { $sunto = (@($voci | Select-Object -First $(if ($k -eq 'file') { 4 } else { 3 })) | ForEach-Object { '{0} {1}' -f ($_.Nome -replace ' \(.*', ''), (Format-Dim $_.Byte) }) -join ', ' }
        $pct = $(if ($q -lt 0.01) { 'meno dell''1%' } else { '{0:N0}%' -f ($q * 100) })
        $x += '<Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0"><StackPanel><Button Style="{DynamicResource Riga}" Tag="apri:sp:' + $k + '"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="26"/><ColumnDefinition Width="*"/><ColumnDefinition Width="150"/><ColumnDefinition Width="122"/><ColumnDefinition Width="24"/></Grid.ColumnDefinitions>' +
              '<Border Width="12" Height="12" CornerRadius="2" HorizontalAlignment="Left" Background="' + $script:ColoriSpazio[$k] + '"/>' +
              '<StackPanel Grid.Column="1" Margin="0,0,14,0"><TextBlock Text="' + (Get-TestoXaml $info.Nome) + '"/><TextBlock Style="{DynamicResource Min}" Text="' + (Get-TestoXaml $sunto) + '"/></StackPanel>' +
              '<Grid Grid.Column="2" Height="8"><Border Background="@TRACCIA@" CornerRadius="4"/><Grid><Grid.ColumnDefinitions><ColumnDefinition MinWidth="4" Width="' + (Get-NumeroXaml ($q + 0.0001)) + '*"/><ColumnDefinition Width="' + (Get-NumeroXaml (1 - $q)) + '*"/></Grid.ColumnDefinitions><Border CornerRadius="4" Background="' + $script:ColoriSpazio[$k] + '"/></Grid></Grid>' +
              '<StackPanel Grid.Column="3" HorizontalAlignment="Right" VerticalAlignment="Center"><TextBlock FontWeight="SemiBold" HorizontalAlignment="Right" Text="' + (Format-Dim $g.Byte) + '"/><TextBlock FontSize="12" HorizontalAlignment="Right" Foreground="@TESTO2@" Text="' + (Get-TestoXaml $pct) + '"/></StackPanel>' +
              (Get-IconaXaml $(if ($ap) { 'E70E' } else { 'E70D' }) '@TESTO3@' 11 'Grid.Column="4" HorizontalAlignment="Right"') + '</Grid></Button>'
        if ($ap) {
            $x += '<StackPanel Margin="30,0,4,14">'
            foreach ($v in @($voci | Select-Object -First 10)) {
                $nota = $(if ($v.File -gt 0) { '{0:N0} file' -f $v.File } else { '' })
                $x += '<Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Padding="0,5"><DockPanel><TextBlock DockPanel.Dock="Right" Margin="14,0,0,0" Text="' + (Format-Dim $v.Byte) + '"/><TextBlock DockPanel.Dock="Right" Margin="14,0,0,0" FontSize="12" Foreground="@TESTO3@" VerticalAlignment="Center" Text="' + $nota + '"/><TextBlock TextTrimming="CharacterEllipsis" Text="' + (Get-TestoXaml $v.Nome) + '"/></DockPanel></Border>'
            }
            if ($voci.Count -gt 10) {
                $resto = [double]0; foreach ($v in @($voci | Select-Object -Skip 10)) { $resto += $v.Byte }
                $x += '<Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0" Padding="0,5"><DockPanel><TextBlock DockPanel.Dock="Right" Text="' + (Format-Dim $resto) + '"/><TextBlock Foreground="@TESTO2@" Text="' + ('Altre {0} voci' -f ($voci.Count - 10)) + '"/></DockPanel></Border>'
            }
            $x += '<TextBlock Style="{DynamicResource Sub}" Margin="0,8,0,0" Text="' + (Get-TestoXaml $info.Aiuto) + '"/>'
            $b = switch ($k) { 'file' { @('Apri la cartella personale', 'cartella') } 'prog' { @('Apri App installate', 'apriuri:ms-settings:appsfeatures') } 'pul' { @('Seleziona la pulizia sicura', 'aggiungi:PuliziaSicura') } default { $null } }
            if ($b) { $x += Get-PulsanteXaml $b[0] $b[1] '' 'HorizontalAlignment="Left" Margin="0,10,0,0"' }
            $x += '</StackPanel>'
        }
        $x += '</StackPanel></Border>'
    }

    $gr = @($o.Grandi)
    if ($gr.Count -gt 0) {
        $x += '<TextBlock Style="{DynamicResource H3}" Margin="0,20,0,2" Text="' + (Get-TestoXaml 'I file piu'' grandi nella tua cartella') + '"/>' + '<TextBlock Style="{DynamicResource Min}" Margin="0,0,0,8" Text="' + (Get-TestoXaml 'Premi un nome per vederlo nella sua cartella. Il programma non li cancella mai.') + '"/>'
        foreach ($f in $gr) {
            $dove = Split-Path -Parent $f.Percorso
            if ($dove.StartsWith($env:USERPROFILE, [System.StringComparison]::OrdinalIgnoreCase)) { $dove = '~' + $dove.Substring($env:USERPROFILE.Length) }
            $eta = ''
            try { $m = ((Get-Date) - [datetime]$f.Modificato).TotalDays; $eta = $(if ($m -lt 31) { 'questo mese' } elseif ($m -lt 365) { Format-Conta ([int][math]::Floor($m / 30.4)) 'mese fa' 'mesi fa' } else { Format-Conta ([int][math]::Floor($m / 365)) 'anno fa' 'anni fa' }) } catch { }
            $x += '<Border BorderBrush="@BORDO@" BorderThickness="0,1,0,0"><Button Style="{DynamicResource Riga}" Tag="' + (Get-TestoXaml ('mostra:' + $f.Percorso) -Grezzo) + '" ToolTip="' + (Get-TestoXaml $f.Percorso -Grezzo) + '"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="100"/><ColumnDefinition Width="80"/></Grid.ColumnDefinitions>' +
                  '<StackPanel Margin="0,0,12,0"><TextBlock TextTrimming="CharacterEllipsis" Text="' + (Get-TestoXaml (Split-Path -Leaf $f.Percorso) -Grezzo) + '"/><TextBlock FontSize="12" Foreground="@TESTO2@" TextTrimming="CharacterEllipsis" Text="' + (Get-TestoXaml $dove -Grezzo) + '"/></StackPanel>' +
                  '<TextBlock Grid.Column="1" HorizontalAlignment="Right" VerticalAlignment="Center" FontSize="12" Foreground="@TESTO2@" Text="' + $eta + '"/><TextBlock Grid.Column="2" HorizontalAlignment="Right" VerticalAlignment="Center" Text="' + (Format-Dim $f.Byte) + '"/></Grid></Button></Border>'
        }
    }
    return $x + '</StackPanel>'
}
