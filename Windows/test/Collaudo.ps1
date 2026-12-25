# ============================================================
#   Suite di collaudo - System Toolbox per Windows
#
#   Verifica cio' che si puo' verificare senza modificare il
#   sistema: integrita' del registro, formattazione, motore,
#   cancellazione su cartella di prova, configurazione, report,
#   JSON e storico.
#
#   NON esegue operazioni reali sul sistema.
#
#   Uso:  powershell -ExecutionPolicy Bypass -File test\Collaudo.ps1
#   Esce con 0 se tutto passa, 1 altrimenti.
# ============================================================

$Radice = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$script:Pass = 0
$script:Fail = 0

function Ok    { param($m) $script:Pass++; Write-Host ('  [ok]  ' + $m) -ForegroundColor Green }
function Ko    { param($m) $script:Fail++; Write-Host ('  [KO]  ' + $m) -ForegroundColor Red }
function Check { param($n, $a, $b) if ("$a" -eq "$b") { Ok $n } else { Ko ("$n  (atteso '$b', ottenuto '$a')") } }
function Titolo{ param($t) Write-Host ''; Write-Host ("=== $t ===") -ForegroundColor Cyan }

# ------------------------------------------------------------
Titolo 'Sintassi'
foreach ($f in @('Toolbox.ps1','lib\Common.ps1','lib\Core.ps1','lib\Disco.ps1','lib\Tasks.ps1',
                 'lib\Analysis.ps1','lib\Monitor.ps1','lib\ConsoleUI.ps1','lib\GuiUI.ps1','lib\GuiPagine.ps1','lib\GuiMonitor.ps1')) {
    $e = $null; $t = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $Radice $f), [ref]$t, [ref]$e)
    if ($e -and $e.Count -gt 0) { Ko $f } else { Ok $f }
}

# ------------------------------------------------------------
Titolo 'Moduli caricati dal thread della GUI'
# Il runspace di lavoro della GUI ha uno spazio dei nomi tutto suo
# e carica i moduli per conto proprio. Se il suo elenco diverge da
# quello di Toolbox.ps1, la funzione che manca si scopre solo a
# video, a meta' di un'analisi. Questo controllo confronta i due.
$srcToolbox = Get-Content (Join-Path $Radice 'Toolbox.ps1') -Raw
$srcGui     = Get-Content (Join-Path $Radice 'lib\GuiUI.ps1') -Raw

$modToolbox = @()
if ($srcToolbox -match "foreach \(\`$modulo in @\(([^)]+)\)\)") {
    $modToolbox = ($matches[1] -split ',') | ForEach-Object { $_.Trim().Trim("'") } | Sort-Object
}
# Il separatore si cerca con un punto: nelle stringhe di PowerShell
# la barra rovesciata non e' un carattere di escape, e contarle per
# arrivare alla regex giusta e' una fonte di errori inutile.
$modGui = @([regex]::Matches($srcGui, "Join-Path .radice 'lib.([A-Za-z]+\.ps1)'") |
            ForEach-Object { $_.Groups[1].Value }) | Sort-Object -Unique

if ($modToolbox.Count -eq 0) { Ko 'elenco moduli di Toolbox.ps1 non riconosciuto' }
elseif ($modGui.Count -eq 0) { Ko 'elenco moduli del worker GUI non riconosciuto' }
elseif ($null -eq (Compare-Object $modToolbox $modGui)) {
    Ok ("GUI e menu caricano gli stessi $($modGui.Count) moduli")
} else {
    Ko ("elenchi diversi - Toolbox: $($modToolbox -join ',')  GUI: $($modGui -join ',')")
}

foreach ($m in @('Common.ps1','Core.ps1','Disco.ps1','Tasks.ps1','Analysis.ps1','Monitor.ps1','ConsoleUI.ps1')) {
    . (Join-Path $Radice ('lib\' + $m))
}
Initialize-Log -Directory (Join-Path $env:TEMP 'tb_collaudo') -Keep 3 | Out-Null

# ------------------------------------------------------------
Titolo 'Registro delle operazioni'
$tutti = @(Get-AllTask)
if ($tutti.Count -gt 0) { Ok ("$($tutti.Count) operazioni registrate") } else { Ko 'registro vuoto' }

$err = 0
foreach ($t in $tutti) {
    if (-not $t.ContainsKey('Stima') -or $t.Stima -le 0) { Ko ('stima mancante: ' + $t.Id); $err = 1 }
    if ($t.Livello -notin @('Sicuro','Avanzato','Riavvio')) { Ko ('livello ignoto: ' + $t.Id); $err = 1 }
    if ($t.Id -notmatch '^[a-z0-9_]+$') { Ko ('id non uniformato: ' + $t.Id); $err = 1 }
}
if ($err -eq 0) { Ok 'struttura del registro integra' }

$dupli = @($tutti | Group-Object { $_.Id } | Where-Object { $_.Count -gt 1 })
if ($dupli.Count -eq 0) { Ok 'nessun id duplicato' } else { Ko ("id duplicati: $($dupli.Count)") }

$setErr = 0
foreach ($s in @('Consigliata','PuliziaSicura','PuliziaAvanzata','RetePulizia','ReteReset','Manutenzione')) {
    foreach ($t in (Get-TaskSet -Nome $s)) {
        if (-not $t) { Ko ("insieme $s cita un id inesistente"); $setErr = 1 }
    }
}
if ($setErr -eq 0) { Ok 'insiemi predefiniti coerenti' }
# I livelli devono rispettare la loro definizione: un insieme che
# si chiama "sicura" contiene solo voci [sicuro], e nessuna voce
# [sicuro] puo' fermare servizi. Nasce da un errore vero: la cache
# dei font era [sicuro] pur fermando il servizio FontCache.
$fuori = @(Get-TaskSet -Nome 'PuliziaSicura' | Where-Object { $_.Livello -ne 'Sicuro' })
Check 'Pulizia sicura contiene solo voci [sicuro]' (($fuori | ForEach-Object { $_.Id }) -join ' ') ''
Check 'Manutenzione consigliata: pulizia sicura e cache DNS' (@(Get-TaskSet -Nome 'Consigliata' | Where-Object { $_.Categoria -ne 'Pulizia' } | ForEach-Object { $_.Id }) -join ' ') 'net_flushdns'
$fermaServizi = @($tutti | Where-Object { $_.Livello -eq 'Sicuro' -and "$($_.Azione)" -match 'Stop-ServiceSet|Stop-Service\b' })
Check 'nessuna voce [sicuro] ferma servizi' (($fermaServizi | ForEach-Object { $_.Id }) -join ' ') ''

# ------------------------------------------------------------
Titolo 'Formattazione'
Check 'Format-Bytes 0'          (Format-Bytes 0)          '0 B'
Check 'Format-Bytes 1024'       (Format-Bytes 1024)       '1 KB'
Check 'Format-Stima 3'          (Format-Stima 3)          'immediato'
Check 'Format-Stima 45'         (Format-Stima 45)         'circa 45 secondi'
Check 'Format-Stima 60'         (Format-Stima 60)         'circa 1 minuto'
if ((Format-Bytes 1073741824) -match '^1[.,]00 GB$') { Ok 'Format-Bytes 1 GB' } else { Ko 'Format-Bytes 1 GB' }

# ------------------------------------------------------------
Titolo 'Configurazione'
$cfgFile = Join-Path $env:TEMP ('tb_cfg_{0}.conf' -f $PID)
@'
# commento
disco_critico=95
colori=daltonici
chiave_inventata=qualcosa
disco_avviso=non_un_numero
'@ | Set-Content -LiteralPath $cfgFile -Encoding UTF8
Import-Configurazione $cfgFile
Check 'valore numerico letto'         $script:CFG['disco_critico'] '95'
Check 'valore testuale ammesso'       $script:CFG['colori']        'daltonici'
Check 'valore non numerico rifiutato' $script:CFG['disco_avviso']  '80'
Remove-Item $cfgFile -Force -ErrorAction SilentlyContinue
$script:CFG['colori'] = 'auto'; $script:CFG['disco_critico'] = 90

# ------------------------------------------------------------
Titolo 'Motore dei task: i tre esiti'
$tOk   = @{ Id='prova_ok';   Nome='Prova'; Categoria='Test'; Livello='Sicuro'; Stima=1; Descrizione='x'
            Azione={ param($c) $c.Note('ok'); $c.Bytes = 1048576 } }
$tWarn = @{ Id='prova_warn'; Nome='Prova'; Categoria='Test'; Livello='Sicuro'; Stima=1; Descrizione='x'
            Azione={ param($c) $c.Fail('problema') } }
$tBoom = @{ Id='prova_boom'; Nome='Prova'; Categoria='Test'; Livello='Sicuro'; Stima=1; Descrizione='x'
            Azione={ param($c) throw 'errore simulato' } }
Check 'task senza problemi' (Invoke-Task -Task $tOk).Esito   'OK'
Check 'task con avvisi'     (Invoke-Task -Task $tWarn).Esito 'PARZIALE'
Check 'task che fallisce'   (Invoke-Task -Task $tBoom).Esito 'FALLITO'
Check 'codice di uscita dopo un fallimento' (Get-EsitoCodice) '2'
$script:TB_EXIT = 0

# ------------------------------------------------------------
Titolo 'Cancellazione a scansione singola'
$sb = Join-Path $env:TEMP ('tb_sandbox_{0}' -f $PID)
New-Item -ItemType Directory -Path (Join-Path $sb 'sotto') -Force | Out-Null
1..3 | ForEach-Object { Set-Content -Path (Join-Path $sb "f$_.bin") -Value ('x' * 100000) }
Set-Content -Path (Join-Path $sb 'sotto\g.bin') -Value ('y' * 20000)

$ctx = New-TaskContext -DryRun
Clear-FolderContent -Path $sb -Ctx $ctx -Etichetta 'prova' *> $null
$rimasti = @(Get-ChildItem -LiteralPath $sb -Force).Count
Check 'simulazione non cancella' $rimasti '4'
if ($ctx.Bytes -gt 0) { Ok ("simulazione conta i byte ($(Format-Bytes $ctx.Bytes))") } else { Ko 'simulazione non conta i byte' }

$ctx = New-TaskContext -DryRun
Remove-FilePattern -Path $sb -Filtro '*.bin' -Ctx $ctx -Etichetta 'prova' *> $null
Check 'simulazione per nome: non cancella' @(Get-ChildItem -LiteralPath $sb -Force).Count '4'
Check 'simulazione per nome: conta i file' $ctx.Items '3'
Check 'simulazione: l''elenco dice quali file' (@($ctx.Voci | ForEach-Object { Split-Path -Leaf $_.Percorso } | Sort-Object) -join ' ') 'f1.bin f2.bin f3.bin'

$ctx = New-TaskContext
Clear-FolderContent -Path $sb -Ctx $ctx -Etichetta 'prova' *> $null
$rimasti = @(Get-ChildItem -LiteralPath $sb -Force -ErrorAction SilentlyContinue).Count
Check 'cancellazione completa' $rimasti '0'
Check 'elementi contati'       $ctx.Items '4'
if ($ctx.Bytes -gt 300000) { Ok ("byte liberati coerenti ($(Format-Bytes $ctx.Bytes))") } else { Ko ("byte liberati incoerenti: $($ctx.Bytes)") }
Remove-Item $sb -Recurse -Force -ErrorAction SilentlyContinue

# ------------------------------------------------------------
Titolo 'Comandi esterni e registro eventi'
# Un programma che non parte non deve lasciare i due file temporanei.
$prima = @(Get-ChildItem -LiteralPath $env:TEMP -Filter 'tmp*.tmp' -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
foreach ($fn in 'Invoke-Native', 'Invoke-LongNative') {
    Check "$fn`: programma assente" (& $fn -File 'tb_non_esiste.exe' -Arguments 'x').Avviato $false
}
$resti = @(Get-ChildItem -LiteralPath $env:TEMP -Filter 'tmp*.tmp' -File -ErrorAction SilentlyContinue |
           Where-Object { $prima -notcontains $_.Name -and $_.Length -eq 0 -and $_.CreationTime -gt (Get-Date).AddSeconds(-20) })
Check 'nessun file temporaneo rimasto' $resti.Count 0
# La ricerca degli eventi del disco deve essere accettata da Windows:
# "nessun evento" va bene, qualsiasi altro errore no.
$errore = ''
try { $null = Get-WinEvent -FilterHashtable (Get-FiltroEventiDisco) -MaxEvents 1 -ErrorAction Stop } catch { $errore = $_.FullyQualifiedErrorId }
Check 'eventi del disco: ricerca valida' ($errore -replace '^NoMatchingEventsFound.*', '') ''

# ------------------------------------------------------------
Titolo 'Report e JSON'
$script:TB_SISTEMA = 'sistema di prova'
$script:TB_REPORT = Join-Path $env:TEMP ('tb_report_{0}.md' -f $PID)
$script:TB_REPBUF.Clear()
Write-Section 'SEZIONE DI PROVA' | Out-Null
Write-Kv 'Chiave' 'valore' | Out-Null
Write-Warn 'un avviso' | Out-Null
Check 'il salvataggio dice di essere riuscito' (Export-Report) $true
if ((Get-Content $script:TB_REPORT -Raw) -match '## SEZIONE DI PROVA') { Ok 'report Markdown generato dal rendering' } else { Ko 'report Markdown incompleto' }
Remove-Item $script:TB_REPORT -Force -ErrorAction SilentlyContinue

$script:TB_REPORT = Join-Path $env:TEMP ('tb_report_{0}.html' -f $PID)
$null = Export-Report
if ((Get-Content $script:TB_REPORT -Raw) -match '<h2>SEZIONE DI PROVA</h2>') { Ok 'report HTML generato' } else { Ko 'report HTML incompleto' }
Remove-Item $script:TB_REPORT -Force -ErrorAction SilentlyContinue
foreach ($e in '.html', '.md') {
    $script:TB_REPORT = Join-Path $env:TEMP ('tb_cartella_assente_{0}\r{1}' -f $PID, $e)
    Check "report $e non scrivibile: lo si sa" (Export-Report) $false
}
$script:TB_REPORT = ''

$script:TB_JSON = $true
$script:TB_JSON_OPS.Clear(); $script:TB_JSON_AVVISI.Clear()
Add-JsonOperazione 'prova_id' 'Nome con "virgolette"' 'OK' 1024 2 0
Add-JsonAvviso 'un avviso'
$j = Write-Json
try { $o = $j | ConvertFrom-Json; Ok ('JSON valido, ' + ($o.PSObject.Properties.Name.Count) + ' chiavi') }
catch { Ko 'JSON non valido' }
$script:TB_JSON = $false

# ------------------------------------------------------------
Titolo 'Storico e confronto'
$st = Join-Path $env:TEMP ('tb_storico_{0}.txt' -f $PID)
Initialize-Storico $st
$vecchio = [int][double]::Parse((Get-Date -UFormat %s)) - 172800
"$vecchio|1000000|3" | Set-Content -LiteralPath $st -Encoding UTF8
$c = Compare-Storico
if ($c -and $c.Giorni -eq 2) { Ok ("confronto con l'esecuzione precedente ($($c.Giorni) giorni)") } else { Ko 'confronto non prodotto' }
Remove-Item $st -Force -ErrorAction SilentlyContinue

# ------------------------------------------------------------
Titolo 'Configurazione: ogni chiave dichiarata e'' documentata'
# Nasce da una dimenticanza vera: `tema` e `analisi_aggiornamenti`
# esistevano nel codice ma non nel file d'esempio.
$sorgente = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\lib\Common.ps1') -Raw
$blocco = [regex]::Match($sorgente, '(?s)\$script:CFG = @\{(.*?)\r?\n\}').Groups[1].Value
$dich = @([regex]::Matches($blocco, '(?m)^\s+([a-z_]+)\s*=') | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
$doc  = @(Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\Toolbox.conf.esempio') |
        Where-Object { $_ -match '^[a-z_]+=' } | ForEach-Object { ($_ -split '=')[0] } | Sort-Object)
Check 'chiavi dichiarate ma non documentate' (($dich | Where-Object { $doc -notcontains $_ }) -join ' ') ''
Check 'chiavi documentate ma non dichiarate' (($doc | Where-Object { $dich -notcontains $_ }) -join ' ') ''
Check 'il parser ha trovato le chiavi' ($dich.Count -gt 5) $true

# ------------------------------------------------------------
Titolo 'Rilancio: tutti i parametri sopravvivono'
# Prima l'elenco da inoltrare era scritto a mano: -Report, -Json,
# -Config, -Daltonici e -NoColor si perdevano quando lo script si
# rilanciava per l'elevazione. Qui si prendono TUTTI i parametri
# dichiarati in Toolbox.ps1 e si verifica che arrivino.
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $Radice 'Toolbox.ps1'), [ref]$null, [ref]$null)
$finti = @{}
foreach ($par in $ast.ParamBlock.Parameters) {
    $nome = $par.Name.VariablePath.UserPath
    if ($par.StaticType -eq [switch]) { $finti[$nome] = [switch]$true } else { $finti[$nome] = 'valore.txt' }
}
$arg = Get-ArgomentiRilancio -Parametri $finti -Script 'C:\x\Toolbox.ps1'
$persi = @($finti.Keys | Where-Object { $arg -notcontains ('-' + $_) })
Check 'nessun parametro perso nel rilancio' ($persi -join ' ') ''
if ($finti.Count -ge 10) { Ok ("$($finti.Count) parametri dichiarati, tutti inoltrati") } else { Ko 'parametri di Toolbox.ps1 non riconosciuti' }

$arg = Get-ArgomentiRilancio -Parametri @{ Report = 'r.html'; DryRun = [switch]$false } -Script 'C:\x\Toolbox.ps1'
$atteso = '"' + (Join-Path (Get-Location).ProviderPath 'r.html') + '"'
Check 'percorso relativo reso assoluto' ($arg[[array]::IndexOf($arg, '-Report') + 1]) $atteso
Check 'interruttore spento non inoltrato' ($arg -contains '-DryRun') $false
$arg = Get-ArgomentiRilancio -Parametri @{ Config = 'D:\conf\a.conf' } -Script 'C:\x\Toolbox.ps1'
Check 'percorso assoluto invariato' ($arg[[array]::IndexOf($arg, '-Config') + 1]) '"D:\conf\a.conf"'

# ------------------------------------------------------------
Titolo 'Configurazione: ogni chiave ha un effetto o e'' dichiarata non usata'
# Nasce da un difetto vero: sei soglie su undici erano documentate
# ma nessuna riga le leggeva, e il valore era scritto fisso nel
# codice. Cambiarle nel file non aveva alcun effetto.
$sorgenti = (Get-ChildItem -LiteralPath (Join-Path $Radice 'lib') -Filter '*.ps1' | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"
$sorgenti += "`n" + (Get-Content -LiteralPath (Join-Path $Radice 'Toolbox.ps1') -Raw)
$conf = @(Get-Content -LiteralPath (Join-Path $Radice 'Toolbox.conf.esempio'))
$senzaEffetto = @()
foreach ($k in $script:CFG.Keys) {
    if ($sorgenti -match ("CFG\['" + $k + "'\]")) { continue }
    $i = [array]::FindIndex([string[]]$conf, [Predicate[string]]{ param($r) $r -like ($k + '=*') })
    $blocco = ''
    for ($j = $i - 1; $j -ge 0 -and $conf[$j].StartsWith('#'); $j--) { $blocco = $conf[$j] + ' ' + $blocco }
    if ($blocco -match '(?i)non usat') { continue }
    $senzaEffetto += $k
}
Check 'nessuna chiave documentata senza effetto' (($senzaEffetto | Sort-Object) -join ' ') ''

# ------------------------------------------------------------
Titolo 'Rotazione dei log'
# Prima Toolbox.ps1 non passava -Keep, e con Keep a 0
# "Select-Object -Skip 0" cancellava tutti i log a ogni avvio:
# ne restava sempre uno solo.
Close-LogWriter
$salvaLog = $script:LogFile
$dirLog = Join-Path $env:TEMP ('tb_rot_{0}' -f $PID)
New-Item -ItemType Directory -Path $dirLog -Force | Out-Null
foreach ($n in 1..5) {
    $f = Join-Path $dirLog ('toolbox_2020-01-0{0}_10-00-00.log' -f $n)
    Set-Content -LiteralPath $f -Value 'vecchio'
    (Get-Item -LiteralPath $f).LastWriteTime = (Get-Date).AddDays(-10 + $n)
}
$nuovo = Initialize-Log -Directory $dirLog -Keep 3
Check 'Keep 3: restano 3 file' (@(Get-ChildItem -LiteralPath $dirLog -Filter 'toolbox_*.log').Count) 3
Check 'Keep 3: il log nuovo resta' (Test-Path -LiteralPath $nuovo) $true
# Il nome del log e' al secondo: senza attesa le due chiamate
# produrrebbero lo stesso file.
Start-Sleep -Milliseconds 1100
$nuovo = Initialize-Log -Directory $dirLog -Keep 0
Check 'Keep 0: non cancella niente' (@(Get-ChildItem -LiteralPath $dirLog -Filter 'toolbox_*.log').Count) 4
$sorgToolbox = Get-Content -LiteralPath (Join-Path $Radice 'Toolbox.ps1') -Raw
Check 'Toolbox.ps1 passa log_da_conservare' ($sorgToolbox -match "Initialize-Log[^\r\n]*-Keep \`$script:CFG\['log_da_conservare'\]") $true
Remove-Item -LiteralPath $dirLog -Recurse -Force -ErrorAction SilentlyContinue
$script:LogFile = $salvaLog

# ------------------------------------------------------------
Titolo 'Pulizia: i collegamenti non vengono seguiti'
# La pulizia gira come amministratore anche sui profili degli altri
# utenti. Un collegamento in una cartella Temp che punta altrove non
# deve portare la cancellazione nella destinazione.
$radiceProva = Join-Path $env:TEMP ('tb_link_{0}' -f $PID)
$bersaglio = Join-Path $radiceProva 'bersaglio'
$pulire    = Join-Path $radiceProva 'da_pulire'
New-Item -ItemType Directory -Path $bersaglio, (Join-Path $pulire 'sotto\profondo') -Force | Out-Null
Set-Content -LiteralPath (Join-Path $bersaglio 'prezioso.txt') -Value 'non toccare'
Set-Content -LiteralPath (Join-Path $pulire 'a.tmp') -Value 'x'
Set-Content -LiteralPath (Join-Path $pulire 'sotto\profondo\b.tmp') -Value 'x'
$solaLettura = Join-Path $pulire 'sotto\sola_lettura.tmp'
Set-Content -LiteralPath $solaLettura -Value 'x'
(Get-Item -LiteralPath $solaLettura).IsReadOnly = $true
New-Item -ItemType Junction -Path (Join-Path $pulire 'collegamento') -Target $bersaglio | Out-Null
New-Item -ItemType Junction -Path (Join-Path $pulire 'sotto\collegamento2') -Target $bersaglio | Out-Null

$c = New-TaskContext
Clear-FolderContent -Path $pulire -Ctx $c -Etichetta 'prova'
Check 'la destinazione del collegamento resta intatta' (Test-Path -LiteralPath (Join-Path $bersaglio 'prezioso.txt')) $true
Check 'la cartella da pulire e'' vuota' (@(Get-ChildItem -LiteralPath $pulire -Force).Count) 0
Check 'anche i file in sola lettura sono rimossi' (Test-Path -LiteralPath $solaLettura) $false
Check 'nessun errore' (@($c.Errors).Count) 0

# Le cartelle Temp: cio' che e' dell'ultimo giorno resta. Conta anche
# un file recente dentro una cartella vecchia, e un file con la data
# di modifica vecchia ma appena copiato qui.
$eta = Join-Path $radiceProva 'eta'
New-Item -ItemType Directory -Path (Join-Path $eta 'vecchia\dentro'), (Join-Path $eta 'mista\dentro') -Force | Out-Null
foreach ($n in 'vecchio.tmp', 'copiato.tmp', 'nuovo.tmp', 'vecchia\dentro\v.tmp', 'mista\dentro\n.tmp') { Set-Content -LiteralPath (Join-Path $eta $n) -Value 'x' }
$ieri = (Get-Date).AddHours(-30)
(Get-Item -LiteralPath (Join-Path $eta 'copiato.tmp')).LastWriteTime = $ieri
foreach ($n in 'vecchio.tmp', 'vecchia\dentro\v.tmp', 'vecchia\dentro', 'vecchia', 'mista\dentro', 'mista') {
    $i = Get-Item -LiteralPath (Join-Path $eta $n); $i.CreationTime = $ieri; $i.LastWriteTime = $ieri
}
$c = New-TaskContext
Clear-FolderContent -Path $eta -Ctx $c -Etichetta 'prova' -OreMinime 24 *> $null
Check 'Temp: restano gli elementi dell''ultimo giorno' (@(Get-ChildItem -LiteralPath $eta | ForEach-Object { $_.Name } | Sort-Object) -join ' ') 'copiato.tmp mista nuovo.tmp'
Check 'Temp: contati solo quelli rimossi' $c.Items 2

# Un file aperto non blocca il resto: si prosegue e si segnala.
New-Item -ItemType Directory -Path (Join-Path $pulire 'cartella') -Force | Out-Null
Set-Content -LiteralPath (Join-Path $pulire 'cartella\aperto.tmp') -Value 'x'
Set-Content -LiteralPath (Join-Path $pulire 'cartella\libero.tmp') -Value 'x'
$aperto = [System.IO.File]::Open((Join-Path $pulire 'cartella\aperto.tmp'), 'Open', 'Read', 'None')
try {
    $esito = Remove-AlberoSicuro -Voce (Get-Item -LiteralPath (Join-Path $pulire 'cartella'))
    Check 'con un file aperto segnala la rimozione parziale' $esito $false
    Check 'gli altri file vengono rimossi comunque' (Test-Path -LiteralPath (Join-Path $pulire 'cartella\libero.tmp')) $false
} finally { $aperto.Dispose() }

# Collegamento sulla cartella stessa o PIU' IN ALTO nel percorso:
# per esempio AppData\Local di un altro utente trasformata in un
# collegamento verso C:\Windows. Niente deve essere cancellato.
$ponte = Join-Path $radiceProva 'ponte'
New-Item -ItemType Junction -Path $ponte -Target $bersaglio | Out-Null
New-Item -ItemType Directory -Path (Join-Path $bersaglio 'Temp') -Force | Out-Null
Set-Content -LiteralPath (Join-Path $bersaglio 'Temp\prezioso2.txt') -Value 'non toccare'
$c = New-TaskContext
Clear-FolderContent -Path $ponte -Ctx $c -Etichetta 'prova' *> $null
Check 'cartella che e'' un collegamento: non svuotata' (Test-Path -LiteralPath (Join-Path $bersaglio 'prezioso.txt')) $true
Clear-FolderContent -Path (Join-Path $ponte 'Temp') -Ctx $c -Etichetta 'prova' *> $null
Check 'collegamento piu'' in alto nel percorso: non svuotata' (Test-Path -LiteralPath (Join-Path $bersaglio 'Temp\prezioso2.txt')) $true
Remove-FilePattern -Path $ponte -Filtro '*.txt' -Ctx $c -Etichetta 'prova' *> $null
Check 'rimozione per nome attraverso un collegamento: niente rimosso' (Test-Path -LiteralPath (Join-Path $bersaglio 'prezioso.txt')) $true
# Si toglie il solo collegamento, prima della pulizia finale.
[System.IO.Directory]::Delete($ponte, $false)

$sorgTasks = Get-Content -LiteralPath (Join-Path $Radice 'lib\Tasks.ps1') -Raw
Check 'Windows.old non usa takeown ne'' icacls' ($sorgTasks -match '(?m)^(?!\s*#).*(takeown|icacls)') $false
$sorgTutto = ((Get-ChildItem -LiteralPath (Join-Path $Radice 'lib') -Filter '*.ps1' | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n")
Check 'nessun Remove-Item -Recurse nel codice' ($sorgTutto -match '(?m)^(?!\s*#).*Remove-Item[^\r\n]*-Recurse') $false

Remove-Item -LiteralPath $radiceProva -Recurse -Force -ErrorAction SilentlyContinue

# ------------------------------------------------------------
Titolo 'Configurazione: backup e applicazioni escluse'
$cfgX = Join-Path $env:TEMP ('tb_cfgx_{0}.conf' -f $PID)
"app_escluse = Mozilla.Firefox, Git.Git`nbackup_avviso_giorni=3" | Set-Content -LiteralPath $cfgX -Encoding UTF8
Import-Configurazione $cfgX
Check 'elenco letto' ((Get-AppEscluse) -join '|') 'Mozilla.Firefox|Git.Git'
Check 'giorni del backup' $script:CFG['backup_avviso_giorni'] '3'
'app_escluse=a;Remove-Item x' | Set-Content -LiteralPath $cfgX -Encoding UTF8
Import-Configurazione $cfgX
Check 'valore con caratteri di comando rifiutato' ((Get-AppEscluse) -join '|') 'Mozilla.Firefox|Git.Git'
$script:CFG['app_escluse'] = ''; $script:CFG['backup_avviso_giorni'] = 7
Remove-Item -LiteralPath $cfgX -Force -ErrorAction SilentlyContinue

# ------------------------------------------------------------
Titolo 'Novita'' rispetto all''analisi precedente'
$dirNov = Join-Path $env:TEMP ('tb_nov_{0}' -f $PID)
New-Item -ItemType Directory -Path $dirNov -Force | Out-Null
$salvaSto = $script:TB_STORICO
Initialize-Storico (Join-Path $dirNov 'storico.txt')
Check 'chiave senza cifre' (Get-ChiaveAvviso 'Disco pieno al 91%') 'Disco pieno al #%'
Check 'prima analisi: nessun confronto' ($null -eq (Get-AvvisiConfronto -Avvisi @('a') -Modo 'completa')) $true
Save-Avvisi -Avvisi @('Disco pieno al 91%', 'Firewall spento') -Modo 'completa'
$c = Get-AvvisiConfronto -Avvisi @('Disco pieno al 93%', 'Backup vecchio di 12 giorni') -Modo 'completa'
Check 'un avviso nuovo, il numero cambiato non conta' ($c.Nuovi -join '|') 'Backup vecchio di 12 giorni'
Check 'un avviso risolto' $c.Risolti 1
Check 'la rapida ha un suo confronto' ($null -eq (Get-AvvisiConfronto -Avvisi @('a') -Modo 'rapida')) $true

# ------------------------------------------------------------
Titolo 'Storico della salute dei dischi'
$r1 = Compare-SmartStorico -Disco 'Disco di prova' -Stato 'Healthy' -Usura 10 -Errori 0
Check 'prima registrazione: nessun confronto' ($null -eq $r1.Giorni) $true
$fSmart = Join-Path $dirNov 'smart.txt'
$vecchio = [long][double]::Parse((Get-Date -UFormat %s)) - 3 * 86400
(Get-Content -LiteralPath $fSmart) -replace '^\d+', $vecchio | Set-Content -LiteralPath $fSmart -Encoding UTF8
$r2 = Compare-SmartStorico -Disco 'Disco di prova' -Stato 'Healthy' -Usura 16 -Errori 3
Check 'giorni dall''ultima registrazione' $r2.Giorni 3
Check 'usura ed errori in aumento segnalati' @($r2.Peggioramenti).Count 2
$r3 = Compare-SmartStorico -Disco 'Disco di prova' -Stato 'Healthy' -Usura 17 -Errori 3
Check 'nessun avviso per +1% e stessi errori' @($r3.Peggioramenti).Count 0
$script:TB_STORICO = $salvaSto
Remove-Item -LiteralPath $dirNov -Recurse -Force -ErrorAction SilentlyContinue

# ------------------------------------------------------------
Titolo 'Tabella di winget'
$es = @(
    "   - `r   \ `rNome                  Id                 Versione   Disponibile Origine",
    '----------------------------------------------------------------------',
    'Mozilla Firefox (x64) Mozilla.Firefox    130.0      131.0       winget',
    '7-Zip 23.01 (x64)     7zip.7zip          23.01      24.08       winget',
    ('Nome con ' + [char]0x2026 + ' lungo      Esempio.Lungo      1.0        2.0         winget'),
    '3 aggiornamenti disponibili.',
    '',
    'I pacchetti seguenti hanno un aggiornamento, ma richiedono la destinazione esplicita:',
    'Nome                  Id                 Versione   Disponibile Origine',
    '----------------------------------------------------------------------',
    'Bloccato              Esempio.Fermo      1.0        2.0         winget'
) -join "`r`n"
$t = @(ConvertFrom-WingetTabella -Testo $es)
Check 'tre pacchetti, la seconda tabella ignorata' $t.Count 3
Check 'nome con spazi e parentesi' $t[0].Nome 'Mozilla Firefox (x64)'
Check 'identificativo' $t[1].Id '7zip.7zip'
Check 'versione disponibile' $t[1].Disponibile '24.08'
Check 'nome troncato con i puntini' $t[2].Id 'Esempio.Lungo'
Check 'testo vuoto' @(ConvertFrom-WingetTabella -Testo '').Count 0
Check 'codice di winget in esadecimale' (Format-CodiceUscita -1978335189) '0x8A15002B'
Check 'codice positivo invariato' (Format-CodiceUscita 1) '0x00000001'
# L'operazione intera, con un winget finto che risponde come quello vero.
$veri = @{ N = ${function:Invoke-Native}; L = ${function:Invoke-LongNative} }
function Get-Command { [pscustomobject]@{ Source = 'winget.exe' } }
function Invoke-Native { param($File, $Arguments, $TimeoutSec, [switch]$Utf8) [pscustomobject]@{ Avviato = $true; Output = $es } }
function Invoke-LongNative { param($File, $Arguments, $TimeoutSec) [pscustomobject]@{ TimedOut = $false; ExitCode = $(switch ($Arguments[2]) { 'Mozilla.Firefox' { -1978335107 } '7zip.7zip' { -1978335189 } default { 0 } }) } }
$c = New-TaskContext
try { & (Get-Task -Id 'upd_winget').Azione $c } finally { Remove-Item Function:\Get-Command; ${function:Invoke-Native} = $veri.N; ${function:Invoke-LongNative} = $veri.L }
Check 'winget: una aggiornata, nessuna detta in uso' ('{0}|{1}|{2}' -f $c.Items, $c.Skipped, $c.Errors.Count) '1|0|1'
Check 'winget: app del solo utente, dice il comando da usare' ([string]$c.Errors[0] -match 'winget upgrade --id Mozilla\.Firefox --exact$') $true

# ------------------------------------------------------------
Titolo 'Aggiornamenti nel registro delle operazioni'
Check 'insieme Aggiorna tutto' ((Get-TaskSet -Nome 'Aggiornamenti' | ForEach-Object { $_.Id }) -join ' ') 'upd_windows upd_winget'
Check 'aggiornamenti marcati avanzato' (@(Get-TaskSet -Nome 'Aggiornamenti' | Where-Object { $_.Livello -ne 'Avanzato' }).Count) 0

# ------------------------------------------------------------
Titolo 'Programmi all''avvio'
$a = Get-ApprovazioneAvvio -Origine 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Nome 'Prog'
Check 'registro di sistema' $a.Chiave 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
$a = Get-ApprovazioneAvvio -Origine 'HKLM\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Run' -Nome 'Prog'
Check 'programma a 32 bit' $a.Chiave 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'
$a = Get-ApprovazioneAvvio -Origine 'HKU\S-1-5-21-1-2-3-1001\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Nome 'Prog'
Check 'registro di un utente' $a.Chiave 'Registry::HKEY_USERS\S-1-5-21-1-2-3-1001\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
$a = Get-ApprovazioneAvvio -Origine 'Common Startup' -Nome 'Prog' -Comando 'Prog.lnk'
Check 'cartella di avvio: nome del collegamento' $a.Valore 'Prog.lnk'
Check 'RunOnce non gestibile' ($null -eq (Get-ApprovazioneAvvio -Origine 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce' -Nome 'X')) $true

# Lettura dello stato su una chiave di prova: nessun programma vero toccato.
$chiaveProva = 'HKCU:\Software\SystemToolboxCollaudo\StartupApproved'
try {
    New-Item -Path $chiaveProva -Force | Out-Null
    New-ItemProperty -LiteralPath $chiaveProva -Name 'Spento' -PropertyType Binary -Value ([byte[]](3,0,0,0,1,2,3,4,5,6,7,8)) -Force | Out-Null
    New-ItemProperty -LiteralPath $chiaveProva -Name 'Acceso' -PropertyType Binary -Value ([byte[]](2,0,0,0,0,0,0,0,0,0,0,0)) -Force | Out-Null
    Check 'stato spento letto' (Get-StatoApprovazione -Chiave $chiaveProva -Valore 'Spento') $false
    Check 'stato acceso letto' (Get-StatoApprovazione -Chiave $chiaveProva -Valore 'Acceso') $true
    Check 'valore assente: nessuna indicazione' ($null -eq (Get-StatoApprovazione -Chiave $chiaveProva -Valore 'Manca')) $true
} finally {
    Remove-Item -LiteralPath 'HKCU:\Software\SystemToolboxCollaudo' -Recurse -Force -ErrorAction SilentlyContinue
}
# Accendere e spegnere passa dalla pagina documentata delle Impostazioni:
# nel codice non resta nessuna scrittura nelle chiavi StartupApproved.
$sorgAvvio = (@('lib\Analysis.ps1', 'lib\GuiUI.ps1', 'lib\GuiPagine.ps1', 'Toolbox.ps1') | ForEach-Object { Get-Content -LiteralPath (Join-Path $Radice $_) -Raw }) -join ''
Check 'nessuna scrittura nel registro di avvio' ($sorgAvvio -match 'Set-AvvioAttivo|New-ItemProperty[^\r\n]*Voce') $false
Check 'nessuna promessa di spegnere dal menu' ($sorgAvvio -match 'spegni o riattiva') $false
Check 'pagina Impostazioni > App > Avvio' ($sorgAvvio -match "Start-Process 'ms-settings:startupapps'") $true

# ------------------------------------------------------------
Titolo 'Cartelle e file piu'' grandi'
$h = Join-Path $env:TEMP ('tb_grandi_{0}' -f $PID)
New-Item -ItemType Directory -Path (Join-Path $h 'con spazio'), (Join-Path $h 'altrove') -Force | Out-Null
[IO.File]::WriteAllBytes((Join-Path $h 'con spazio\grande.bin'), (New-Object byte[] 300000))
[IO.File]::WriteAllBytes((Join-Path $h 'altrove\fuori.bin'), (New-Object byte[] 500000))
New-Item -ItemType Junction -Path (Join-Path $h 'con spazio\collegamento') -Target (Join-Path $h 'altrove') | Out-Null
Initialize-Disco
$r = Join-Path $h 'con spazio'
$g = ConvertTo-Grandi -Misura ([ToolboxNativo.Disco]::Esegui($r, $null, $r, 100000, 10, $false)) -Radice $r -SecondiMax 10
Check 'il collegamento non viene seguito' ((@($g.File) | ForEach-Object { Split-Path -Leaf $_.Percorso }) -join '|') 'grande.bin'
Check 'misura completa' $g.Parziale $false
Remove-Item -LiteralPath $h -Recurse -Force -ErrorAction SilentlyContinue

# ------------------------------------------------------------
Titolo 'Diagnosi guidata e finestra'
foreach ($fn in 'Show-Diagnosi','Show-DiagnosiRete','Show-DiagnosiLento','Show-DiagnosiDisco','Show-SysBackup','Show-SysGrandi','Get-AvvisoBackup') {
    if (Get-Command $fn -ErrorAction SilentlyContinue) { Ok "$fn definita" } else { Ko "$fn mancante" }
}
$sorgGui = (@('GuiUI','GuiPagine','GuiMonitor') | ForEach-Object { Get-Content -LiteralPath (Join-Path $Radice "lib\$_.ps1") -Raw }) -join ''
Check 'il thread di lavoro esegue la diagnosi' ($sorgGui -match "elseif \(\`$modo -eq 'diagnosi'\)") $true
Check 'chiusura: nessun Stop() sincrono' ($sorgGui -match '(?m)^(?!\s*#).*\.Ps\.Stop\(\)') $false
Check 'chiusura: si chiude al termine dell''operazione' ($sorgGui -match 'ChiudiAlTermine') $true

# ------------------------------------------------------------
Titolo 'Punto di ripristino'
# Checkpoint-Computer finto: nessun punto di ripristino vero viene creato.
function Checkpoint-Computer {
    # Sostituire il comando vero e' lo scopo: cosi' il collaudo non crea punti di ripristino.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '')]
    [CmdletBinding()] param($Description, $RestorePointType)
    Write-Warning 'A new system restore point cannot be created because one has already been created within the past 1440 minutes.'
}
function Get-ComputerRestorePoint {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '')]
    [CmdletBinding()] param()
    [pscustomobject]@{ CreationTime = (Get-Date).AddHours(-$script:OreRipristino) } | Add-Member ScriptMethod ConvertToDateTime { param($d) $d } -PassThru
}
$script:OreRipristino = 2
$rp = New-RestorePoint
Check 'punto recente: la protezione c''e''' $rp.Ok $true
Check 'punto recente: non dice "creato adesso"' ($rp.Messaggio -match '^Vale il punto .* ogni 24 ore') $true
$script:OreRipristino = 50
Check 'rifiutato senza un punto recente: avviso' (New-RestorePoint).Ok $false
Remove-Item -Path Function:\Get-ComputerRestorePoint
function Checkpoint-Computer {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '')]
    [CmdletBinding()] param($Description, $RestorePointType)
}
Check 'senza avvisi risulta creato' (New-RestorePoint).Ok $true
Remove-Item -Path Function:\Checkpoint-Computer

# ------------------------------------------------------------
Titolo 'Riavvio dei servizi'
# Avvio finto: rifiuta le prime volte, nessun servizio viene toccato.
function Start-Service {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()] param($Name)
    $script:Avvii++
    if ($script:Avvii -le $script:Rifiuti) { throw ('{0} rifiutato' -f $Name) }
}
foreach ($p in @(
    @{ Nome = 'rifiutato una volta: si riprova';     Rifiuti = 1; Modo = 'Auto';   Atteso = '2|0|0' },
    @{ Nome = 'sempre rifiutato, automatico: avviso'; Rifiuti = 9; Modo = 'Auto';   Atteso = '3|1|0' },
    @{ Nome = 'sempre rifiutato, manuale: nota';      Rifiuti = 9; Modo = 'Manual'; Atteso = '3|0|1' })) {
    $script:Avvii = 0; $script:Rifiuti = $p.Rifiuti
    $c = New-TaskContext
    Restore-ServiceSet -State @([pscustomobject]@{ Name = 'prova'; WasRunning = $true; StartMode = $p.Modo }) -Ctx $c
    Check $p.Nome ('{0}|{1}|{2}' -f $script:Avvii, $c.Errors.Count, $c.Notes.Count) $p.Atteso
}
Remove-Item -Path Function:\Start-Service

# ------------------------------------------------------------
Titolo 'Accenti nella finestra'
. (Join-Path $Radice 'lib\GuiUI.ps1')
$eAcc = [string][char]0xE8; $aAcc = [string][char]0xE0; $eAcuta = [string][char]0xE9
Check 'parola isolata' (ConvertTo-Accenti "Il PC e' lento") "Il PC $eAcc lento"
Check 'dopo un apostrofo' (ConvertTo-Accenti "C'e' solo") "C'$eAcc solo"
Check 'maiuscola' (ConvertTo-Accenti "E' normale. NOVITA' DALL'ULTIMA") ([string][char]0xC8 + ' normale. NOVIT' + [char]0xC0 + " DALL'ULTIMA")
Check 'accento acuto' (ConvertTo-Accenti "finche' dura, ne' ora ne' poi") "finch$eAcuta dura, n$eAcuta ora n$eAcuta poi"
Check 'apostrofi veri intatti' (ConvertTo-Accenti "un po' d'aria all'avvio") "un po' d'aria all'avvio"
Check 'percorsi fra apostrofi intatti' (ConvertTo-Accenti "Accesso a 'C:\prova' e 'D:\unita' negato") "Accesso a 'C:\prova' e 'D:\unita' negato"
$riga = "Ottimizzazione unita' (TRIM)     OK"
Check 'le colonne restano allineate' (ConvertTo-Accenti $riga).IndexOf('OK') $riga.IndexOf('OK')

# Ogni testo dello strumento deve essere coperto: una parola nuova
# non prevista si scopre qui, non guardando la finestra.
$scoperte = @()
foreach ($f in @('Common','Core','Disco','Tasks','Analysis','Monitor','ConsoleUI','GuiUI','GuiPagine','GuiMonitor')) {
    $tok = $null; $err = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $Radice "lib\$f.ps1"), [ref]$tok, [ref]$err)
    foreach ($x in $tok) {
        if ($x -isnot [System.Management.Automation.Language.StringToken]) { continue }
        if ($x.Value -match "`n" -or $x.Value -match '\(\?|\[a-z\]') { continue }   # blocchi di codice ed espressioni regolari
        foreach ($m in [regex]::Matches((ConvertTo-Accenti $x.Value), "(?<![A-Za-z'])([A-Za-z]+[aeiou])'(?![A-Za-z])")) {
            if ($m.Groups[1].Value -ne 'po') { $scoperte += ('{0}:{1} {2}' -f $f, $x.Extent.StartLineNumber, $m.Value) }
        }
    }
}
Check 'tutti i testi sono coperti' ($scoperte -join ', ') ''

# ------------------------------------------------------------
Titolo 'Chiamate alle funzioni dello strumento'
# Un parametro tolto da una funzione ma rimasto in una chiamata si
# scoprirebbe solo eseguendo quell'operazione.
$nostre = @{}
Get-ChildItem Function: | Where-Object { $_.ScriptBlock.File -like (Join-Path $Radice 'lib\*') } | ForEach-Object { $nostre[$_.Name] = $_ }
$sbagliate = foreach ($file in @(Get-ChildItem -LiteralPath $Radice, (Join-Path $Radice 'lib') -Filter '*.ps1')) {
    $albero = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
    foreach ($c in $albero.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
        $nome = $c.GetCommandName()
        if (-not $nome -or -not $nostre.ContainsKey($nome)) { continue }
        foreach ($p in $c.CommandElements) {
            if ($p -isnot [System.Management.Automation.Language.CommandParameterAst]) { continue }
            if (@($nostre[$nome].Parameters.Keys | Where-Object { $_ -like ($p.ParameterName + '*') }).Count -eq 0) { '{0}:{1} {2} -{3}' -f $file.Name, $p.Extent.StartLineNumber, $nome, $p.ParameterName }
        }
    }
}
Check ('parametri esistenti nelle chiamate a {0} funzioni' -f $nostre.Count) ($sbagliate -join ' ; ') ''

# ------------------------------------------------------------
Titolo 'Misura del disco'
$d = Join-Path $env:TEMP ('tb_disco_{0}' -f $PID)
New-Item -ItemType Directory -Path (Join-Path $d 'A\dentro'), (Join-Path $d 'B'), (Join-Path $d 'fuori') -Force | Out-Null
[IO.File]::WriteAllBytes((Join-Path $d 'A\uno.bin'), (New-Object byte[] 1000))
[IO.File]::WriteAllBytes((Join-Path $d 'A\dentro\due.bin'), (New-Object byte[] 20000))
[IO.File]::WriteAllBytes((Join-Path $d 'B\tre.bin'), (New-Object byte[] 300000))
[IO.File]::WriteAllBytes((Join-Path $d 'fuori\quattro.bin'), (New-Object byte[] 4000000))
(Get-Item -LiteralPath (Join-Path $d 'A\uno.bin')).Attributes = 'Hidden, System'
New-Item -ItemType Junction -Path (Join-Path $d 'A\ponte') -Target (Join-Path $d 'fuori') | Out-Null
# Un percorso oltre i 260 caratteri, che le funzioni di PowerShell 5.1 non vedono.
$lungo = '\\?\' + (Join-Path $d 'B')
1..6 | ForEach-Object { $lungo = $lungo + '\' + ('x' * 50); cmd.exe /d /c "mkdir ""$lungo""" 2>$null }
cmd.exe /d /c "echo 12345678> ""$lungo\f.txt""" 2>$null
try {
    Check 'file nascosti compresi, collegamento non seguito' (Measure-FolderBytes (Join-Path $d 'A')) 21000
    Check 'cartella che non esiste' (Measure-FolderBytes (Join-Path $d 'niente')) 0
    $m = [ToolboxNativo.Disco]::Esegui($d, [string[]]@((Join-Path $d 'A'), (Join-Path $d 'A\dentro')), (Join-Path $d 'B'), 1000, 0, $false)
    Check 'ogni file va nella cartella piu'' vicina' ('{0}|{1}' -f $m.Byte[(Join-Path $d 'A')], $m.Byte[(Join-Path $d 'A\dentro')]) '1000|20000'
    Check 'percorso oltre 260 caratteri contato' ($m.Byte[$d] -eq 4300010) $true
    Check 'file grandi solo nella cartella chiesta' ((@($m.Grandi) | ForEach-Object { Split-Path -Leaf $_.Percorso }) -join '|') 'tre.bin'
    Check 'misura completa' $m.Parziale $false
} finally {
    [System.IO.Directory]::Delete((Join-Path $d 'A\ponte'), $false)
    cmd.exe /d /c "rmdir /s /q ""\\?\$d""" 2>$null
}

$viste = New-VociViste
$r1 = New-TaskContext -DryRun; $r1.Voce('C:\prova\uno', 100); $r1.Bytes = 100
$r2 = New-TaskContext -DryRun; $r2.Voce('C:\PROVA\Uno', 100); $r2.Voce('C:\prova\due', 30); $r2.Bytes = 130
Remove-VociGiaViste -Risultato $r1 -Viste $viste; Remove-VociGiaViste -Risultato $r2 -Viste $viste
Check 'simulazione: lo stesso file si conta una volta' ('{0}|{1}|{2}' -f $r1.Bytes, $r2.Bytes, $r2.Voci.Count) '100|30|1'

# ------------------------------------------------------------
Titolo 'Che cosa occupa il disco'
$misura = [pscustomobject]@{ Parziale = $false; Grandi = @()
    Byte = @{ 'C:' = 5; 'C:\Windows' = 300; 'C:\Program Files\Acme' = 100; 'C:\Users\io\AppData\Local\Acme' = 50; 'C:\Users\io\Video' = 400; 'C:\Users\io\AppData\Local\Temp' = 90 }
    File = @{ 'C:' = 1; 'C:\Windows' = 9; 'C:\Program Files\Acme' = 2; 'C:\Users\io\AppData\Local\Acme' = 3; 'C:\Users\io\Video' = 4; 'C:\Users\io\AppData\Local\Temp' = 7 } }
$piano = @(
    [pscustomobject]@{ Percorso = 'C:\Windows'; Gruppo = 'win'; Nome = 'File di Windows' }, [pscustomobject]@{ Percorso = 'C:\Program Files\Acme'; Gruppo = 'prog'; Nome = 'Acme' }
    [pscustomobject]@{ Percorso = 'C:\Users\io\AppData\Local\Acme'; Gruppo = 'prog'; Nome = 'Acme' }, [pscustomobject]@{ Percorso = 'C:\Users\io\Video'; Gruppo = 'file'; Nome = 'Altro nome' }
    [pscustomobject]@{ Percorso = 'C:\Users\io\Video'; Gruppo = 'file'; Nome = 'Video' }, [pscustomobject]@{ Percorso = 'C:\Users\io\AppData\Local\Temp'; Gruppo = 'prog'; Nome = 'File temporanei in uso' })
$pul = @([pscustomobject]@{ Id = 'clean_temp_user'; Nome = 'Temp'; Byte = [long]70; Voci = @([pscustomobject]@{ Percorso = 'C:\Users\io\AppData\Local\Temp\a'; Byte = [long]70 }) })
$o = ConvertTo-Occupazione -Misura $misura -Piano $piano -Pulibili $pul -Riservati @{ 'Ibernazione' = [long]60 } -Totale 2000 -Usati 1200
$g = @{}; foreach ($x in $o.Gruppi) { $g[$x.Chiave] = $x }
$somma = 0; foreach ($x in $o.Gruppi) { $somma += $x.Byte }
Check 'i gruppi sommati fanno lo spazio occupato' $somma 1200
Check 'un programma somma le sue cartelle' ((@($g.prog.Voci) | ForEach-Object { '{0} {1}' -f $_.Nome, $_.Byte }) -join '|') 'Acme 150|File temporanei in uso 20'
Check 'cio'' che si pulisce non si conta due volte' $g.pul.Byte 70
Check 'le cartelle personali hanno il loro nome' $g.file.Voci[0].Nome 'Video'
Check 'il resto va in Altro' $g.altro.Byte 200
$o2 = ConvertTo-Occupazione -Misura $misura -Piano $piano -Totale 2000 -Usati 900
$somma = 0; foreach ($x in $o2.Gruppi) { $somma += $x.Byte }
Check 'file contati due volte: si corregge Windows' ('{0}|{1}' -f $somma, @($o2.Gruppi | Where-Object { $_.Chiave -eq 'win' })[0].Byte) '900|260'
$misura.Parziale = $true
$op = ConvertTo-Occupazione -Misura $misura -Piano $piano -Totale 2000 -Usati 1200
Check 'tempo scaduto: il resto non passa per illeggibile' @($op.Gruppi | Where-Object { $_.Chiave -eq 'altro' })[0].Voci[0].Nome 'Non misurato: tempo scaduto'
$fj = Join-Path $env:TEMP ('tb_spazio_{0}' -f $PID)
New-Item -ItemType Directory -Path $fj -Force | Out-Null
$storicoPrima = $script:TB_STORICO
$script:TB_STORICO = Join-Path $fj 'storico.txt'
Save-Occupazione $o
$l = Import-Occupazione -File (Join-Path $fj 'spazio.json')
Check 'la misura salvata si rilegge uguale' ('{0}|{1}|{2}' -f $l.Usati, @($l.Gruppi).Count, $l.Gruppi[0].Voci[0].Nome) '1200|5|Video'
# Una misura a meta' non cancella quella completa; se non c'e' altro, vale.
$script:OccGrandi = [pscustomobject]@{ Radice = 'C:\x'; Cartelle = @(); File = @(); Parziale = $true; Secondi = 60 }
function Get-SysOccupazione { param([int]$SecondiMax) return $script:MisuraFinta }
$script:MisuraFinta = $op; $script:DatiOccupazione = $null
[void](Show-Occupazione *>&1)
Check 'misura a meta'': resta quella completa' ('{0}|{1}' -f (Import-Occupazione -File (Join-Path $fj 'spazio.json')).Parziale, ($null -eq $script:DatiOccupazione)) 'False|True'
Remove-Item -LiteralPath (Join-Path $fj 'spazio.json')
[void](Show-Occupazione *>&1)
Check 'misura a meta'' senza altre: si usa' ('{0}|{1}' -f (Import-Occupazione -File (Join-Path $fj 'spazio.json')).Parziale, $script:DatiOccupazione.Parziale) 'True|True'
. (Join-Path $Radice 'lib\Disco.ps1')
Set-Content -LiteralPath (Join-Path $fj 'spazio.json') -Value '{ rovinato'
Check 'un file rovinato si ignora' ($null -eq (Import-Occupazione -File (Join-Path $fj 'spazio.json'))) $true
Set-Content -LiteralPath $script:TB_STORICO -Value @('1|2|3', ('{0}|5000|4' -f [long]((Get-Date).ToUniversalTime().AddDays(-9.5) - [datetime]'1970-01-01').TotalSeconds))
$u = Get-UltimaAnalisi -File $script:TB_STORICO
Check 'ultima analisi' ('{0}|{1}|{2}' -f $u.Giorni, $u.Liberi, $u.Avvisi) '9|5000|4'
$script:TB_STORICO = $storicoPrima
Remove-Item -LiteralPath $fj -Recurse -Force -ErrorAction SilentlyContinue
Check 'preposizione con le percentuali' ((8, 45, 80, 84, 89, 90, 11 | ForEach-Object { Format-Al $_ }) -join ' ') "all'8% al 45% all'80% all'84% all'89% al 90% all'11%"

# ------------------------------------------------------------
Titolo 'SFC e DISM: il resoconto di Windows in parole'
$cbs = @'
2026-12-02 15:35:09, Info                  CBS    Checking System Update Readiness.
2026-12-02 15:35:09, Info                  CBS    (p)	CSI Payload Corrupt	(w)	(Fixed)	amd64_microsoft-windows-shell-controlcenter_31bf_10.0.26100.1591_none_b30a\StudioEffects.xaml
2026-12-02 15:35:09, Info                  CBS    (p)	CSI Payload Corrupt	(n)			amd64_microsoft-windows-smbdirect_31bf_10.0.26100.9818_none_e5fb\r\smbdirect.sys
2026-12-02 15:35:09, Info                  CBS    Repair failed: Missing replacement payload.
2026-12-02 15:35:09, Info                  CBS    Summary:
2026-12-02 15:35:09, Info                  CBS    Total Detected Corruption:	98
2026-12-02 15:35:09, Info                  CBS    Total Repaired Corruption:	97
'@
$e = Get-EsitoDism $cbs
Check 'DISM: trovati, riparati, rimasti' ('{0}|{1}|{2}' -f $e.Trovati, $e.Riparati, ($e.Restano -join ',')) '98|97|smbdirect.sys'
Check 'DISM: nessun resoconto' ($null -eq (Get-EsitoDism 'altro')) $true
$sano = "x CSI 1 [SR] Verifying 28 components`r`nx CSI 2 [SR] Verify complete`r`nx CSI 3 [SR] Repairing 0 components`r`nx CSI 4 [SR] Repair complete"
$e = Get-EsitoSfc $sano
Check 'SFC: tutto a posto' ('{0}|{1}' -f $e.Riparati.Count, $e.Restano.Count) '0|0'
# Righe della documentazione Microsoft.
$e = Get-EsitoSfc ($sano + "`r`nx [SR] Cannot repair member file [l:14{7}]""url.dll"" of Microsoft-Windows-IE-WinsockAutodialStub, Version = 6.0`r`nx [SR] Repairing corrupted file [ml:520{260},l:36{18}]""\??\C:\Windows\inf""[l:18{9}]""netnb.inf"" from store`r`nx [SR] Cannot repair member file [l:18{9}]""netnb.inf"" of Netnb")
Check 'SFC: riparati e rimasti' ('{0}|{1}' -f ($e.Riparati -join ','), ($e.Restano -join ',')) 'netnb.inf|url.dll'
Check 'SFC: nessun resoconto' ($null -eq (Get-EsitoSfc 'altro')) $true
$cbsVero = $script:CbsLog
$script:CbsLog = Join-Path $env:TEMP ('tb_cbs_{0}.log' -f $PID)
Set-Content -LiteralPath $script:CbsLog -Value 'Total Detected Corruption: 5' -Encoding ASCII
$da = Get-PosizioneCbs
Add-Content -LiteralPath $script:CbsLog -Value 'Total Detected Corruption: 0' -Encoding ASCII
Check 'si legge solo cio'' che si e'' aggiunto' (Get-EsitoDism (Read-CbsDa -Posizione $da)).Trovati 0
Set-Content -LiteralPath $script:CbsLog -Value 'nuovo' -Encoding ASCII
Check 'registro ricominciato da capo' (Read-CbsDa -Posizione $da).Trim() 'nuovo'
Remove-Item -LiteralPath $script:CbsLog -Force
Check 'registro assente: nessun errore' (Read-CbsDa -Posizione 0) ''
$script:CbsLog = $cbsVero
Check 'codici di Windows riconoscibili' (Format-CodiceUscita -2146498283) '0x800F0915'

# ------------------------------------------------------------
Titolo 'Monitor: dalle letture ai consumi'
$proc = { param($Id, $Nome, $Cpu, $Io, $Ora, $Ram = 100) @{ Id = $Id; Nome = $Nome; Cpu = [double]$Cpu; Io = [double]$Io; Ora = [double]$Ora; Ram = [long]$Ram } }
$prima = @{ 0 = (& $proc 0 'Idle' 0 0 0); 5 = (& $proc 5 'chrome' 0 0 0); 6 = (& $proc 6 'chrome' 0 0 0); 7 = (& $proc 7 'vecchio' 9e9 0 0) }
$dopo  = @{ 0 = (& $proc 0 'Idle' 3e7 0 1e7); 5 = (& $proc 5 'chrome' 5e6 2e6 1e7); 6 = (& $proc 6 'chrome' 3e6 0 1e7 50); 7 = (& $proc 7 'nuovo' 4e6 0 1e7) }
$c = Get-ConsumiProgrammi -Prima $prima -Dopo $dopo -Processori 4
Check 'uso del processore' $c.Cpu 25
Check 'le istanze si sommano' ('{0}|{1}|{2}|{3}' -f $c.Programmi['chrome'].Istanze, $c.Programmi['chrome'].Cpu, $c.Programmi['chrome'].Ram, $c.Programmi['chrome'].Disco) '2|20|150|2000000'
Check 'numero di processo riusato: nessun consumo inventato' $c.Programmi['nuovo'].Cpu 0
Check 'prima lettura: processore non ancora noto' ($null -eq (Get-ConsumiProgrammi -Prima @{} -Dopo $dopo -Processori 4).Cpu) $true
$v = Get-ConsumiGrafica -Prima @{ 'pid_5_a_eng_0' = @{ Tempo = 0; Ora = 0 }; 'pid_6_a_eng_0' = @{ Tempo = 0; Ora = 0 }; 'pid_5_a_eng_1' = @{ Tempo = 0; Ora = 0 } } `
                        -Dopo @{ 'pid_5_a_eng_0' = @{ Tempo = 20; Ora = 100 }; 'pid_6_a_eng_0' = @{ Tempo = 30; Ora = 100 }; 'pid_5_a_eng_1' = @{ Tempo = 10; Ora = 100 } }
Check 'scheda grafica: conta il motore piu'' impegnato' ('{0}|{1}' -f $v.Totale, $v.PerId[5]) '50|20'

Check 'dall''accensione: il contatore del processo e'' gia'' il totale' ('{0}|{1}' -f $c.Programmi['chrome'].CpuTot, $c.Programmi['chrome'].DiscoTot) '0,8|2000000'.Replace(',', [Globalization.CultureInfo]::CurrentCulture.NumberFormat.NumberDecimalSeparator)
$st = New-StatoMonitor
Check 'dall''accensione: totali di Windows plausibili' ([ToolboxNativo.Sistema]::InFunzione() -gt 1 -and [ToolboxNativo.Sistema]::Usati() -gt 0 -and [ToolboxNativo.Sistema]::Usati() -le [ToolboxNativo.Sistema]::InFunzione() * [Environment]::ProcessorCount * 1.5 -and [ToolboxNativo.Sistema]::PiccoMemoria() -gt 200MB) $true
Remove-CimSession $st.Sessione
Check 'da quanto e'' acceso' (Format-Acceso @{ Avvio = (Get-Date).AddHours(-53); InFunzione = 16.5 * 3600 }) 'Il PC e'' acceso da 2 giorni, di cui 16 ore e 30 minuti in funzione e il resto in sospensione.'
Check 'acceso da poco, mai sospeso' (Format-Acceso @{ Avvio = (Get-Date).AddMinutes(-40); InFunzione = 2400 }) 'Il PC e'' acceso da 40 minuti.'

. (Join-Path $PSScriptRoot 'Scene.ps1')
$sto = New-Object System.Collections.ArrayList; $o0 = Get-Date
for ($i = 1500; $i -ge 0; $i--) { [void]$sto.Add(@{ Ora = $o0.AddSeconds(-2 * $i) }) }
Limit-StoriaMonitor $sto
Check 'storia lunga: mezz''ora in poche letture' ('{0}|{1}' -f ($sto.Count -lt 200), [math]::Round(($sto[$sto.Count - 1].Ora - $sto[0].Ora).TotalMinutes)) 'True|30'
$j = Get-GiudizioMonitor -Storia (Get-StoriaEsempio -Caso 'memoria')
Check 'memoria piena: chi e perche''' ($j.Risorsa -eq 'Ram' -and $j.Testo -match 'Google Chrome ne occupa 5,9|Google Chrome ne occupa 5.9') $true
Check 'PC tranquillo' (Get-GiudizioMonitor -Storia (Get-StoriaEsempio -Caso 'tranquillo')).Bene $true
Check 'connessione lenta' (Get-GiudizioMonitor -Storia (Get-StoriaEsempio -Caso 'rete')).Risorsa 'Rete'
$picco = Get-StoriaEsempio -Caso 'tranquillo'; $picco[-1].Cpu = 99
Check 'un picco di un istante non e'' un problema' (Get-GiudizioMonitor -Storia $picco).Bene $true
$picco[-8..-1] | ForEach-Object { $_.Cpu = 99 }
Check 'processore al limite da alcuni secondi' ('{0}|{1}' -f (Get-GiudizioMonitor -Storia $picco).Risorsa, (Get-GiudizioMonitor -Storia $picco).Titolo) 'Cpu|Il processore e'' al limite da circa 10 secondi'
Check 'durate leggibili' ((3, 45, 60, 125, 119 | ForEach-Object { Format-Tempo $_ }) -join '; ') '5 minuti; 45 minuti; 1 ora; 2 ore e 5 minuti; 2 ore'

# ------------------------------------------------------------
Titolo 'Monitor: il registratore'
$f = Join-Path $env:TEMP ('tb_risorse_{0}.csv' -f $PID)
$c1 = @{ Ora = (Get-Date).Date.AddHours(9); Cpu = 12.5; Ram = 50; Disco = 0; Giu = 1234567.75; Su = 0.5; Gpu = $null }
$c1.Ora = (Get-Date).AddMinutes(-2)
$c2 = $c1.Clone(); $c2.Ora = (Get-Date).AddHours(-30)
$c3 = $c1.Clone(); $c3.Ora = (Get-Date).AddMinutes(-1)
Set-Content -LiteralPath $f -Encoding ASCII -Value @((Format-RigaRegistro $c2), (Format-RigaRegistro $c1), (Format-RigaRegistro $c3), 'riga;rotta', '2026-12-03T10:00:00;1;2;3;4;5', '2026-12-03T10:00:00;1;x;3;4;5;6')
$p = Import-Registro -File $f
Check 'righe valide lette, rotte saltate' $p.Count 3
Check 'numeri e valori assenti conservati' ('{0}|{1}|{2}|{3}' -f ($p[1].Cpu -eq 12.5), ($p[1].Giu -eq 1234567.75), ($null -eq $p[1].Gpu), $p[1].Registrato) 'True|True|True|True'
Check 'solo le ultime 24 ore' (Import-Registro -File $f -Da (Get-Date).AddHours(-24)).Count 2
Limit-Registro -File $f
Check 'il file tiene al massimo 24 ore' (Import-Registro -File $f).Count 2
Remove-Item -LiteralPath $f -Force
Check 'file assente: nessuna lettura' (Import-Registro -File $f).Count 0
# Il registratore vero, con letture ravvicinate su un file di prova.
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Radice 'Registra.ps1') -File $f -Secondi 1 -Letture 2
$p = Import-Registro -File $f
Check 'Registra.ps1 scrive letture leggibili' ('{0}|{1}' -f $p.Count, (@($p | Where-Object { $_.Cpu -ge 0 -and $_.Ram -gt 0 }).Count)) '2|2'
Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
# L'attivita' si prova davvero solo su GitHub (Reale.ps1): qui si
# controlla che la descrizione dica cio' che serve.
$x = [xml](Get-XmlRegistratore -Radice 'C:\Prove & co' -Utente 'PC\prova')
$imp = $x.Task.Settings
Check 'attivita'': ricomincia a ogni accesso, senza limiti, anche a batteria' ('{0}|{1}|{2}|{3}' -f $imp.MultipleInstancesPolicy, $imp.ExecutionTimeLimit, $imp.DisallowStartIfOnBatteries, $imp.StopIfGoingOnBatteries) 'StopExisting|PT0S|false|false'
Check 'attivita'': senza finestre, per il solo utente' ('{0}|{1}|{2}' -f $x.Task.Principals.Principal.LogonType, $x.Task.Principals.Principal.UserId, $x.Task.Triggers.LogonTrigger.UserId) 'S4U|PC\prova|PC\prova'
Check 'attivita'': percorso con caratteri speciali' ($x.Task.Actions.Exec.Arguments -like '*-File "C:\Prove & co\Registra.ps1"') $true
$ora = [datetime]'2026-12-03 18:00'
Check 'scala del grafico' ('{0}; {1}; {2}; {3}' -f (Format-AsseMonitor 1 2 $ora), (Format-AsseMonitor 15 30 $ora), (Format-AsseMonitor 180 360 $ora), (Format-AsseMonitor 360 360 $ora)) '1 minuto fa; 15 minuti fa; 15:00; 12:00'

# ------------------------------------------------------------
Titolo 'Finestra: ogni scena, due temi, due misure'
$logFin = Join-Path $env:TEMP ('tb_finestra_{0}.log' -f $PID)
$radFin = Join-Path $env:TEMP ('tb_finestra_{0}' -f $PID)
foreach ($giro in @(@('scuro', 1240, 800), @('chiaro', 936, 600))) {
    $guai = @()
    foreach ($scena in $script:NomiScene) {
        try {
            $foglio = New-Scena -Nome $scena -Radice $Radice -Tema $giro[0] -Larghezza $giro[1] -Altezza $giro[2]
            $guai += @(Get-TestiTagliati $foglio | ForEach-Object { "$scena $_" })
        } catch { $guai += ('{0}: {1} {2}' -f $scena, $_.Exception.Message, $_.InvocationInfo.PositionMessage) }
    }
    Check ('tema {0}, {1}x{2}: {3} scene senza errori ne'' testi tagliati' -f $giro[0], $giro[1], $giro[2], $script:NomiScene.Count) ($guai -join ' ; ') ''
}

# ------------------------------------------------------------
Titolo 'Finestra: comandi'
try {
    $foglio = New-Scena -Nome 'inizio' -Radice $Radice
    $s = $script:Sync
    Check 'tutte le operazioni in elenco' @($s.Caselle.Values | Where-Object { $_ }).Count @(Get-AllTask).Count
    $inGruppi = @($s.IdsGruppo.Values | ForEach-Object { $_ })
    Check 'ogni operazione sta in un solo gruppo' ('{0}|{1}' -f $inGruppi.Count, @($inGruppi | Select-Object -Unique).Count) ('{0}|{0}' -f @(Get-AllTask).Count)
    Check 'nomi con gli accenti' ([string]$s.Caselle['maint_retrim'].Content.Text) "Ottimizzazione unit$aAcc (TRIM per SSD)"

    $s.TxtCerca.Text = 'UNITA'
    Check 'la ricerca ignora accenti e maiuscole' $s.Elenco.FindName('Riga_maint_retrim').Visibility 'Visible'
    Check 'la ricerca nasconde il resto' $s.Elenco.FindName('Cat_Rete').Visibility 'Collapsed'
    $s.TxtCerca.Text = 'zzz'
    Check 'nessun risultato: lo dice' $s.Elenco.FindName('NessunaTrovata').Visibility 'Visible'
    $s.TxtCerca.Text = ''

    Invoke-AzioneGui 'preset:Nessuna'
    Check 'deseleziona tutto' ('{0}|{1}' -f @(Get-SelezioneGui).Count, $s.BtnEsegui.IsEnabled) '0|False'
    Invoke-AzioneGui 'gruppo:Rete_Riavvio'
    Check 'il titolo del gruppo lo sceglie tutto' ('{0}|{1}' -f @(Get-SelezioneGui).Count, $s.CaselleGruppo['Rete_Riavvio'].IsChecked) '3|True'
    Check 'il riavvio e'' annunciato' ($s.TxtStato.Text -match 'poi serve il riavvio') $true
    $s.Caselle['net_winsock'].IsChecked = $false; Invoke-AzioneGui 'operazione:net_winsock'
    Check 'gruppo scelto in parte' ($null -eq $s.CaselleGruppo['Rete_Riavvio'].IsChecked) $true
    Invoke-AzioneGui 'gruppo:Rete_Riavvio'; Invoke-AzioneGui 'gruppo:Rete_Riavvio'
    Check 'parziale, tutto, niente' @(Get-SelezioneGui).Count 0
    Invoke-AzioneGui 'preset:Consigliata'
    Check 'selezione consigliata' @(Get-SelezioneGui).Count 8
    $s.ChkSimula.IsChecked = $true; Invoke-AzioneGui 'simula'
    Check 'il pulsante dice che simula' ('{0}|{1}' -f $s.TxtEsegui.Text, $s.ChkRipristino.IsEnabled) 'Simula 8 operazioni|False'

    # Ogni rimedio proposto deve portare a un'azione che esiste.
    $rotti = @()
    foreach ($k in $script:Rimedi.Keys) {
        $az, $par = $script:Rimedi[$k][1] -split ':', 2
        if ($sorgGui -notmatch "(?m)^        '$az'\s+\{") { $rotti += "$k azione $az" }
        if ($az -eq 'aggiungi' -and -not (Get-Task -Id $par) -and @(Get-TaskSet -Nome $par).Count -eq 0) { $rotti += "$k insieme $par" }
    }
    Check 'ogni rimedio porta da qualche parte' ($rotti -join ', ') ''
    $sorgCon = Get-Content -LiteralPath (Join-Path $Radice 'lib\ConsoleUI.ps1') -Raw
    $senza = @([regex]::Matches($sorgCon, "Add-Avviso \`$avvisi '([a-z]+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique | Where-Object { -not $script:Rimedi.ContainsKey($_) })
    Check 'avvisi senza rimedio: solo quelli voluti' ($senza -join ' ') 'nessuno riavvio'

    Check 'testo ostile reso innocuo' ((ConvertFrom-XamlGui ('<TextBlock Text="' + (Get-TestoXaml '{Binding X}<Button/>"&' -Grezzo) + '"/>')).Text) '{Binding X}<Button/>"&'
    Check 'durata vera: un numero solo' ((3.14, 92.2, 1832.5, 5000 | ForEach-Object { (Format-DurataVera $_) -replace [char]0xA0, ' ' }) -join '; ') ('{0:N1} s; 2 min; 31 min; 1 h 23 min' -f 3.14)
    Check 'percorso accorciato in mezzo' (Format-Percorso 'C:\una\cartella\molto\lunga\che\non\ci\sta\proprio\nome del file.zip' 40) 'C:\...\ci\sta\proprio\nome del file.zip'

    # Giro completo dal thread di lavoro alle schede, in simulazione.
    New-Item -ItemType Directory -Path (Join-Path $radFin 'logs') -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $Radice 'lib') -Destination $radFin -Recurse
    $s.Radice = $radFin; $s.LogPath = $logFin
    $attendi = { param($Sec) $scade = (Get-Date).AddSeconds($Sec); while ($s.InCorso -and (Get-Date) -lt $scade) { Start-Sleep -Milliseconds 50; Update-OutputGui } }
    Start-LavoroGui -Modo 'task' -Ids @('clean_wer','net_flushdns')
    Check 'durante il lavoro: solo Interrompi' ('{0}|{1}|{2}' -f $s.BtnInterrompi.Visibility, $s.BtnEsegui.Visibility, $s.Caselle['clean_wer'].IsEnabled) 'Visible|Collapsed|False'
    Start-LavoroGui -Modo 'analisi' -Rapida
    Check 'un secondo lavoro non parte' $s.Modo 'task'
    & $attendi 90
    Check 'il lavoro finisce' ('{0}|{1}' -f $s.InCorso, $s.Fase) 'False|fine'
    Check 'un esito per operazione' ((@($s.Esiti.Keys | Sort-Object) | ForEach-Object { $_ + '=' + $s.Esiti[$_].Esito }) -join ' ') 'clean_wer=OK net_flushdns=OK'
    Check 'la simulazione lascia le misure' ($s.Misure.ContainsKey('clean_wer')) $true
    Check 'il report arriva alla finestra' ($s.Report.Count -gt 0) $true
    $html = Join-Path $radFin 'report.html'
    $null = Export-ReportFinestra -Percorso $html
    Check 'report esportato con il contenuto' ((Get-Content -LiteralPath $html -Raw -Encoding UTF8) -match 'Riepilogo') $true

    # Lo stesso giro senza simulazione, con operazioni di prova che
    # toccano solo una cartella creata qui.
    $s.ChkSimula.IsChecked = $false
    $sabbia = Join-Path $radFin 'sabbia'
    New-Item -ItemType Directory -Path $sabbia -Force | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $sabbia 'uno.bin'), (New-Object byte[] 2000000))
    $finte = @"

`$script:TaskRegistry += @{ Id = 'prova_pulizia'; Nome = 'Pulizia di prova'; Categoria = 'Pulizia'; Livello = 'Sicuro'; Stima = 1; Descrizione = 'x'; Azione = { param(`$c) Clear-FolderContent -Path '$sabbia' -Ctx `$c -Etichetta 'prova' } }
`$script:TaskRegistry += @{ Id = 'prova_guasto'; Nome = 'Guasto di prova'; Categoria = 'Pulizia'; Livello = 'Sicuro'; Stima = 1; Descrizione = 'x'; Azione = { param(`$c) throw 'guasto voluto' } }
`$script:TaskRegistry += @{ Id = 'prova_lenta'; Nome = 'Lenta di prova'; Categoria = 'Rete'; Livello = 'Sicuro'; Stima = 1; Descrizione = 'x'; Azione = { param(`$c) Start-Sleep -Milliseconds 1500 } }
"@
    Add-Content -LiteralPath (Join-Path $radFin 'lib\Tasks.ps1') -Value $finte -Encoding ASCII
    $registroVero = $script:TaskRegistry
    . ([scriptblock]::Create($finte))
    $s.Misure['prova_pulizia'] = New-EsitoEsempio -MB 2
    $pulPrima = @($s.Occupazione.Gruppi | Where-Object { $_.Chiave -eq 'pul' })[0]
    $pulPrima.Voci = @($pulPrima.Voci) + [pscustomobject]@{ Nome = 'Pulizia di prova'; Byte = [long]2000000; File = [long]0; Id = 'prova_pulizia' }
    $pulPrima.Byte += 2000000; $quanti = $pulPrima.Byte
    Start-LavoroGui -Modo 'task' -Ids @('prova_pulizia','prova_guasto')
    & $attendi 60
    Check 'esecuzione vera: il file e'' cancellato' (Test-Path -LiteralPath (Join-Path $sabbia 'uno.bin')) $false
    Check 'esecuzione vera: byte liberati' $s.Esiti['prova_pulizia'].Byte 2000000
    Check 'operazione fallita: esito e motivo' ('{0}|{1}' -f $s.Esiti['prova_guasto'].Esito, $s.Esiti['prova_guasto'].Errori[0]) 'FALLITO|guasto voluto'
    Check 'la misura superata si dimentica' $s.Misure.ContainsKey('prova_pulizia') $false
    Check 'cio'' che e'' pulito non e'' piu'' da pulire' ($quanti - $pulPrima.Byte) 2000000
    Start-LavoroGui -Modo 'task' -Ids @('prova_lenta','prova_pulizia')
    while ($s.OpCorrente -ne 'prova_lenta' -and $s.InCorso) { Start-Sleep -Milliseconds 50; Update-OutputGui }
    Invoke-AzioneGui 'interrompi'
    & $attendi 60
    Check 'Interrompi: finisce quella in corso e si ferma' ('{0}|{1}' -f (@($s.Esiti.Keys) -join ','), $s.Fase) 'prova_lenta|fine'
    $script:TaskRegistry = $registroVero
    Invoke-AzioneGui 'nuova'
    Check 'nuova selezione: si riparte dalla scelta' $s.Fase 'scelta'

    Start-LavoroGui -Modo 'analisi' -Rapida
    & $attendi 180
    Check 'analisi rapida: i controlli arrivano voce per voce' ($s.Analisi -and @($s.Analisi.Controlli).Count -ge 6 -and $s.Analisi.Rapida) $true
    Check 'analisi rapida: la scheda la mostra' ($s.Pagina.Content -and $s.Scheda -eq 'analisi' -and -not $s.InCorso) $true
    Check 'ultima analisi aggiornata' $s.UltimaAnalisi.Giorni 0

    # Monitor vero: comincia prima che si apra la schermata.
    Start-MonitorGui
    $scade = (Get-Date).AddSeconds(60)
    while ($s.MonStoria.Count -lt 1 -and -not $s.MonErrore -and (Get-Date) -lt $scade) { Start-Sleep -Milliseconds 100; Update-OutputGui }
    Check 'monitor: raccoglie anche a schermata chiusa' ('{0}|{1}|{2}' -f ($s.MonStoria.Count -ge 1), $s.Monitor, $s.MonErrore) 'True|False|'
    $vera = ${function:Get-Registratore}
    function Get-Registratore { param($Radice) @{ Acceso = $false; Spostato = $false; Admin = $true } }
    Invoke-AzioneGui 'monitor'
    ${function:Get-Registratore} = $vera
    Check 'monitor: da amministratore il registratore si puo'' accendere subito' $s.MonPezzi.FindName('G_reg').IsEnabled $true
    Check 'monitor: la storia c''e'' gia'' quando si apre' ($s.MonPezzi.FindName('V_titolo').Text -notmatch 'Lettura') $true
    Check 'monitor: parte dal conto dall''accensione' ($s.MonPezzi.FindName('P_acceso').IsChecked -or -not (Get-GiudizioMonitor -Storia $s.MonStoria).Bene) $true
    Invoke-AzioneGui 'periodo:adesso'
    Check 'monitor: si passa ad adesso' ('{0}|{1}' -f $s.MonPezzi.FindName('P_adesso').IsChecked, $s.MonPezzi.FindName('P_acceso').IsChecked) 'True|False'
    $scade = (Get-Date).AddSeconds(60)
    while ($s.MonStoria.Count -lt 2 -and -not $s.MonErrore -and (Get-Date) -lt $scade) { Start-Sleep -Milliseconds 100; Update-OutputGui }
    Check 'monitor: arrivano le letture' ('{0}|{1}' -f ($s.MonStoria.Count -ge 2), $s.MonErrore) 'True|'
    Check 'monitor: un giudizio in parole' ($s.MonPezzi.FindName('V_titolo').Text.Length -gt 5 -and $s.MonPezzi.FindName('V_titolo').Text -notmatch 'Lettura') $true
    foreach ($r in $script:Risorse.Keys) { Invoke-AzioneGui "risorsa:$r" }
    Check 'monitor: si passa da una risorsa all''altra' $s.MonRisorsa 'Gpu'
    # Un testo che si accorcia non deve far risalire la pagina.
    $v = @{ V = $s.MonPezzi.FindName('V') }; $vt = $s.MonPezzi.FindName('V_testo')
    $vt.Text = 'parola ' * 200; Lock-AltezzeMonitor -Elementi $v -Vista 'a' -Chiave 'Prova' -Radice $s.MonPezzi; $alta = $v.V.ActualHeight
    $vt.Text = 'corto';         Lock-AltezzeMonitor -Elementi $v -Vista 'a' -Chiave 'Prova' -Radice $s.MonPezzi; $ferma = $v.V.ActualHeight
    Lock-AltezzeMonitor -Elementi $v -Vista 'b' -Chiave 'Prova' -Radice $s.MonPezzi
    Check 'monitor: la pagina non salta, si riadatta cambiando vista' ('{0}|{1}' -f ($alta -gt 60 -and $ferma -eq $alta), ($v.V.ActualHeight -lt $alta)) 'True|True'
    # Dopo lo standby una lettura puo' restare bloccata senza errori:
    # il lettore che non da' segni di vita va sostituito.
    $bloccato = $s.MonLavoro; $s.MonVivo = [DateTime]::UtcNow.AddMinutes(-5)
    Update-MonitorGui
    Check 'monitor: un lettore bloccato viene sostituito' ($s.MonLavoro -and -not [object]::ReferenceEquals($bloccato, $s.MonLavoro)) $true
    $da = Get-Date; $scade = $da.AddSeconds(60)
    while (($s.MonStoria[$s.MonStoria.Count - 1].Ora -le $da -or -not $bloccato.Handle.IsCompleted) -and (Get-Date) -lt $scade) { Start-Sleep -Milliseconds 100; Update-OutputGui }
    Check 'monitor: le letture riprendono e il vecchio lettore finisce' ('{0}|{1}' -f ($s.MonStoria[$s.MonStoria.Count - 1].Ora -gt $da), $bloccato.Handle.IsCompleted) 'True|True'
    Invoke-AzioneGui 'monitor'
    $s.MonStoria[$s.MonStoria.Count - 1].Ora = (Get-Date).AddHours(-2)
    Invoke-AzioneGui 'monitor'
    Check 'monitor: una lettura vecchia non passa per attuale' ('{0}|{1}' -f ($s.MonPezzi.FindName('V_titolo').Text -match 'Lettura'), ($null -eq $s.MonLato.Content)) 'True|True'
    Invoke-AzioneGui 'monitor'
    Check 'monitor: chiudendo la schermata continua' ('{0}|{1}' -f ($null -ne $s.MonLavoro), $s.MonFerma) 'True|False'
    Stop-MonitorGui
    $scade = (Get-Date).AddSeconds(90)
    while (($s.MonLavoro -or $s.StatoLavoro) -and (Get-Date) -lt $scade) { Start-Sleep -Milliseconds 100; Update-OutputGui }
    Check 'monitor: chiudendo il programma si ferma' ('{0}|{1}|{2}' -f ($null -eq $s.MonLavoro), $s.Monitor, $s.Corpo.Visibility) 'True|False|Visible'
    Check 'stato del sistema letto' (@($s.StatoSistema.Voci).Count -ge 3) $true
} catch {
    Ko ('finestra: ' + $_.Exception.Message + ' ' + $_.InvocationInfo.PositionMessage)
} finally {
    Remove-Item -LiteralPath $logFin -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $radFin) { [System.IO.Directory]::Delete($radFin, $true) }
}

# ------------------------------------------------------------
Write-Host ''
Write-Host '============================================'
Write-Host ("  superati: $script:Pass    falliti: $script:Fail")
Write-Host '============================================'
Write-Host ''
if ($script:Fail -gt 0) { exit 1 }
exit 0
