# ============================================================
#   Monitor.ps1 - chi sta usando le risorse del PC
#
#   Solo lettura, e nessun disegno: qui ci sono i numeri e le
#   frasi, la finestra li mostra.
#
#   I numeri vengono dai contatori di Windows nella forma "grezza":
#   valori che crescono sempre. Se ne leggono due a distanza di
#   qualche secondo e si fa la differenza. La forma gia' calcolata
#   da Windows darebbe gli stessi numeri, ma ogni lettura si
#   fermerebbe ad aspettare e il monitor peserebbe di piu'.
#   https://learn.microsoft.com/windows/win32/cimwin32prov/performance-counter-classes
#
#   I programmi protetti, antivirus compreso, si leggono solo da
#   qui: Get-Process non vede il loro tempo di processore.
#
#   Gli stessi contatori, letti una volta sola, dicono anche quanto
#   e' stato usato da quando il PC e' acceso: Windows li tiene da
#   solo, senza che questo programma debba essere stato aperto.
# ============================================================

Set-StrictMode -Version 1.0

# ------------------------------------------------------------
#   Totali dall'accensione
#   GetSystemTimes: processore usato e a riposo, sommato su tutti.
#   QueryUnbiasedInterruptTime: tempo in funzione, senza contare
#   sospensione e ibernazione.
#   GetPerformanceInfo: CommitPeak e' la memoria piu' alta chiesta
#   dai programmi dall'ultimo riavvio.
#   https://learn.microsoft.com/windows/win32/api/psapi/ns-psapi-performance_information
# ------------------------------------------------------------
$script:CodiceSistema = @'
using System;
using System.Runtime.InteropServices;
namespace ToolboxNativo {
public static class Sistema {
    [StructLayout(LayoutKind.Sequential)]
    struct Info {
        public uint cb;
        public UIntPtr CommitTotal, CommitLimit, CommitPeak, PhysicalTotal, PhysicalAvailable, SystemCache, KernelTotal, KernelPaged, KernelNonpaged, PageSize;
        public uint Handle, Processi, Fili;
    }
    [DllImport("kernel32.dll")] static extern bool QueryUnbiasedInterruptTime(out ulong t);
    [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long riposo, out long sistema, out long utente);
    [DllImport("kernel32.dll")] static extern bool K32GetPerformanceInfo(out Info i, uint cb);

    // Secondi in cui il PC e' stato davvero in funzione.
    public static double InFunzione() { ulong t; return QueryUnbiasedInterruptTime(out t) ? t / 1e7 : 0; }
    // Secondi di processore usati, sommati su tutti i processori.
    public static double Usati() { long r, s, u; return GetSystemTimes(out r, out s, out u) ? Math.Max(0, (s + u - r) / 1e7) : 0; }
    public static double PiccoMemoria() {
        Info i = new Info(); i.cb = (uint)Marshal.SizeOf(typeof(Info));
        return K32GetPerformanceInfo(out i, i.cb) ? (double)i.CommitPeak.ToUInt64() * i.PageSize.ToUInt64() : 0;
    }
}
}
'@

# ------------------------------------------------------------
#   I programmi che si incontrano piu' spesso, spiegati.
#   nome del processo | nome | che cos'e' | spiegazione | cosa fare
# ------------------------------------------------------------
$script:ProgrammiNoti = @{}
foreach ($riga in @(
    'chrome|Google Chrome|Browser|Ogni scheda e ogni estensione e'' un processo a parte, per questo sono tanti.|Chiudi le schede che non usi, oppure attiva il risparmio di memoria nelle impostazioni di Chrome.'
    'msedge|Microsoft Edge|Browser|Ogni scheda e ogni estensione e'' un processo a parte, per questo sono tanti.|Chiudi le schede che non usi. Edge ha anche le "schede in sospensione", nelle impostazioni.'
    'firefox|Firefox|Browser|Le schede sono divise fra piu'' processi.|Chiudi le schede che non usi.'
    'brave|Brave|Browser|Ogni scheda e'' un processo a parte.|Chiudi le schede che non usi.'
    'opera|Opera|Browser|Ogni scheda e'' un processo a parte.|Chiudi le schede che non usi.'
    'msedgewebview2|Pagine web dentro le app|Componente di Windows|Molte app (Teams, Outlook, Widget) mostrano pagine web con questo componente.|Chiudi le app che non ti servono: si chiude insieme a loro.'
    'MsMpEng|Protezione di Windows|Antivirus di Windows|Probabilmente sta controllando dei file. E'' normale.|Lascialo finire: di solito bastano pochi minuti. Non va chiuso.'
    'NisSrv|Protezione della rete|Antivirus di Windows|Controlla il traffico di rete.|Non va chiuso.'
    'ms-teams|Microsoft Teams|Chiamate e messaggi|Resta attivo in sottofondo anche con la finestra chiusa.|Se non ti serve, esci dall''icona vicino all''orologio.'
    'Teams|Microsoft Teams|Chiamate e messaggi|Resta attivo in sottofondo anche con la finestra chiusa.|Se non ti serve, esci dall''icona vicino all''orologio.'
    'OneDrive|OneDrive|Copia dei file su Internet|Se lavora molto, sta sincronizzando dei file.|Per sospenderlo: clic sull''icona della nuvola vicino all''orologio, poi la rotella, poi Sospendi sincronizzazione.'
    'Dropbox|Dropbox|Copia dei file su Internet|Se lavora molto, sta sincronizzando dei file.|Puoi sospendere la sincronizzazione dalla sua icona vicino all''orologio.'
    'GoogleDriveFS|Google Drive|Copia dei file su Internet|Se lavora molto, sta sincronizzando dei file.|Puoi sospendere la sincronizzazione dalla sua icona vicino all''orologio.'
    'SearchIndexer|Ricerca di Windows|Indice dei file|Aggiorna l''elenco che rende veloce la ricerca, e rallenta da sola quando usi il PC.|Non serve fare niente.'
    'SearchHost|Ricerca di Windows|Finestra di ricerca|E'' il riquadro di ricerca della barra delle applicazioni.|Non serve fare niente.'
    'dwm|Finestre di Windows|Disegna tutto cio'' che vedi|Fa parte di Windows ed e'' sempre attivo.|Non va chiuso.'
    'explorer|Esplora risorse|Desktop e cartelle|Mostra desktop, barra delle applicazioni e cartelle.|Se resta bloccato, riavvialo da Gestione attivita''.'
    'System|Sistema e driver|Parte di Windows|Comprende i driver: se lavora molto, la causa puo'' essere un disco o una scheda di rete.|Se resta alto a lungo, aggiorna i driver e riavvia.'
    'Registry|Registro di sistema|Parte di Windows|Tiene in memoria le impostazioni di Windows.|Non serve fare niente.'
    'Memory Compression|Memoria compressa|Parte di Windows|Windows comprime i dati poco usati invece di spostarli sul disco: fa risparmiare memoria.|Non serve fare niente.'
    'svchost|Servizi di Windows|Parte di Windows|Tanti servizi diversi con lo stesso nome: rete, audio, stampanti, aggiornamenti.|Se resta alto a lungo, riavvia il PC.'
    'TiWorker|Installazione aggiornamenti|Windows Update|Sta preparando o installando degli aggiornamenti di Windows.|Lascialo finire e non spegnere il PC.'
    'TrustedInstaller|Installazione aggiornamenti|Windows Update|Sta installando componenti di Windows.|Lascialo finire e non spegnere il PC.'
    'MoUsoCoreWorker|Windows Update|Aggiornamenti|Cerca e scarica gli aggiornamenti.|Lascialo finire.'
    'WmiPrvSE|Informazioni di sistema|Parte di Windows|Risponde ai programmi che leggono lo stato del PC. Una parte e'' dovuta a questo monitor.|Chiudendo il monitor torna a riposo.'
    'powershell|PowerShell|Riga di comando|Se e'' l''unico aperto, e'' System Toolbox stesso.|Non serve fare niente.'
    'audiodg|Audio di Windows|Parte di Windows|Elabora il suono.|Se resta alto, disattiva gli effetti audio nelle impostazioni del suono.'
    'spotify|Spotify|Musica|Scarica i brani mentre li ascolti.|Chiudilo quando non ascolti musica.'
    'Discord|Discord|Chiamate e messaggi|Resta attivo in sottofondo anche con la finestra chiusa.|Se non ti serve, esci dall''icona vicino all''orologio.'
    'WhatsApp|WhatsApp|Messaggi|Resta attivo in sottofondo.|Se non ti serve, chiudilo.'
    'Telegram|Telegram|Messaggi|Resta attivo in sottofondo.|Se non ti serve, esci dall''icona vicino all''orologio.'
    'steam|Steam|Negozio e libreria di giochi|Puo'' scaricare aggiornamenti dei giochi in sottofondo.|Controlla la pagina Download di Steam.'
    'steamwebhelper|Steam|Negozio e libreria di giochi|Mostra le pagine del negozio.|Chiudi la finestra di Steam se non ti serve.'
    'Code|Visual Studio Code|Editor di codice|Le estensioni girano in processi separati.|Chiudi le finestre con progetti che non stai usando.'
    'vmmemWSL|Linux dentro Windows (WSL)|Macchina virtuale|E'' la memoria usata da Linux.|Se non ti serve, chiudilo con il comando: wsl --shutdown'
    'vmmem|Macchina virtuale|Linux, Docker o simili|E'' la memoria usata dalla macchina virtuale.|Chiudi il programma che la usa.'
    'OUTLOOK|Outlook|Posta|Con caselle grandi legge e scrive molto all''avvio.|Se resta alto a lungo, chiudilo e riaprilo.'
    'olk|Outlook|Posta|La nuova versione di Outlook.|Se resta alto a lungo, chiudilo e riaprilo.'
    'EXCEL|Excel|Fogli di calcolo|I fogli con molte formule impegnano il processore.|Salva e chiudi i fogli che non usi.'
    'WINWORD|Word|Documenti||Salva e chiudi i documenti che non usi.'
    'POWERPNT|PowerPoint|Presentazioni||Salva e chiudi le presentazioni che non usi.'
)) {
    $c = $riga -split '\|'
    $script:ProgrammiNoti[$c[0]] = [pscustomobject]@{ Nome = $c[1]; Breve = $c[2]; Spiega = $c[3]; Aiuto = $c[4] }
}

function Get-ProgrammaNoto {
    param([string]$Processo, [string]$Descrizione = '')
    if ($script:ProgrammiNoti.ContainsKey($Processo)) { return $script:ProgrammiNoti[$Processo] }
    $nome = $(if ($Descrizione) { $Descrizione } else { $Processo })
    return [pscustomobject]@{
        Nome   = $nome
        Breve  = 'Programma'
        Spiega = 'Non e'' fra i programmi che so spiegare.'
        Aiuto  = 'Se non lo stai usando, chiudilo dalla sua finestra. Se non sai cos''e'', cerca il nome prima di toccarlo.'
    }
}

# ------------------------------------------------------------
#   Dalle due letture ai consumi
#   Le istanze dello stesso programma (chrome, chrome#1, ...) si
#   sommano: e' cosi' che una persona lo intende.
# ------------------------------------------------------------
function Get-ConsumiProgrammi {
    param([hashtable]$Prima, [hashtable]$Dopo, [int]$Processori = 1)
    $g = @{}; $inattivo = $null
    foreach ($id in $Dopo.Keys) {
        $d = $Dopo[$id]
        $cpu = 0.0; $io = 0.0; $confronto = $false
        $p = $Prima[$id]
        # Windows riusa i numeri dei processi: conta solo se e' lo stesso.
        if ($p -and $p.Nome -eq $d.Nome -and $d.Ora -gt $p.Ora) {
            $confronto = $true
            $dt  = [double]($d.Ora - $p.Ora)
            $cpu = [math]::Max(0.0, ($d.Cpu - $p.Cpu) / $dt / $Processori * 100)
            $io  = [math]::Max(0.0, ($d.Io - $p.Io) / ($dt / 1e7))
        }
        # Il processo 0 e' il tempo in cui il processore non fa niente.
        if ($d.Id -eq 0) { if ($confronto) { $inattivo = $cpu }; continue }
        if (-not $g.ContainsKey($d.Nome)) { $g[$d.Nome] = @{ Processo = $d.Nome; Istanze = 0; Cpu = 0.0; Ram = [long]0; Disco = 0.0; Gpu = 0.0; Rete = 0; Id = $d.Id; Ids = @(); CpuTot = 0.0; DiscoTot = 0.0; GpuTot = 0.0 } }
        $x = $g[$d.Nome]
        # I contatori partono da zero quando parte il processo: il loro
        # valore e' gia' il totale da allora.
        $x.CpuTot += $d.Cpu / 1e7; $x.DiscoTot += $d.Io
        $x.Istanze++; $x.Cpu += $cpu; $x.Ram += $d.Ram; $x.Disco += $io; $x.Ids += $d.Id
    }
    $uso = $null
    if ($null -ne $inattivo) { $uso = [math]::Max(0.0, [math]::Min(100.0, 100 - $inattivo)) }
    return @{ Cpu = $uso; Programmi = $g }
}

# ------------------------------------------------------------
#   Scheda grafica: ogni motore (3D, video, copia) ha un contatore
#   per programma. Come Gestione attivita', l'uso totale e' quello
#   del motore piu' impegnato.
# ------------------------------------------------------------
function Get-ConsumiGrafica {
    param([hashtable]$Prima, [hashtable]$Dopo)
    $motori = @{}; $perId = @{}; $totPerId = @{}
    foreach ($n in $Dopo.Keys) {
        $p = $Prima[$n]; $d = $Dopo[$n]
        if ($n -match '^pid_(\d+)_' -and ($d.Tempo / 1e7) -gt [double]$totPerId[[int]$matches[1]]) { $totPerId[[int]$matches[1]] = $d.Tempo / 1e7 }
        if (-not $p -or $d.Ora -le $p.Ora) { continue }
        $pct = ($d.Tempo - $p.Tempo) / [double]($d.Ora - $p.Ora) * 100
        if ($pct -le 0 -or $n -notmatch '^pid_(\d+)_(.+)$') { continue }
        $id = [int]$matches[1]; $motore = $matches[2]
        $motori[$motore] = [double]$motori[$motore] + $pct
        if ($pct -gt [double]$perId[$id]) { $perId[$id] = $pct }
    }
    $tot = 0.0
    foreach ($v in $motori.Values) { if ($v -gt $tot) { $tot = $v } }
    return @{ Totale = [math]::Min(100.0, $tot); PerId = $perId; TotPerId = $totPerId }
}

# ------------------------------------------------------------
#   Una lettura completa. $Stato conserva la lettura precedente.
# ------------------------------------------------------------
function New-StatoMonitor {
    if (-not ('ToolboxNativo.Sistema' -as [type])) { Add-Type -TypeDefinition $script:CodiceSistema -ErrorAction Stop }
    return @{ Sessione = (New-CimSession); Processi = @{}; Grafica = @{}; Dischi = @{}; Rete = $null; Giro = 0
              Ping = $null; PingPersi = 0; Processori = [Environment]::ProcessorCount; Descrizioni = @{}; Connessioni = @{} }
}

function Read-Monitor {
    param([Parameter(Mandatory=$true)][hashtable]$Stato, [switch]$ConConnessioni, [switch]$SenzaPing)
    $cim = @{ CimSession = $Stato.Sessione; ErrorAction = 'SilentlyContinue' }
    $Stato.Giro++

    # --- programmi, processore, dati letti e scritti ---
    $ora = @{}
    foreach ($r in (Get-CimInstance @cim -Query 'SELECT Name,IDProcess,PercentProcessorTime,WorkingSetPrivate,IODataBytesPersec,Timestamp_Sys100NS FROM Win32_PerfRawData_PerfProc_Process')) {
        if ($r.Name -eq '_Total') { continue }
        $ora[[int]$r.IDProcess] = @{
            Nome = ($r.Name -replace '#\d+$', ''); Id = [int]$r.IDProcess
            Cpu = [double]$r.PercentProcessorTime; Ram = [long]$r.WorkingSetPrivate
            Io = [double]$r.IODataBytesPersec; Ora = [double]$r.Timestamp_Sys100NS
        }
    }
    $c = Get-ConsumiProgrammi -Prima $Stato.Processi -Dopo $ora -Processori $Stato.Processori
    $Stato.Processi = $ora

    # --- scheda grafica (assente su alcune macchine virtuali) ---
    $g2 = @{}
    foreach ($r in (Get-CimInstance @cim -Query 'SELECT Name,RunningTime,Timestamp_Sys100NS FROM Win32_PerfRawData_GPUPerformanceCounters_GPUEngine')) {
        $g2[[string]$r.Name] = @{ Tempo = [double]$r.RunningTime; Ora = [double]$r.Timestamp_Sys100NS }
    }
    $gpu = $null
    if ($g2.Count -gt 0) {
        $v = Get-ConsumiGrafica -Prima $Stato.Grafica -Dopo $g2
        $gpu = $v.Totale
        foreach ($x in $c.Programmi.Values) { foreach ($i in $x.Ids) { $x.Gpu += [double]$v.PerId[$i]; $x.GpuTot += [double]$v.TotPerId[$i] } }
    }
    $Stato.Grafica = $g2

    # --- dischi: il piu' impegnato, e i byte di tutti ---
    $disco = 0.0; $byte = 0.0; $d2 = @{}; $byteTot = 0.0
    foreach ($r in (Get-CimInstance @cim -Query "SELECT Name,PercentIdleTime,PercentIdleTime_Base,DiskBytesPersec,Timestamp_Sys100NS FROM Win32_PerfRawData_PerfDisk_PhysicalDisk WHERE Name<>'_Total'")) {
        $n = [string]$r.Name
        $d2[$n] = @{ Fermo = [double]$r.PercentIdleTime; Base = [double]$r.PercentIdleTime_Base; Byte = [double]$r.DiskBytesPersec; Ora = [double]$r.Timestamp_Sys100NS }
        $byteTot += $d2[$n].Byte
        $p = $Stato.Dischi[$n]
        if ($p -and $d2[$n].Base -gt $p.Base) {
            $attivo = 100 - ($d2[$n].Fermo - $p.Fermo) / ($d2[$n].Base - $p.Base) * 100
            $disco = [math]::Max($disco, [math]::Max(0.0, [math]::Min(100.0, $attivo)))
            $byte += [math]::Max(0.0, ($d2[$n].Byte - $p.Byte) / (($d2[$n].Ora - $p.Ora) / 1e7))
        }
    }
    $Stato.Dischi = $d2

    # --- memoria ---
    $os = Get-CimInstance @cim -Query 'SELECT TotalVisibleMemorySize,FreePhysicalMemory,LastBootUpTime FROM Win32_OperatingSystem' | Select-Object -First 1
    $pf = Get-CimInstance @cim -Query 'SELECT CurrentUsage FROM Win32_PageFileUsage' | Select-Object -First 1
    $tot = [long]$os.TotalVisibleMemorySize * 1KB
    $usata = $tot - [long]$os.FreePhysicalMemory * 1KB

    # --- rete: la scheda che porta a Internet ---
    $giu = 0.0; $su = 0.0; $scheda = $null
    foreach ($n in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($n.OperationalStatus -ne 'Up' -or $n.NetworkInterfaceType -in @('Loopback','Tunnel')) { continue }
        if (@($n.GetIPProperties().GatewayAddresses).Count -eq 0) { continue }
        $s = $n.GetIPStatistics()
        $scheda = @{ Id = $n.Id; Tipo = $(if ($n.NetworkInterfaceType -eq 'Wireless80211') { 'Wi-Fi' } else { 'Cavo di rete' })
                     Velocita = [long]$n.Speed; Giu = [double]$s.BytesReceived; Su = [double]$s.BytesSent; Ora = [DateTime]::UtcNow.Ticks }
        break
    }
    if ($scheda -and $Stato.Rete -and $Stato.Rete.Id -eq $scheda.Id -and $scheda.Ora -gt $Stato.Rete.Ora) {
        $sec = ($scheda.Ora - $Stato.Rete.Ora) / 1e7
        $giu = [math]::Max(0.0, ($scheda.Giu - $Stato.Rete.Giu) * 8 / $sec)
        $su  = [math]::Max(0.0, ($scheda.Su  - $Stato.Rete.Su)  * 8 / $sec)
    }
    $Stato.Rete = $scheda
    # Quanto ci mette a rispondere Internet: una richiesta ogni cinque letture.
    # Il registratore non la fa: niente traffico in sottofondo.
    if (-not $SenzaPing -and (($Stato.Giro % 5) -eq 1 -or $Stato.PingPersi -eq 1)) {
        $nuovo = $null
        if ($scheda) {
            $ping = New-Object System.Net.NetworkInformation.Ping
            try { $e = $ping.Send('1.1.1.1', 900); if ($e.Status -eq 'Success') { $nuovo = [int]$e.RoundtripTime } } catch { } finally { $ping.Dispose() }
        }
        # Una richiesta persa capita: si dice "non risponde" solo dopo due.
        if ($null -ne $nuovo) { $Stato.Ping = $nuovo; $Stato.PingPersi = 0 }
        elseif (++$Stato.PingPersi -ge 2 -or -not $scheda) { $Stato.Ping = $null }
    }

    # --- connessioni aperte: costa, si legge solo quando si guarda la rete ---
    if ($ConConnessioni) {
        $Stato.Connessioni = @{}
        foreach ($k in (Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue)) {
            if ($k.RemoteAddress -in @('127.0.0.1','::1')) { continue }
            $i = [int]$k.OwningProcess
            $Stato.Connessioni[$i] = [int]$Stato.Connessioni[$i] + 1
        }
        foreach ($x in $c.Programmi.Values) { foreach ($i in $x.Ids) { $x.Rete += [int]$Stato.Connessioni[$i] } }
    }

    # --- batteria ---
    $batteria = $null
    $b = Get-CimInstance @cim -Query 'SELECT EstimatedChargeRemaining,EstimatedRunTime,BatteryStatus FROM Win32_Battery' | Select-Object -First 1
    if ($b) {
        $w = Get-CimInstance @cim -Namespace 'root/wmi' -ClassName BatteryStatus | Select-Object -First 1
        $piena = Get-CimInstance @cim -Namespace 'root/wmi' -ClassName BatteryFullChargedCapacity | Select-Object -First 1
        $rete = $(if ($w) { [bool]$w.PowerOnline } else { $b.BatteryStatus -ne 1 })
        $minuti = $null
        # 71582788 e' il valore con cui Windows dice "non lo so".
        if (-not $rete -and $b.EstimatedRunTime -gt 0 -and $b.EstimatedRunTime -lt 6000) { $minuti = [int]$b.EstimatedRunTime }
        $watt = $null
        if ($w) { $watt = $(if ($rete) { $w.ChargeRate } else { $w.DischargeRate }) / 1000.0 }
        if ($rete -and $w -and $piena -and $w.ChargeRate -gt 500 -and $piena.FullChargedCapacity -gt $w.RemainingCapacity) {
            $minuti = [int](($piena.FullChargedCapacity - $w.RemainingCapacity) / $w.ChargeRate * 60)
        }
        $batteria = @{ Carica = [int]$b.EstimatedChargeRemaining; Alimentatore = $rete; Minuti = $minuti; Watt = $watt }
    }

    $funz = [ToolboxNativo.Sistema]::InFunzione(); $usati = [ToolboxNativo.Sistema]::Usati()
    $totali = @{
        Avvio = $os.LastBootUpTime; InFunzione = $funz; CpuUsato = $usati
        CpuMedia = $(if ($funz -gt 0) { [math]::Min(100.0, $usati / $funz / $Stato.Processori * 100) } else { $null })
        PiccoMemoria = [ToolboxNativo.Sistema]::PiccoMemoria(); DiscoByte = $byteTot
        Giu = $(if ($scheda) { $scheda.Giu } else { 0.0 }); Su = $(if ($scheda) { $scheda.Su } else { 0.0 })
    }
    return @{
        Totali = $totali
        Ora = Get-Date; Cpu = $c.Cpu; Ram = $(if ($tot) { $usata / $tot * 100 } else { 0 }); RamUsata = $usata; RamTotale = $tot
        Swap = $(if ($pf) { [long]$pf.CurrentUsage * 1MB } else { [long]0 })
        Disco = $disco; DiscoByte = $byte; Giu = $giu; Su = $su; Ping = $Stato.Ping; Gpu = $gpu
        Scheda = $(if ($scheda) { @{ Tipo = $scheda.Tipo; Velocita = $scheda.Velocita } } else { $null })
        Batteria = $batteria; Programmi = $c.Programmi; ConConnessioni = [bool]$ConConnessioni
    }
}

# I primi della classifica per una risorsa, con nome e spiegazione.
function Get-ClassificaMonitor {
    param($Campione, [ValidateSet('Cpu','Ram','Disco','Rete','Gpu','CpuTot','DiscoTot','GpuTot')][string]$Risorsa, [int]$Primi = 6, [hashtable]$Descrizioni = @{})
    return @($Campione.Programmi.Values | Where-Object { $_[$Risorsa] -gt 0 } |
             Sort-Object @{ Expression = { [double]$_[$Risorsa] }; Descending = $true } | Select-Object -First $Primi | ForEach-Object {
        $n = Get-ProgrammaNoto -Processo $_.Processo -Descrizione ([string]$Descrizioni[$_.Processo])
        [pscustomobject]@{ Processo = $_.Processo; Istanze = $_.Istanze; Valore = [double]$_[$Risorsa]
                           Nome = $n.Nome; Breve = $n.Breve; Spiega = $n.Spiega; Aiuto = $n.Aiuto }
    })
}

function Format-Parte {
    param([double]$Quota)
    if ($Quota -ge 0.7)  { return 'la maggior parte' }
    if ($Quota -ge 0.45) { return 'circa meta''' }
    if ($Quota -ge 0.3)  { return 'circa un terzo' }
    if ($Quota -ge 0.2)  { return 'circa un quarto' }
    return 'una piccola parte'
}

function Format-Tempo {
    param([int]$Minuti)
    $o = [math]::Floor($Minuti / 60); $m = [int]([math]::Round(($Minuti % 60) / 5) * 5)
    if ($m -eq 60) { $o++; $m = 0 }
    $p = @()
    if ($o -gt 0) { $p += $(if ($o -eq 1) { '1 ora' } else { "$o ore" }) }
    if ($m -gt 0 -or $o -eq 0) { $p += ('{0} minuti' -f [math]::Max(5, $m)) }
    return ($p -join ' e ')
}

# ------------------------------------------------------------
#   Il giudizio: una frase, chi e' la causa, cosa fare.
#   $Storia sono le letture, dalla piu' vecchia alla piu' nuova.
#   Un picco di un istante non e' un problema: processore e disco
#   contano solo se restano al limite per almeno dieci secondi.
# ------------------------------------------------------------
function Get-GiudizioMonitor {
    param($Storia, [hashtable]$Soglie = @{ Cpu = 85; Ram = 90; Disco = 90; Ping = 150 }, [hashtable]$Descrizioni = @{})
    $tutte = @($Storia)
    $u = $tutte[$tutte.Count - 1]
    $dura = {
        param($Campo, $Soglia)
        $da = $null
        for ($i = $tutte.Count - 1; $i -ge 0; $i--) {
            if ($null -eq $tutte[$i][$Campo] -or $tutte[$i][$Campo] -lt $Soglia) { break }
            $da = $tutte[$i].Ora
        }
        if ($null -eq $da) { return 0 }
        return ($u.Ora - $da).TotalSeconds
    }
    $quanto = { param($S) if ($S -lt 55) { 'circa {0} secondi' -f ([math]::Max(10, [math]::Round($S / 10) * 10)) } elseif ($S -lt 100) { 'circa un minuto' } else { 'circa {0} minuti' -f [math]::Round($S / 60) } }
    $primo = { param($R) @(Get-ClassificaMonitor -Campione $u -Risorsa $R -Primi 1 -Descrizioni $Descrizioni)[0] }

    if ($u.Ram -ge $Soglie.Ram) {
        $x = & $primo 'Ram'
        $t = ''
        if ($x) { $t = '{0} ne occupa {1}, {2} del totale. ' -f $x.Nome, (Format-Bytes ([long]$x.Valore)), (Format-Parte ($x.Valore / $u.RamTotale)) }
        if ($u.Swap -gt 500MB) { $t += 'Windows sta gia'' usando il disco al posto della memoria per {0}, per questo il PC puo'' sembrare lento.' -f (Format-Bytes $u.Swap) }
        return [pscustomobject]@{ Risorsa = 'Ram'; Bene = $false; Titolo = ('La memoria e'' quasi piena: {0:N0}%' -f $u.Ram); Testo = $t.Trim(); Aiuto = $(if ($x) { $x.Aiuto } else { '' }) }
    }
    $s = & $dura 'Cpu' $Soglie.Cpu
    if ($s -ge 10) {
        $x = & $primo 'Cpu'
        return [pscustomobject]@{ Risorsa = 'Cpu'; Bene = $false; Titolo = ('Il processore e'' al limite da {0}' -f (& $quanto $s))
            Testo = $(if ($x) { '{0} ne usa il {1:N0}%. {2}' -f $x.Nome, $x.Valore, $x.Spiega } else { '' }); Aiuto = $(if ($x) { $x.Aiuto } else { '' }) }
    }
    $s = & $dura 'Disco' $Soglie.Disco
    if ($s -ge 10) {
        $x = & $primo 'Disco'
        return [pscustomobject]@{ Risorsa = 'Disco'; Bene = $false; Titolo = ('Il disco e'' al limite da {0}' -f (& $quanto $s))
            Testo = $(if ($x) { 'Il programma che legge e scrive di piu'' e'' {0}. {1}' -f $x.Nome, $x.Spiega } else { '' }); Aiuto = $(if ($x) { $x.Aiuto } else { '' }) }
    }
    if ($null -ne $u.Ping -and $u.Ping -ge $Soglie.Ping) {
        $t = 'La rete risponde in {0} millisecondi: i siti si aprono piu'' lentamente. ' -f $u.Ping
        if (($u.Giu + $u.Su) -gt 5e6) { $t += 'In questo momento passano molti dati: {0} in arrivo e {1} in uscita.' -f (Format-Rete $u.Giu), (Format-Rete $u.Su) }
        return [pscustomobject]@{ Risorsa = 'Rete'; Bene = $false; Titolo = 'La connessione e'' lenta'; Testo = $t.Trim()
            Aiuto = 'Controlla se un programma sta scaricando o sincronizzando. Se no, avvicinati al router o riavvialo.' }
    }
    $x = & $primo 'Cpu'
    $t = 'Nessuna risorsa e'' al limite. '
    if ($u.Ram -lt 75) { $t = 'Nessuna risorsa e'' al limite e puoi aprire altri programmi senza rallentamenti. ' }
    if ($x -and $x.Valore -ge 1) { $t += 'Quello che lavora di piu'' adesso e'' {0}, con il {1:N0}% del processore. ' -f $x.Nome, $x.Valore }
    $y = & $primo 'CpuTot'
    if ($y -and $y.Valore -ge 60) { $t += 'Da quando il PC e'' acceso il processore lo ha usato di piu'' {0}: {1}.' -f $y.Nome, (Format-Tempo ([int]($y.Valore / 60))) }
    return [pscustomobject]@{ Risorsa = ''; Bene = $true; Titolo = 'Il PC e'' tranquillo'; Testo = $t.Trim(); Aiuto = '' }
}

function Format-Rete {
    param([double]$Bit)
    if ($Bit -lt 1e6) { return ('{0:N0} kbit/s' -f ($Bit / 1e3)) }
    if ($Bit -lt 1e7) { return ('{0:N1} Mbit/s' -f ($Bit / 1e6)) }
    if ($Bit -lt 1e9) { return ('{0:N0} Mbit/s' -f ($Bit / 1e6)) }
    return ('{0:N1} Gbit/s' -f ($Bit / 1e9))
}

# Da quanto e' acceso il PC, in una frase. Con l'avvio rapido di Windows
# "Arresta" non fa ripartire il conto: lo fa "Riavvia".
function Format-Acceso {
    param($Totali)
    if (-not $Totali -or -not $Totali.Avvio) { return '' }
    $ore = { param($H) if ($H -ge 48) { '{0} giorni' -f [math]::Floor($H / 24) } else { Format-Tempo ([int][math]::Max(5, $H * 60)) } }
    $h = ((Get-Date) - $Totali.Avvio).TotalHours; $f = $Totali.InFunzione / 3600
    $t = 'Il PC e'' acceso da {0}' -f (& $ore $h)
    if ($h - $f -gt 1) { $t += ', di cui {0} in funzione e il resto in sospensione' -f (& $ore $f) }
    return $t + '.'
}

# ------------------------------------------------------------
#   Lo stato del sistema: cambia lentamente, si legge una volta
#   all'apertura del monitor. Ogni voce: nome, valore, frase, va bene.
# ------------------------------------------------------------
function Get-StatoSistema {
    $voci = New-Object System.Collections.ArrayList
    $metti = { param($N, $V, $F, $Ok) [void]$voci.Add([pscustomobject]@{ Nome = $N; Valore = $V; Frase = $F; Bene = [bool]$Ok }) }
    Clear-CimCache

    foreach ($d in @(Get-SysDiskHealth)) {
        $bene = ($d.Salute -eq 'Healthy')
        $val = $(if ($d.Temp) { '{0} gradi' -f $d.Temp } elseif ($bene) { 'regolare' } else { $d.Salute })
        $fr = $(if (-not $bene) { 'Windows segnala un problema: fai subito un backup.' } elseif ($d.Temp -and $d.Temp -ge 70) { 'Troppo caldo: controlla il raffreddamento.' } elseif ($d.Temp) { 'Temperatura normale, nessun errore.' } else { 'Nessun errore segnalato.' })
        & $metti ('Disco {0}' -f $d.Nome) $val $fr ($bene -and -not ($d.Temp -and $d.Temp -ge 70))
    }
    $sec = Get-SysSecurity
    if ($sec.Defender) {
        & $metti 'Antivirus' $(if ($sec.Defender.TempoReale) { 'attivo' } else { 'spento' }) $(if ($sec.Defender.TempoReale) { '' } else { 'La protezione di Windows non e'' attiva. Se usi un altro antivirus e'' normale.' }) $sec.Defender.TempoReale
    }
    $spenti = @($sec.Firewall | Where-Object { -not $_.Attivo })
    if (@($sec.Firewall).Count -gt 0) { & $metti 'Firewall' $(if ($spenti.Count) { 'spento' } else { 'attivo' }) $(if ($spenti.Count) { 'Blocca le connessioni indesiderate: conviene riattivarlo.' } else { '' }) ($spenti.Count -eq 0) }
    $ko = @(Get-SysService | Where-Object { $_.Problema })
    & $metti 'Servizi di Windows' $(if ($ko.Count) { '{0} con problemi' -f $ko.Count } else { 'regolari' }) (($ko | ForEach-Object { $_.Etichetta }) -join ', ') ($ko.Count -eq 0)
    $up = (Get-SysSummary).Uptime
    if ($up) {
        $g = [int][math]::Floor($up.TotalDays); $lim = [int]$script:CFG['uptime_avviso_giorni']
        & $metti 'Acceso da' $(if ($g -lt 1) { 'meno di un giorno' } elseif ($g -eq 1) { '1 giorno' } else { "$g giorni" }) $(if ($g -ge $lim) { 'Conviene un riavvio.' } else { '' }) ($g -lt $lim)
    }
    $rb = (Test-RebootPending).Pending
    & $metti 'Riavvio in sospeso' $(if ($rb) { 'si''' } else { 'no' }) $(if ($rb) { 'Un aggiornamento aspetta il riavvio per completarsi.' } else { '' }) (-not $rb)

    $salute = $null
    $bat = Get-SysBattery
    if ($bat) { $salute = $bat.SalutePct }
    return @{ Voci = $voci.ToArray(); SaluteBatteria = $salute; Ora = Get-Date }
}

# ============================================================
#   REGISTRATORE
#   Windows non conserva una storia delle letture: per un grafico
#   che parta dall'ingresso in Windows serve Registra.ps1, avviato
#   da Utilita' di pianificazione. Parte senza finestre e anche a
#   programma chiuso perche' gira "che l'utente sia connesso o no"
#   (S4U), cosa che richiede i permessi di amministratore.
#   https://learn.microsoft.com/windows/win32/taskschd/security-contexts-for-running-tasks
#   L'attivita' si descrive in XML, lo schema di Utilita' di
#   pianificazione: StopExisting (a ogni nuovo accesso si ricomincia)
#   esiste solo li', New-ScheduledTaskSettingsSet non lo accetta.
#   PT0S: nessun limite alla durata.
#   https://learn.microsoft.com/windows/win32/taskschd/taskschedulerschema-multipleinstancespolicy-settingstype-element
#   https://learn.microsoft.com/windows/win32/taskschd/tasksettings-executiontimelimit
# ============================================================
$script:NomeRegistratore = 'System Toolbox - registro delle risorse'
$script:CampiRegistro = @('Cpu','Ram','Disco','Giu','Su','Gpu')

# Una riga per lettura: ora e numeri, separati da punto e virgola.
function Format-RigaRegistro {
    param($C)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $v = foreach ($k in $script:CampiRegistro) { if ($null -eq $C[$k]) { '' } else { ([double]$C[$k]).ToString('0.##', $inv) } }
    return ($C.Ora.ToString('yyyy-MM-ddTHH:mm:ss', $inv) + ';' + ($v -join ';'))
}

# Le letture dal file, dalla piu' vecchia. Righe a meta' (il
# registratore puo' scrivere proprio mentre si legge) si saltano.
function Import-Registro {
    param([string]$File, [datetime]$Da = [datetime]::MinValue)
    $p = New-Object System.Collections.ArrayList
    $testo = ''
    try {
        $f = New-Object System.IO.FileStream($File, 'Open', 'Read', ([System.IO.FileShare]'ReadWrite, Delete'))
        try { $testo = (New-Object System.IO.StreamReader($f)).ReadToEnd() } finally { $f.Dispose() }
    } catch { return ,$p }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    foreach ($riga in ($testo -split "`r?`n")) {
        $x = $riga -split ';'
        if ($x.Count -ne 7) { continue }
        $ora = [datetime]::MinValue
        if (-not [datetime]::TryParseExact($x[0], 'yyyy-MM-ddTHH:mm:ss', $inv, 'None', [ref]$ora) -or $ora -lt $Da) { continue }
        $c = @{ Ora = $ora; Registrato = $true }
        $buona = $true
        for ($i = 0; $i -lt 6; $i++) {
            $n = 0.0
            if ($x[$i + 1] -eq '') { $c[$script:CampiRegistro[$i]] = $null }
            elseif ([double]::TryParse($x[$i + 1], 'Float', $inv, [ref]$n)) { $c[$script:CampiRegistro[$i]] = $n }
            else { $buona = $false }
        }
        if ($buona) { [void]$p.Add($c) }
    }
    return ,$p
}

# Al massimo le ultime 24 ore.
function Limit-Registro {
    param([string]$File)
    # foreach e non una pipe: Import-Registro restituisce l'elenco come
    # un oggetto solo, e in una pipe arriverebbe tutto insieme.
    $righe = @(foreach ($c in (Import-Registro -File $File -Da (Get-Date).AddHours(-24))) { Format-RigaRegistro $c })
    $tmp = $File + '.tmp'
    [System.IO.File]::WriteAllLines($tmp, [string[]]$righe)
    Move-Item -LiteralPath $tmp -Destination $File -Force
}

# Acceso o spento, letto con l'oggetto Schedule.Service: risponde in
# pochi millisecondi, i cmdlet ScheduledTasks in un secondo.
function Get-Registratore {
    param([string]$Radice)
    $r = @{ Acceso = $false; Spostato = $false; Admin = [bool](Test-Admin) }
    try {
        $sv = New-Object -ComObject Schedule.Service
        $sv.Connect()
        $t = $sv.GetFolder('\').GetTask($script:NomeRegistratore)
        $r.Acceso = $true
        $r.Spostato = ([string]$t.Definition.Actions.Item(1).Arguments -notlike ('*"' + (Join-Path $Radice 'Registra.ps1') + '"*'))
    } catch {
        # Accesso negato: c'e', ma l'ha creata l'amministratore.
        if ($_.Exception.HResult -eq -2147024891 -or $_.Exception.InnerException.HResult -eq -2147024891) { $r.Acceso = $true }
    }
    return $r
}

function Get-XmlRegistratore {
    param([Parameter(Mandatory=$true)][string]$Radice, [string]$Utente = [Security.Principal.WindowsIdentity]::GetCurrent().Name)
    $e = { param($T) [Security.SecurityElement]::Escape([string]$T) }
    return @"
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>Annota ogni 30 secondi quanto lavorano processore, memoria, disco e rete, per il grafico del monitor di System Toolbox. Si spegne dalla scheda Monitor.</Description></RegistrationInfo>
  <Triggers><LogonTrigger><Enabled>true</Enabled><UserId>$(& $e $Utente)</UserId></LogonTrigger></Triggers>
  <Principals><Principal id="Author"><UserId>$(& $e $Utente)</UserId><LogonType>S4U</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>StopExisting</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author"><Exec><Command>$(& $e (Join-Path $PSHOME 'powershell.exe'))</Command><Arguments>$(& $e ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}"' -f (Join-Path $Radice 'Registra.ps1')))</Arguments></Exec></Actions>
</Task>
"@
}

function Enable-Registratore {
    param([Parameter(Mandatory=$true)][string]$Radice)
    $null = Register-ScheduledTask -TaskName $script:NomeRegistratore -Xml (Get-XmlRegistratore -Radice $Radice) -Force -ErrorAction Stop
    Start-ScheduledTask -TaskName $script:NomeRegistratore -ErrorAction Stop
}

function Disable-Registratore {
    param([Parameter(Mandatory=$true)][string]$Radice)
    Stop-ScheduledTask -TaskName $script:NomeRegistratore -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $script:NomeRegistratore -Confirm:$false -ErrorAction Stop
    $file = Join-Path $Radice 'logs\risorse.csv'
    for ($i = 0; $i -lt 3 -and (Test-Path -LiteralPath $file); $i++) {
        if ($i) { Start-Sleep -Seconds 1 }
        Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
    }
}
