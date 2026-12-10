# ============================================================
#   Registra.ps1 - il registratore del monitor delle risorse
#
#   Windows non tiene una storia di quanto lavorano processore,
#   memoria, disco e rete: solo i totali. Questo script annota
#   una lettura ogni 30 secondi in logs\risorse.csv, cosi' il
#   grafico del monitor puo' partire da quando si entra in
#   Windows e non da quando si apre il programma.
#
#   Lo avvia Utilita' di pianificazione all'accesso, senza
#   finestre, solo se lo si accende dalla scheda Monitor (vedi
#   Enable-Registratore in lib\Monitor.ps1). Ogni accesso
#   ricomincia da capo; si conservano al massimo 24 ore.
#
#   Solo lettura: non chiude programmi e non cambia niente.
# ============================================================
param(
    [string]$File = (Join-Path $PSScriptRoot 'logs\risorse.csv'),
    [int]$Secondi = 30,
    [int]$Letture = 0          # 0 = finche' Windows non lo ferma; per le prove
)

Set-StrictMode -Version 1.0
. (Join-Path $PSScriptRoot 'lib\Monitor.ps1')

$null = New-Item -ItemType Directory -Path (Split-Path -Parent $File) -Force
[System.IO.File]::WriteAllText($File, '')
$stato = New-StatoMonitor
$fatte = 0
while ($Letture -le 0 -or $fatte -lt $Letture) {
    # Una lettura andata male non deve fermare il registratore.
    try {
        $c = Read-Monitor -Stato $stato -SenzaPing
        if ($null -ne $c.Cpu) {
            [System.IO.File]::AppendAllText($File, (Format-RigaRegistro $c) + "`r`n")
            $fatte++
            if (($fatte % 120) -eq 0) { Limit-Registro -File $File }
        }
    } catch { }
    # La prima lettura serve solo da confronto per la seconda.
    Start-Sleep -Seconds $(if ($stato.Giro -le 1) { 2 } else { $Secondi })
}
