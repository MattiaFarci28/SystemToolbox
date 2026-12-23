# ============================================================
#   Scene.ps1 - la finestra in ogni situazione, con dati inventati
#
#   Usato da Foto.ps1 e da Collaudo.ps1. Costruisce la finestra
#   vera senza aprirla e la porta in uno stato preciso: nessuna
#   operazione viene eseguita e niente viene letto dal sistema,
#   nemmeno lo spazio del disco.
# ============================================================

$script:NomiScene = @('inizio','scelta','corsa','fine','errori','simulazione','analisi','analisi-corsa','diagnosi','spazio','spazio-aperto','testo','monitor','monitor-tranquillo','monitor-disco','monitor-lungo','monitor-registro','monitor-rete','conferma','conferma-lunga')

# Il disco delle scene: sempre lo stesso, su qualunque PC.
function Get-DiscoOra { return @{ Totale = [long]476GB; Liberi = [long]78GB; Usati = [long]398GB } }

# Una finestra mai aperta non calcola la disposizione: il contenuto
# passa in un riquadro con gli stessi stili e caratteri.
function New-FoglioScena {
    param($Finestra, $Contenuto, [int]$Larghezza, [int]$Altezza)
    $b = New-Object System.Windows.Controls.Border
    $b.Background = $Finestra.Background
    $b.Resources  = $Finestra.Resources
    $b.UseLayoutRounding = $true
    [System.Windows.Documents.TextElement]::SetForeground($b, $Finestra.Foreground)
    [System.Windows.Documents.TextElement]::SetFontFamily($b, $Finestra.FontFamily)
    [System.Windows.Documents.TextElement]::SetFontSize($b, $Finestra.FontSize)
    [System.Windows.Media.TextOptions]::SetTextFormattingMode($b, 'Display')
    $b.Child = $Contenuto
    $b.Tag = New-Object System.Windows.Size($Larghezza, $Altezza)
    Update-FoglioScena $b
    return $b
}

function Update-FoglioScena {
    param($Foglio)
    for ($i = 0; $i -lt 3; $i++) {
        $Foglio.Measure($Foglio.Tag)
        $Foglio.Arrange((New-Object System.Windows.Rect($Foglio.Tag)))
        $Foglio.UpdateLayout()
        # Lascia finire a WPF i calcoli che rimanda a dopo.
        $Foglio.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::ContextIdle)
    }
}

function New-EsitoEsempio {
    param([double]$MB = 0, [double]$Secondi = 3, [string]$Esito = 'OK', $Errori = @(), $Voci = @(), [int]$Altre = 0, $Note = @(), [int]$Saltati = 0)
    return @{ Esito = $Esito; Byte = $MB * 1MB; Secondi = $Secondi; Saltati = $Saltati; Errori = $Errori; Note = $Note; Voci = $Voci; Altre = $Altre; AltreByte = $MB * 0.4MB }
}

function Get-EsitiEsempio {
    $temp = 'C:\Users\esempio\AppData\Local\Temp'
    return @{
        clean_temp_user     = New-EsitoEsempio -MB 1240 -Secondi 12.4 -Altre 1318 -Saltati 23 -Voci @(
            @{ Percorso = "$temp\installer_7f3a"; Nome = "$temp\installer_7f3a"; Byte = 412MB }
            @{ Percorso = "$temp\video_export.tmp"; Nome = "$temp\video_export.tmp"; Byte = 286MB }
            @{ Percorso = "$temp\{0A1B2C3D-nome-con-graffe}"; Nome = '{0A1B2C3D-nome-con-graffe} & <altro>'; Byte = 64MB })
        clean_temp_system   = New-EsitoEsempio -MB 312 -Secondi 9.3
        clean_temp_allusers = New-EsitoEsempio -MB 486 -Secondi 18.6
        clean_trash         = New-EsitoEsempio -MB 2150 -Secondi 9.3 -Voci @(@{ Percorso = 'C:\$Recycle.Bin\S-1-5\$RX4.mp4'; Nome = 'prova_montaggio.mp4'; Byte = 1600MB })
        clean_wer           = New-EsitoEsempio -MB 38 -Secondi 3.1
        clean_crashdump     = New-EsitoEsempio -MB 640 -Secondi 3.1
        clean_deliveryopt   = New-EsitoEsempio -MB 0 -Secondi 6.2
        clean_browsercache  = New-EsitoEsempio -MB 920 -Secondi 27.9
        clean_wucache       = New-EsitoEsempio -MB 1430 -Secondi 37.2
        net_flushdns        = New-EsitoEsempio -Secondi 1.9
        net_arpcache        = New-EsitoEsempio -Secondi 1.9
        net_renew           = New-EsitoEsempio -Secondi 15.5
        net_registerdns     = New-EsitoEsempio -Secondi 3.1
    }
}

function Get-OccupazioneEsempio {
    $v = { param($N, $GB, $F = 0, $Id = '') [pscustomobject]@{ Nome = $N; Byte = [long]($GB * 1GB); File = [long]$F; Id = $Id } }
    $gr = { param($K, $Voci) $b = [long]0; foreach ($x in $Voci) { $b += $x.Byte }; [pscustomobject]@{ Chiave = $K; Byte = $b; Voci = @($Voci) } }
    $g = @(
        (& $gr 'file' @((& $v 'Video' 96 213), (& $v 'Immagini' 47 11860), (& $v 'Download' 31 418), (& $v 'Documenti' 29 4302), (& $v 'Desktop' 9 86)))
        (& $gr 'prog' @((& $v 'Adobe' 34 9120), (& $v 'Google' 21 30411), (& $v 'Microsoft' 18 41022), (& $v 'App dello Store' 12 8800), (& $v 'Un programma con un nome davvero molto lungo, piu'' lungo della riga che lo contiene' 9 12), (& $v 'Spotify' 7 300), (& $v 'Discord' 5 900), (& $v 'VLC' 4 80), (& $v 'Zoom' 3 70), (& $v 'Steam' 2 60), (& $v 'Altro' 1 10)))
        (& $gr 'win' @((& $v 'File di Windows' 31 160000), (& $v 'Memoria su disco (pagefile.sys)' 9), (& $v 'Ibernazione (hiberfil.sys)' 6.4), (& $v 'Punti di ripristino' 5.6)))
        (& $gr 'pul' @((& $v 'Cestino (tutti i dischi)' 2.1 0 'clean_trash'), (& $v 'Cache degli strumenti di sviluppo' 1.8 0 'clean_devcache'), (& $v 'Temp utente corrente' 1.2 0 'clean_temp_user')))
        (& $gr 'altro' @((& $v 'Spazio non leggibile' 6.1), (& $v 'C:\xampp' 2.1 8000)))
    )
    $us = [long]0; foreach ($x in $g) { $us += $x.Byte }
    return [pscustomobject]@{
        Data = (Get-Date).AddDays(-9).ToString('s'); Totale = 476GB; Usati = $us; Parziale = $false; Gruppi = $g
        Grandi = @(
            [pscustomobject]@{ Percorso = (Join-Path $env:USERPROFILE 'Videos\vacanze_montaggio.mp4'); Byte = [long]18.4GB; Modificato = (Get-Date).AddDays(-250).ToString('s') }
            [pscustomobject]@{ Percorso = (Join-Path $env:USERPROFILE 'Downloads\backup_telefono.zip'); Byte = [long]12.7GB; Modificato = (Get-Date).AddDays(-400).ToString('s') }
            [pscustomobject]@{ Percorso = (Join-Path $env:USERPROFILE 'Downloads\una\cartella\molto\profonda\con\tanti\livelli\uno\dentro\l''altro\immagine_disco.iso'); Byte = [long]6.1GB; Modificato = (Get-Date).AddDays(-3).ToString('s') })
    }
}

function Get-AnalisiEsempio {
    $a = { param($T, $X, $N = $false) [pscustomobject]@{ Tipo = $T; Testo = $X; Nuovo = $N } }
    $c = { param($N, $V, $B = $true) [pscustomobject]@{ Nome = $N; Valore = $V; Bene = $B } }
    return @{
        Rapida = $false; Risolti = 1
        Confronto = [pscustomobject]@{ Giorni = 9; Delta = [long](-6.2GB); Avvisi = 2 }
        Avvisi = @(
            (& $a 'spazio' 'Il disco C: e'' occupato all''84%: conviene fare spazio prima che si riempia.')
            (& $a 'aggiornamenti' '4 aggiornamenti di Windows in sospeso.')
            (& $a 'avvio' '14 programmi in avvio automatico: e'' la causa piu'' comune di boot lento.' $true)
            (& $a 'riavvio' 'Riavvio in sospeso: completalo prima di altre manutenzioni.'))
        Controlli = @(
            (& $c 'Versione di Windows' 'Windows 11 25H2'), (& $c 'Spazio su C:' '78,00 GB liberi (84% occupato)' $false), (& $c 'Memoria' '9,10 GB di 15,70 GB in uso (58%)'),
            (& $c 'Processore' 'nessun programma lo blocca'), (& $c 'Disco NVMe INTEL SSDPEKNW010T8' 'regolare, usura 6%'), (& $c 'Servizi' 'regolari'), (& $c 'Antivirus' 'attivo'),
            (& $c 'Firewall' 'attivo'), (& $c 'Batteria' 'salute 91%'), (& $c 'Internet' 'funziona'), (& $c 'Aggiornamenti' '4 in sospeso' $false), (& $c 'Programmi all''avvio' '14 attivi, 5 spenti' $false),
            (& $c 'Punti di ripristino' '2 disponibili'), (& $c 'Driver' 'nessun problema'), (& $c 'Backup' 'documenti su OneDrive'), (& $c 'Errori del disco' 'nessuno negli ultimi 30 giorni'), (& $c 'Riavvio in sospeso' "si'" $false))
    }
}

# Due minuti di letture, con un programma che cresce a meta'.
function Get-StoriaEsempio {
    param([ValidateSet('memoria','tranquillo','rete')][string]$Caso = 'memoria')
    $storia = @(); $ora = Get-Date
    for ($i = 60; $i -ge 0; $i--) {
        $q = [math]::Max(0.0, [math]::Min(1.0, (42 - $i) / 14.0)); if ($Caso -eq 'tranquillo') { $q = 0 }
        $onda = [math]::Sin($i * 1.7) * 0.5 + [math]::Sin($i * 0.6) * 0.5
        $storia += @{
            Ora = $ora.AddSeconds(-2 * $i); RamTotale = [double]16GB; Swap = [long]$(if ($Caso -eq 'memoria') { 1.6GB } else { 0 })
            Cpu = 10 + 3 * $onda + $(if ($Caso -eq 'memoria') { 14 * $q } else { 6 * $q }); Ram = 52 + $(if ($Caso -eq 'memoria') { 40 * $q } else { 4 * $q })
            Disco = [math]::Max(0, 3 + 2 * $onda + 30 * $q); DiscoByte = 9e7 * $q + 2e5; Gpu = 5 + 2 * $onda
            Giu = 2.4e6 + 1e6 * $onda + $(if ($Caso -eq 'rete') { 8.2e7 * $q } else { 0 }); Su = 4e5 + 1e5 * $onda + 1.1e7 * $q * [int]($Caso -eq 'rete')
            Ping = $(if ($Caso -eq 'rete' -and $q -gt 0.5) { 182 } else { 14 }); Scheda = @{ Tipo = 'Wi-Fi'; Velocita = [long]866e6 }
            Batteria = @{ Carica = 64; Alimentatore = $false; Minuti = 125; Watt = 14.2 }; Programmi = $null; Descrizioni = @{ PannelloTest = 'Programma di prova con un nome piuttosto lungo' }; ConConnessioni = $true
        }
        $storia[-1].RamUsata = $storia[-1].RamTotale * $storia[-1].Ram / 100
    }
    $p = @{}
    foreach ($r in @(@('chrome',23,6.4,5.9GB,2e7,3.2,12), @('MsMpEng',1,1.4,302MB,9e6,0,1), @('ms-teams',9,3.8,2.1GB,5e6,1.1,6), @('Code',14,2.9,1.9GB,9e6,0.7,2), @('OneDrive',1,0.5,160MB,4e7,0,24), @('dwm',1,1.7,302MB,0,2.4,0), @('PannelloTest',1,0.4,452MB,3e6,0.4,4), @('svchost',88,0.3,240MB,1e6,0,3))) {
        $p[$r[0]] = @{ Processo = $r[0]; Istanze = $r[1]; CpuTot = [double]$r[2] * 1400; DiscoTot = [double]$r[4] * 1200 + 1e8; GpuTot = [double]$r[5] * 300; Cpu = [double]$r[2]; Ram = [long]$r[3]; Disco = [double]$r[4]; Gpu = [double]$r[5]; Rete = $r[6]; Id = 1; Ids = @(1) }
    }
    $storia[-1].Programmi = $p
    $storia[-1].Totali = @{ Avvio = (Get-Date).AddHours(-53); InFunzione = 16.5 * 3600; CpuUsato = 62000.0; CpuMedia = 8.8; PiccoMemoria = [double]23.6GB; DiscoByte = [double]249GB; Giu = 3.2e9; Su = 4.1e8 }
    return $storia
}

# Porta la finestra nella situazione indicata e restituisce il foglio.
function New-Scena {
    param([string]$Nome, [string]$Radice, [string]$Tema = 'scuro', [int]$Larghezza = 1240, [int]$Altezza = 800)
    $f = New-FinestraGui -Radice $Radice -LogPath (Join-Path $env:TEMP 'toolbox_esempio.log') -Tema $Tema
    $s = $script:Sync
    $s.Occupazione   = Get-OccupazioneEsempio
    $s.TxtAdmin.Text = 'Amministratore'; $s.IcoAdmin.Text = [string][char]0xE73E
    $s.TxtAdmin.Foreground = New-PennelloGui 'OK'; $s.IcoAdmin.Foreground = New-PennelloGui 'OK'
    $s.UltimaAnalisi = [pscustomobject]@{ Giorni = 9; Liberi = (Get-DiscoOra).Liberi + 6.2GB; Avvisi = 2 }
    $cont = $f.Content
    $f.Content = $null
    $foglio = New-FoglioScena -Finestra $f -Contenuto $cont -Larghezza $Larghezza -Altezza $Altezza
    Select-PresetGui -Nome 'Consigliata'
    Update-FiltroGui
    $due = @('clean_browsercache','clean_wucache','net_renew')
    $esiti = Get-EsitiEsempio
    $tredici = { Set-SelezioneGui -Ids $due -Aggiungi; $s.CodaIds = @(Get-SelezioneGui | ForEach-Object { $_.Id }); $s.Scheda = 'operazioni' }

    switch -Wildcard ($Nome) {
        'scelta'       { & $tredici }
        'corsa'        {
            & $tredici
            $s.Fase = 'corsa'; $s.InCorso = $true; $s.Modo = 'task'; $s.OpCorrente = $s.CodaIds[5]
            foreach ($id in $s.CodaIds[0..4]) { $s.Esiti[$id] = $esiti[$id] }
        }
        'fine'         { & $tredici; $s.Fase = 'fine'; $s.Modo = 'task'; $s.Esiti = $esiti }
        'errori'       {
            & $tredici; $s.Fase = 'fine'; $s.Modo = 'task'; $s.Esiti = $esiti
            $s.Esiti['net_renew'] = New-EsitoEsempio -Secondi 25 -Esito 'FALLITO' -Errori @('Il router non ha risposto entro il tempo previsto: controlla il cavo o il Wi-Fi e riprova.')
            $s.Esiti['clean_wucache'] = New-EsitoEsempio -MB 1200 -Secondi 41 -Esito 'PARZIALE' -Errori @("Accesso a 'C:\Windows\SoftwareDistribution\Download\prova' negato") -Note @('Arresto dei servizi di aggiornamento...', 'Ripristino dello stato dei servizi...')
            $s.Aperti['op:clean_wucache'] = $true
        }
        'simulazione'  {
            & $tredici; $s.ChkSimula.IsChecked = $true; $s.Fase = 'fine'; $s.Modo = 'task'; $s.CorsaSimulata = $true; $s.Esiti = $esiti
            foreach ($id in $s.CodaIds) { $s.Misure[$id] = $esiti[$id] }
            $s.Aperti['op:clean_temp_user'] = $true
        }
        'analisi'      { $s.Analisi = Get-AnalisiEsempio; $s.Scheda = 'analisi' }
        'analisi-corsa' { $s.InCorso = $true; $s.Modo = 'analisi'; $s.Sezione = 'Salute dischi (SMART)'; $s.Scheda = 'analisi' }
        'diagnosi'     {
            $s.Scheda = 'analisi'; Set-SelezioneGui -Ids @('net_flushdns','net_arpcache','net_renew','net_registerdns')
            $s.Diagnosi = @{ Tipo = 'rete'; Conclusione = 'Problema di DNS.'; Proposte = @('Svuota cache DNS','Svuota cache ARP','Rinnova indirizzo IP (release + renew)','Registrazione DNS'); Passi = @(
                [pscustomobject]@{ Esito = 'ok'; Testo = 'Collegato alla rete (Wi-Fi)'; Consiglio = '' }, [pscustomobject]@{ Esito = 'ok'; Testo = 'Internet raggiungibile'; Consiglio = '' }
                [pscustomobject]@{ Esito = 'ko'; Testo = 'La risoluzione dei nomi (DNS) non funziona'; Consiglio = 'Internet c''e'', ma i nomi dei siti non vengono tradotti in indirizzi. Svuotare la cache DNS spesso risolve.' }) }
        }
        'spazio*'      { $s.Scheda = 'spazio'; if ($Nome -eq 'spazio-aperto') { foreach ($k in @('file','prog','win','pul','altro')) { $s.Aperti['sp:' + $k] = $true } } }
        'testo'        {
            $s.Scheda = 'testo'
            Add-SegmentoGui ''; Add-SegmentoGui ('  ' + '=' * 76) 'Cyan'; Add-SegmentoGui '   RIEPILOGO' 'Cyan'; Add-SegmentoGui ('  ' + '=' * 76) 'Cyan'
            foreach ($t in @(Get-AllTask | Select-Object -First 12)) { Add-SegmentoGui ('   {0,-44}' -f $t.Nome) 'Gray' $false; Add-SegmentoGui 'OK       ' 'Green' $false; Add-SegmentoGui '     312 MB' }
        }
        'monitor*'     {
            $s.Monitor = $true
            # Registratore acceso da sei ore, con una pausa di un'ora a meta'.
            if ($Nome -eq 'monitor-registro') {
                $s.Registratore = @{ Acceso = $true; Spostato = $false; Admin = $true }; $s.RegLetto = Get-Date
                $s.RegPunti = New-Object System.Collections.ArrayList
                $inizio = (Get-Date).AddHours(-6)
                for ($k = 0; $k -lt 715; $k++) {
                    if ($k -ge 300 -and $k -lt 420) { continue }
                    $cpu = 8 + 6 * [math]::Sin($k / 9.0) + $(if (($k % 97) -lt 6) { 55 } else { 0 })
                    [void]$s.RegPunti.Add(@{ Ora = $inizio.AddSeconds(30 * $k); Cpu = $cpu; Ram = 55 + 10 * [math]::Sin($k / 80.0); Disco = ($k * 13) % 30; Giu = 2e5 * (($k * 7) % 11); Su = 4e4 * (($k * 5) % 7); Gpu = 3.0; Registrato = $true })
                }
            }
            New-CentroMonitor
            $caso = switch ($Nome) { 'monitor' { 'memoria' } 'monitor-rete' { 'rete' } default { 'tranquillo' } }
            $letture = @(Get-StoriaEsempio -Caso $caso)
            # Programma aperto da tempo: prima dei due minuti fitti, venti radi.
            if ($Nome -eq 'monitor-lungo') { for ($k = 75; $k -ge 1; $k--) { $v = $letture[($k * 7) % 50].Clone(); $v.Ora = $letture[0].Ora.AddSeconds(-15 * $k); [void]$s.MonStoria.Add($v) } }
            foreach ($x in $letture) { [void]$s.MonStoria.Add($x) }
            if ($Nome -eq 'monitor-disco') { $s.MonRisorsa = 'Disco'; $s.MonScelta = $true }
            $s.StatoSistema = @{ Ora = Get-Date; SaluteBatteria = 91; Voci = @(
                [pscustomobject]@{ Nome = 'Disco NVMe INTEL SSDPEKNW010T8'; Valore = '41 gradi'; Frase = 'Temperatura normale, nessun errore.'; Bene = $true }, [pscustomobject]@{ Nome = 'Antivirus'; Valore = 'attivo'; Frase = ''; Bene = $true }
                [pscustomobject]@{ Nome = 'Riavvio in sospeso'; Valore = "si'"; Frase = 'Un aggiornamento aspetta il riavvio per completarsi.'; Bene = $false }) }
        }
    }
    Update-StatoGui
    Update-FoglioScena $foglio
    if ($Nome -like 'monitor*') { Update-CentroMonitor; Update-LatoMonitor; Update-FoglioScena $foglio; Update-CentroMonitor; Update-FoglioScena $foglio }
    if ($Nome -like 'conferma*') {
        $r = @(Get-AllTask | Where-Object { $_.Livello -ne 'Sicuro' } | Select-Object -First $(if ($Nome -eq 'conferma') { 2 } else { 20 }) | ForEach-Object { @{ Nome = $_.Nome; Frase = $_.Descrizione } })
        $d = ConvertFrom-XamlGui (New-DialogoGui -Titolo ('{0} operazioni hanno un impatto sul sistema' -f $r.Count) -Testo 'Non hai chiesto un punto di ripristino: per queste operazioni e'' consigliato.' -Voci $r `
                -Pulsanti @(@{ Testo = 'Annulla'; Valore = 'no' }, @{ Testo = 'Crea il punto ed esegui'; Valore = 'punto' }, @{ Testo = 'Esegui'; Valore = 'si'; Primario = $true }))
        $cont.Opacity = 0.45
        $foglio.Child = $null
        $g = New-Object System.Windows.Controls.Grid
        [void]$g.Children.Add($cont)
        $d.Width = 560; $d.MaxHeight = $Altezza - 80; $d.VerticalAlignment = 'Center'
        [void]$g.Children.Add($d)
        $foglio.Child = $g
        Update-FoglioScena $foglio
    }
    return $foglio
}

# Testi che non ci stanno: senza a capo e senza puntini di sospensione,
# un testo piu' largo del suo posto viene tagliato.
function Get-TestiTagliati {
    param($Radice)
    $da = New-Object System.Collections.Stack; $da.Push($Radice)
    while ($da.Count -gt 0) {
        $e = $da.Pop()
        if ($e -is [System.Windows.UIElement] -and ($e.Visibility -ne 'Visible' -or $e.RenderSize.Width -eq 0)) { continue }
        if ($e -is [System.Windows.Controls.RichTextBox]) { continue }
        if ($e -is [System.Windows.Controls.TextBlock] -and $e.Text) {
            $slot = [System.Windows.Controls.Primitives.LayoutInformation]::GetLayoutClip($e)
            # Uno scarto di un punto e' solo arrotondamento.
            if ($slot -and $e.TextTrimming -eq 'None' -and ($slot.Bounds.Width -lt $e.ActualWidth - 1.5 -or $slot.Bounds.Height -lt $e.ActualHeight - 1.5)) { 'tagliato: "{0}"' -f $e.Text }
            # Contenuto piu' largo della finestra: esce dal bordo destro.
            $fine = $e.TransformToAncestor($Radice).Transform((New-Object System.Windows.Point($e.ActualWidth, 0))).X
            if ($fine -gt $Radice.ActualWidth + 1) { 'fuori dal bordo: "{0}"' -f $e.Text }
        }
        for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($e); $i++) { $da.Push([System.Windows.Media.VisualTreeHelper]::GetChild($e, $i)) }
    }
}
