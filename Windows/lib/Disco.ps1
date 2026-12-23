# ============================================================
#   Disco.ps1 - quanto spazio si usa e chi lo occupa
#
#   Solo lettura. Una sola visita del disco risponde a tutte le
#   domande: quanto pesa una cartella, quali sono i file piu'
#   grandi, che cosa occupa il disco di sistema.
#
#   La visita e' scritta in C# perche' in PowerShell ogni file
#   costa un oggetto: su una cartella personale da due milioni di
#   file i 30 secondi previsti scadevano a meta', e il risultato
#   era parziale. Cosi' il disco intero richiede meno tempo.
# ============================================================

Set-StrictMode -Version 1.0

# ------------------------------------------------------------
#   Visita di un albero di cartelle
#
#   FindFirstFileEx restituisce nome, dimensione, attributi e tipo
#   di collegamento in una sola chiamata, e con il prefisso \\?\
#   accetta percorsi piu' lunghi di 260 caratteri.
#   https://learn.microsoft.com/windows/win32/api/fileapi/nf-fileapi-findfirstfileexw
#
#   - Junction e link simbolici non si seguono: porterebbero fuori
#     dalla cartella, o conterebbero due volte gli stessi file.
#     Le cartelle di OneDrive hanno un altro tipo di collegamento
#     e si visitano.
#   - I file "solo nel cloud" non occupano spazio sul disco.
#   - "cartelle" sono i punti in cui dividere il totale: ogni file
#     va nella piu' vicina fra quelle che lo contengono.
# ------------------------------------------------------------
$script:CodiceDisco = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

namespace ToolboxNativo {

public sealed class FileGrande {
    public string Percorso;
    public long Byte;
    public DateTime Modificato;
}

public sealed class Misura {
    public long Totale;
    public Dictionary<string, long> Byte = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
    public Dictionary<string, long> File = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
    public List<FileGrande> Grandi = new List<FileGrande>();
    public bool Parziale;
    public double Secondi;
    public long Ultimo;     // creazione o modifica piu' recente, come FILETIME
}

public static class Disco {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Dati {
        public uint Attributi;
        public uint Creato1, Creato2, Letto1, Letto2, Scritto1, Scritto2;
        public uint DimAlta, DimBassa;
        public uint Tag, Riservato;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Nome;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Corto;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindFirstFileExW(string nome, int livello, out Dati dati, int ricerca, IntPtr filtro, int opzioni);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool FindNextFileW(IntPtr h, out Dati dati);
    [DllImport("kernel32.dll")]
    static extern bool FindClose(IntPtr h);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    static extern int SHGetKnownFolderPath([MarshalAs(UnmanagedType.LPStruct)] Guid id, uint opzioni, IntPtr utente, out IntPtr percorso);

    const uint CARTELLA = 0x10, COLLEGAMENTO = 0x400;
    const uint SOLO_CLOUD = 0x400000 | 0x40000 | 0x1000;   // RecallOnDataAccess, RecallOnOpen, Offline
    const uint JUNCTION = 0xA0000003, SIMBOLICO = 0xA000000C;

    struct Nodo { public string P; public int B; }

    sealed class Lavoro {
        public Stack<Nodo> Pila = new Stack<Nodo>();
        public int Attivi;
        public volatile bool Ferma;
    }

    public static string CartellaNota(Guid id) {
        IntPtr p = IntPtr.Zero;
        try { return SHGetKnownFolderPath(id, 0, IntPtr.Zero, out p) == 0 ? Marshal.PtrToStringUni(p) : null; }
        finally { if (p != IntPtr.Zero) Marshal.FreeCoTaskMem(p); }
    }

    public static Task<Misura> Avvia(string radice, string[] cartelle, string radiceGrandi, long soglia, int secondiMax, bool ancheCloud) {
        return Task.Factory.StartNew(() => Esegui(radice, cartelle, radiceGrandi, soglia, secondiMax, ancheCloud),
                                     CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);
    }

    public static Misura Esegui(string radice, string[] cartelle, string radiceGrandi, long soglia, int secondiMax, bool ancheCloud) {
        var orologio = Stopwatch.StartNew();
        radice = Pulisci(radice);
        var nomi = new List<string>(); nomi.Add(radice);
        var indice = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        indice[radice] = 0;
        int piuLunga = 0;
        foreach (string c in cartelle ?? new string[0]) {
            string p = Pulisci(c);
            if (p.Length == 0 || indice.ContainsKey(p)) continue;
            indice[p] = nomi.Count; nomi.Add(p);
            if (p.Length > piuLunga) piuLunga = p.Length;
        }
        string grandi = radiceGrandi == null ? null : Pulisci(radiceGrandi) + "\\";

        var lavoro = new Lavoro();
        lavoro.Pila.Push(new Nodo { P = radice, B = 0 });
        var ris = new Misura();
        var somme = new long[nomi.Count]; var conti = new long[nomi.Count];

        int n = Math.Max(1, Math.Min(4, Environment.ProcessorCount));
        var fili = new Thread[n];
        for (int i = 0; i < n; i++) {
            fili[i] = new Thread(() => {
                var byteMiei = new long[nomi.Count]; var fileMiei = new long[nomi.Count];
                var grandiMiei = new List<FileGrande>(); var figli = new List<Nodo>(); long ultimo = 0;
                while (true) {
                    Nodo nodo;
                    lock (lavoro) {
                        while (lavoro.Pila.Count == 0 && lavoro.Attivi > 0 && !lavoro.Ferma) Monitor.Wait(lavoro, 100);
                        if (lavoro.Ferma || lavoro.Pila.Count == 0) { Monitor.PulseAll(lavoro); break; }
                        nodo = lavoro.Pila.Pop(); lavoro.Attivi++;
                    }
                    figli.Clear();
                    try { Visita(nodo, indice, piuLunga, grandi, soglia, ancheCloud, byteMiei, fileMiei, grandiMiei, figli, ref ultimo); }
                    catch { }
                    if (secondiMax > 0 && orologio.Elapsed.TotalSeconds > secondiMax) { ris.Parziale = true; lavoro.Ferma = true; }
                    lock (lavoro) {
                        foreach (Nodo f in figli) lavoro.Pila.Push(f);
                        lavoro.Attivi--;
                        Monitor.PulseAll(lavoro);
                    }
                }
                lock (ris) {
                    for (int k = 0; k < somme.Length; k++) { somme[k] += byteMiei[k]; conti[k] += fileMiei[k]; }
                    ris.Grandi.AddRange(grandiMiei);
                    if (ultimo > ris.Ultimo) ris.Ultimo = ultimo;
                }
            });
            fili[i].IsBackground = true;
            fili[i].Start();
        }
        foreach (Thread f in fili) f.Join();

        for (int k = 0; k < somme.Length; k++) { ris.Byte[nomi[k]] = somme[k]; ris.File[nomi[k]] = conti[k]; ris.Totale += somme[k]; }
        ris.Grandi.Sort((x, y) => y.Byte.CompareTo(x.Byte));
        if (ris.Grandi.Count > 50) ris.Grandi.RemoveRange(50, ris.Grandi.Count - 50);
        ris.Secondi = orologio.Elapsed.TotalSeconds;
        return ris;
    }

    static string Pulisci(string p) { return (p ?? "").TrimEnd('\\'); }

    static void Visita(Nodo nodo, Dictionary<string, int> indice, int piuLunga, string grandi, long soglia, bool ancheCloud,
                       long[] somme, long[] conti, List<FileGrande> trovati, List<Nodo> figli, ref long ultimo) {
        Dati d;
        string prefisso = nodo.P.StartsWith("\\\\") ? "" : "\\\\?\\";
        IntPtr h = FindFirstFileExW(prefisso + nodo.P + "\\*", 1, out d, 0, IntPtr.Zero, 2);
        if (h == new IntPtr(-1)) return;
        try {
            do {
                if (d.Nome == "." || d.Nome == "..") continue;
                ultimo = Math.Max(ultimo, Math.Max(((long)d.Creato2 << 32) | d.Creato1, ((long)d.Scritto2 << 32) | d.Scritto1));
                if ((d.Attributi & CARTELLA) != 0) {
                    if ((d.Attributi & COLLEGAMENTO) != 0 && (d.Tag == JUNCTION || d.Tag == SIMBOLICO)) continue;
                    string p = nodo.P + "\\" + d.Nome;
                    int b = nodo.B, altro;
                    if (p.Length <= piuLunga && indice.TryGetValue(p, out altro)) b = altro;
                    figli.Add(new Nodo { P = p, B = b });
                } else {
                    if (!ancheCloud && (d.Attributi & SOLO_CLOUD) != 0) continue;
                    if ((d.Attributi & COLLEGAMENTO) != 0 && d.Tag == SIMBOLICO) continue;
                    long dim = ((long)d.DimAlta << 32) | d.DimBassa;
                    somme[nodo.B] += dim; conti[nodo.B]++;
                    if (grandi != null && dim >= soglia) {
                        string p = nodo.P + "\\" + d.Nome;
                        if (p.StartsWith(grandi, StringComparison.OrdinalIgnoreCase))
                            trovati.Add(new FileGrande { Percorso = p, Byte = dim, Modificato = DateTime.FromFileTime(((long)d.Scritto2 << 32) | d.Scritto1) });
                    }
                }
            } while (FindNextFileW(h, out d));
        } finally { FindClose(h); }
    }
}
}
'@

function Initialize-Disco {
    if (-not ('ToolboxNativo.Disco' -as [type])) { Add-Type -TypeDefinition $script:CodiceDisco -ErrorAction Stop }
}

# Dimensione di una cartella, sottocartelle comprese.
function Measure-FolderBytes {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) { return [long]0 }
    return (Measure-FolderEta $Path).Byte
}

# Dimensione e data dell'elemento piu' recente che c'e' dentro. Se la
# misura non riesce la cartella vale come appena usata.
function Measure-FolderEta {
    param([string]$Path)
    try {
        Initialize-Disco
        $m = [ToolboxNativo.Disco]::Esegui($Path, $null, $null, 0, 0, $true)
        return [pscustomobject]@{ Byte = [long]$m.Totale; Ultimo = [datetime]::FromFileTime($m.Ultimo) }
    } catch { return [pscustomobject]@{ Byte = [long]0; Ultimo = [datetime]::MaxValue } }
}

# Come sopra, ma con un tempo massimo: se scade, il valore e' un minimo.
function Measure-FolderBytesLimitato {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [int]$SecondiMax = 20
    )
    $ris = [pscustomobject]@{ Byte = [long]0; Parziale = $false }
    if (-not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) { return $ris }
    try {
        Initialize-Disco
        $m = [ToolboxNativo.Disco]::Esegui($Path, $null, $null, 0, $SecondiMax, $true)
        $ris.Byte = [long]$m.Totale; $ris.Parziale = $m.Parziale
    } catch { $ris.Parziale = $true }
    return $ris
}

# ------------------------------------------------------------
#   Cartelle e file piu' grandi di una cartella
# ------------------------------------------------------------
# Da una misura (anche di un albero piu' grande) all'elenco per la
# cartella indicata. I punti di divisione piu' profondi si sommano
# alla cartella di primo livello che li contiene.
function ConvertTo-Grandi {
    param($Misura, [string]$Radice, [int]$SecondiMax = 60)
    $Radice = $Radice.TrimEnd('\')
    $cartelle = @{}
    foreach ($k in $Misura.Byte.Keys) {
        if ($k -eq $Radice) { $nome = '(file nella cartella personale)' }
        elseif ($k.StartsWith($Radice + '\', [System.StringComparison]::OrdinalIgnoreCase)) { $nome = $k.Substring($Radice.Length + 1).Split('\')[0] }
        else { continue }
        $cartelle[$nome] = [long]$cartelle[$nome] + $Misura.Byte[$k]
    }
    return [pscustomobject]@{
        Radice   = $Radice
        Cartelle = @($cartelle.GetEnumerator() | Where-Object { $_.Value -gt 0 } | Sort-Object Value -Descending |
                     Select-Object -First 10 | ForEach-Object { [pscustomobject]@{ Nome = $_.Key; Byte = [long]$_.Value } })
        File     = @($Misura.Grandi | Select-Object -First 10 | ForEach-Object {
                        [pscustomobject]@{ Percorso = $_.Percorso; Byte = [long]$_.Byte; Modificato = $_.Modificato } })
        Parziale = $Misura.Parziale
        Secondi  = $SecondiMax
    }
}

# ============================================================
#   CHE COSA OCCUPA IL DISCO DI SISTEMA
#
#   Cinque gruppi:  file   i file della persona
#                   prog   programmi, app e i loro dati
#                   win    Windows e i file che gli servono
#                   pul    cio' che la pulizia puo' togliere
#                   altro  il resto, fino al totale occupato
# ============================================================

# Le cartelle personali possono stare altrove (OneDrive, un altro
# disco): il percorso vero lo dice Windows.
# https://learn.microsoft.com/windows/win32/shell/knownfolderid
function Get-CartellePersonali {
    Initialize-Disco
    foreach ($c in @(
        @('Video',     '18989B1D-99B5-455B-841C-AB7C74E4DDFC'),
        @('Immagini',  '33E28130-4E1E-4676-835A-98395C3BC3BB'),
        @('Musica',    '4BD8D571-6D19-48D3-BE97-422220080E43'),
        @('Download',  '374DE290-123F-4565-9164-39C4925E467B'),
        @('Documenti', 'FDD39AD0-238F-46AF-ADB4-6C85480369C7'),
        @('Desktop',   'B4BFCC3A-DB2C-424C-B029-7FE99A87C641'))) {
        $p = [ToolboxNativo.Disco]::CartellaNota([guid]$c[1])
        if ($p) { [pscustomobject]@{ Nome = $c[0]; Percorso = $p } }
    }
}

# I punti in cui dividere la misura, ognuno con gruppo e nome.
function New-PianoOccupazione {
    param([string]$Disco = $env:SystemDrive, [string]$Profilo = $env:USERPROFILE)
    $r = $Disco.TrimEnd('\') + '\'
    $piano = New-Object System.Collections.ArrayList
    $metti = { param($P, $G, $N) if ($P) { [void]$piano.Add([pscustomobject]@{ Percorso = $P.TrimEnd('\'); Gruppo = $G; Nome = $N }) } }

    # Le cartelle di primo livello che non conosciamo finiscono in
    # "altro" con il loro nome: spesso e' li' che sta la sorpresa.
    $note = @('Windows','Windows.old','Program Files','Program Files (x86)','ProgramData','Users',
              'System Volume Information','$Recycle.Bin','Recovery','$WinREAgent')
    try {
        foreach ($d in (New-Object System.IO.DirectoryInfo($r)).EnumerateDirectories()) {
            if ($note -notcontains $d.Name) { & $metti $d.FullName 'altro' $d.FullName }
        }
    } catch { }
    & $metti ($r + 'Windows')             'win'  'File di Windows'
    & $metti ($r + 'Windows.old')         'win'  'Installazione precedente (Windows.old)'
    & $metti ($r + 'Recovery')            'win'  'File di ripristino di Windows'
    & $metti ($r + '$WinREAgent')         'win'  'File di ripristino di Windows'
    & $metti ($r + 'Users')               'altro' 'Altri utenti del PC'

    # Un programma sta in piu' posti: la sua cartella, i dati comuni e
    # quelli della persona. Le cartelle con lo stesso nome si sommano,
    # cosi' si legge quanto pesa in tutto.
    $dati = Join-Path $Profilo 'AppData'
    $nomi = @{ 'WindowsApps' = 'App dello Store'; 'Packages' = 'App dello Store'; 'Temp' = 'File temporanei in uso' }
    foreach ($c in @(($r + 'Program Files'), ($r + 'Program Files (x86)'), ($r + 'ProgramData'), $dati,
                     "$dati\Local", "$dati\LocalLow", "$dati\Roaming", "$dati\Local\Programs")) {
        & $metti $c 'prog' 'Altri dati dei programmi'
        try {
            foreach ($d in (New-Object System.IO.DirectoryInfo($c)).EnumerateDirectories()) {
                if ($c -eq $dati -or ($d.Name -eq 'Programs' -and $c -eq "$dati\Local")) { continue }
                & $metti $d.FullName 'prog' $(if ($nomi.ContainsKey($d.Name)) { $nomi[$d.Name] } else { $d.Name })
            }
        } catch { }
    }
    & $metti $Profilo 'file' 'File nella cartella personale'
    try {
        foreach ($d in (New-Object System.IO.DirectoryInfo($Profilo)).EnumerateDirectories()) {
            if ($d.Name -ne 'AppData') { & $metti $d.FullName 'file' $d.Name }
        }
    } catch { }
    foreach ($c in (Get-CartellePersonali)) {
        if ($c.Percorso.StartsWith($r, [System.StringComparison]::OrdinalIgnoreCase)) { & $metti $c.Percorso 'file' $c.Nome }
    }
    return $piano.ToArray()
}

# Quanto toglierebbe ogni operazione di pulizia: si eseguono davvero,
# ma in simulazione, cosi' il numero e' quello che si avra'.
# Escluse quella che non si misura in pochi secondi (DISM) e
# Windows.old, che ha gia' la sua voce.
function Get-SpazioPulibile {
    $viste = New-VociViste
    $gestore = $script:DetailHandler
    $script:DetailHandler = $null
    try {
        foreach ($t in (Get-TaskByCategory -Categoria 'Pulizia')) {
            if ($t.Id -in @('clean_componentstore','clean_windowsold')) { continue }
            $ctx = New-TaskContext -DryRun
            try { & $t.Azione $ctx | Out-Null } catch { continue }
            Remove-VociGiaViste -Risultato $ctx -Viste $viste
            $byte = [long]0
            foreach ($v in $ctx.Voci) { $byte += $v.Byte }
            if ($byte -gt 0) { [pscustomobject]@{ Id = $t.Id; Nome = $t.Nome; Byte = $byte; Voci = $ctx.Voci } }
        }
    } finally { $script:DetailHandler = $gestore }
}

# Dai numeri grezzi ai cinque gruppi. Nessun accesso al disco: cosi'
# si collauda con numeri inventati.
function ConvertTo-Occupazione {
    param($Misura, $Piano, $Pulibili = @(), [hashtable]$Riservati = @{}, [long]$Totale, [long]$Usati)

    $byte = @{}; $file = @{}
    foreach ($k in $Misura.Byte.Keys) { $byte[$k] = [long]$Misura.Byte[$k]; $file[$k] = [long]$Misura.File[$k] }
    # La piu' lunga fra le cartelle del piano che contengono il percorso.
    $chiavi = @($byte.Keys | Sort-Object Length -Descending)

    # Cio' che si puo' pulire sta dentro altre cartelle: si toglie da
    # li', altrimenti comparirebbe due volte.
    $pulire = [long]0
    foreach ($p in @($Pulibili)) {
        foreach ($v in $p.Voci) {
            $pulire += $v.Byte
            foreach ($k in $chiavi) {
                if ($v.Percorso.StartsWith($k + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
                    $byte[$k] = [math]::Max([long]0, $byte[$k] - $v.Byte); break
                }
            }
        }
    }

    $gruppi = @{ file = [ordered]@{}; prog = [ordered]@{}; win = [ordered]@{}; altro = [ordered]@{} }
    $conti  = @{}
    $somma  = {
        param($G, $N, $B, $F)
        $gruppi[$G][$N] = [long]$gruppi[$G][$N] + $B
        $conti["$G|$N"] = [long]$conti["$G|$N"] + $F
    }
    # L'ultima voce del piano vince: le cartelle personali vengono
    # dopo quelle generiche e danno il nome giusto allo stesso percorso.
    $nomi = @{}
    foreach ($p in $Piano) { $nomi[$p.Percorso] = $p }
    foreach ($k in $byte.Keys) {
        if ($nomi.ContainsKey($k)) { & $somma $nomi[$k].Gruppo $nomi[$k].Nome $byte[$k] $file[$k] }
    }
    foreach ($n in $Riservati.Keys) { if ($Riservati[$n] -gt 0) { & $somma 'win' $n $Riservati[$n] 0 } }

    $noti = $pulire
    foreach ($g in $gruppi.Keys) { foreach ($v in $gruppi[$g].Values) { $noti += $v } }
    $resto = $Usati - $noti
    if ($resto -ge 0) {
        # Se il tempo e' scaduto il resto non e' illeggibile: non ci si e' arrivati.
        & $somma 'altro' $(if ($Misura.Parziale) { 'Non misurato: tempo scaduto' } else { 'Spazio non leggibile' }) $resto 0
    } else {
        # In C:\Windows molti file compaiono in piu' cartelle ma occupano
        # spazio una volta sola: il di piu' si toglie da li'.
        $w = [long]$gruppi.win['File di Windows']
        $gruppi.win['File di Windows'] = [math]::Max([long]0, $w + $resto)
    }

    $uscita = foreach ($g in @('file','prog','win','pul','altro')) {
        if ($g -eq 'pul') {
            $voci = @($Pulibili | Sort-Object Byte -Descending | ForEach-Object { [pscustomobject]@{ Nome = $_.Nome; Byte = [long]$_.Byte; File = [long]0; Id = $_.Id } })
        } else {
            $voci = @($gruppi[$g].GetEnumerator() | Where-Object { $_.Value -gt 0 } | Sort-Object Value -Descending |
                      ForEach-Object { [pscustomobject]@{ Nome = $_.Key; Byte = [long]$_.Value; File = [long]$conti["$g|$($_.Key)"]; Id = '' } })
        }
        $b = [long]0
        foreach ($v in $voci) { $b += $v.Byte }
        [pscustomobject]@{ Chiave = $g; Byte = $b; Voci = $voci }
    }
    return [pscustomobject]@{
        Data     = (Get-Date).ToString('s')
        Totale   = $Totale
        Usati    = $Usati
        Parziale = [bool]$Misura.Parziale
        Gruppi   = @($uscita)
        Grandi   = @()
    }
}

# I file che Windows tiene bloccati nella radice del disco. Test-Path
# e Get-Item li danno per inesistenti: si vedono solo elencandola.
function Get-FileDiSistema {
    $ris = @{}
    try {
        foreach ($f in (New-Object System.IO.DirectoryInfo($env:SystemDrive + '\')).EnumerateFiles('*.sys')) { $ris[$f.Name.ToLowerInvariant()] = [long]$f.Length }
    } catch { }
    return $ris
}

# La visita del disco parte subito e lavora in parallelo: l'analisi
# nel frattempo legge tutto il resto.
$script:OccLavoro = $null
$script:OccPiano  = @()
$script:OccGrandi = $null
$script:OccSecondi = 60

function Start-SysOccupazione {
    param([int]$SecondiMax = 60)
    $script:OccLavoro = $null
    $script:OccSecondi = $SecondiMax
    # Se la misura non parte (PowerShell con restrizioni), il resto
    # dell'analisi deve andare avanti lo stesso.
    try { Initialize-Disco } catch { Write-Log ('Misura del disco non disponibile: ' + $_.Exception.Message) 'WARN'; return }
    $script:OccPiano = @(New-PianoOccupazione)
    $script:OccLavoro = [ToolboxNativo.Disco]::Avvia($env:SystemDrive, [string[]]@($script:OccPiano | ForEach-Object { $_.Percorso }),
                                                    $env:USERPROFILE, 100MB, $SecondiMax, $false)
}

# Restituisce $null se la misura non e' disponibile.
function Get-SysOccupazione {
    param([int]$SecondiMax = 60)
    if (-not $script:OccLavoro) { Start-SysOccupazione -SecondiMax $SecondiMax }
    if (-not $script:OccLavoro) { return $null }
    $m = $script:OccLavoro.Result
    $script:OccLavoro = $null

    $d = New-Object System.IO.DriveInfo($env:SystemDrive)
    $sistema = Get-FileDiSistema
    $riservati = @{
        'Memoria su disco (pagefile.sys)' = [long]$sistema['pagefile.sys'] + [long]$sistema['swapfile.sys']
        'Ibernazione (hiberfil.sys)'      = [long]$sistema['hiberfil.sys']
    }
    try {
        $ombre = [long]((Get-CimInstance -ClassName Win32_ShadowStorage -ErrorAction Stop | Measure-Object -Property UsedSpace -Sum).Sum)
        $riservati['Punti di ripristino'] = $ombre
    } catch { }

    $o = ConvertTo-Occupazione -Misura $m -Piano $script:OccPiano -Pulibili @(Get-SpazioPulibile) -Riservati $riservati `
                               -Totale $d.TotalSize -Usati ($d.TotalSize - $d.TotalFreeSpace)
    $script:OccGrandi = ConvertTo-Grandi -Misura $m -Radice $env:USERPROFILE -SecondiMax $script:OccSecondi
    $o.Grandi = @($script:OccGrandi.File | ForEach-Object { [pscustomobject]@{ Percorso = $_.Percorso; Byte = $_.Byte; Modificato = $_.Modificato.ToString('s') } })
    return $o
}

# ------------------------------------------------------------
#   L'ultima misura resta in logs\spazio.json, accanto allo
#   storico: aprendo la finestra si vede subito, con la sua data.
# ------------------------------------------------------------
function Save-Occupazione {
    param($Dati)
    if (-not $script:TB_STORICO) { return }
    try {
        $Dati | ConvertTo-Json -Depth 6 |
            Set-Content -LiteralPath (Join-Path (Split-Path -Parent $script:TB_STORICO) 'spazio.json') -Encoding UTF8 -ErrorAction Stop
    } catch { }
}

function Import-Occupazione {
    param([Parameter(Mandatory=$true)][string]$File)
    if (-not (Test-Path -LiteralPath $File -ErrorAction SilentlyContinue)) { return $null }
    try {
        $o = Get-Content -LiteralPath $File -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if (-not $o.Gruppi -or -not $o.Usati) { return $null }
        return $o
    } catch { return $null }
}

# Nome e frase di ogni gruppo, per console e finestra.
$script:GruppiSpazio = [ordered]@{
    file  = @{ Nome = 'I tuoi file';     Frase = 'Video, immagini, documenti e download'
               Aiuto = 'Comincia da Download, dove di solito c''e'' piu'' roba dimenticata. Il programma non cancella mai questi file: apri la cartella e decidi tu.' }
    prog  = @{ Nome = 'Programmi e app'; Frase = 'Programmi installati e i loro dati'
               Aiuto = 'Nelle Impostazioni di Windows puoi ordinare le app per dimensione e disinstallare quelle che non usi.' }
    win   = @{ Nome = 'Windows';         Frase = 'Il sistema operativo e i file che gli servono'
               Aiuto = 'Il valore e'' approssimato. Le vecchie versioni dei componenti si tolgono con "Compattazione archivio componenti (DISM)", fra le operazioni avanzate.' }
    pul   = @{ Nome = 'Si puo'' pulire'; Frase = 'Cestino, file temporanei e cache'
               Aiuto = 'Sono file che Windows e i programmi ricreano da soli. Il cestino invece va controllato prima di svuotarlo.' }
    altro = @{ Nome = 'Altro';           Frase = 'Altri utenti del PC e cartelle che non si possono leggere'
               Aiuto = 'E'' quello che resta togliendo le voci precedenti dal totale occupato.' }
}
