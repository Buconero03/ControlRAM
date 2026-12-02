param(
    [switch]$AsJson,
    [int]$MaxCpuTarget = 10
)

$ErrorActionPreference = 'SilentlyContinue'
$cores = [Math]::Max(1, [Environment]::ProcessorCount)

# Campionamento reale 600ms su MsMpEng, NisSrv e altri processi I/O intensi
$t1 = Get-Process -Name 'MsMpEng','NisSrv','MpCmdRun' -ErrorAction SilentlyContinue
$map1 = @{}
foreach ($p in $t1) {
    try { $map1[$p.Id] = @{ Time = $p.TotalProcessorTime.TotalMilliseconds; WsMB = [math]::Round($p.WorkingSet64/1MB,1); Name = $p.ProcessName; Threads = $p.Threads.Count } } catch {}
}

$io1 = @{}
try {
    Get-CimInstance Win32_Process -Filter "Name='MsMpEng.exe' OR Name='cl.exe' OR Name='python.exe' OR Name='git.exe' OR Name='cc1plus.exe'" | ForEach-Object {
        $io1[[int]$_.ProcessId] = @{ Name = $_.Name; ReadB = [double]$_.ReadTransferCount; WriteB = [double]$_.WriteTransferCount }
    }
} catch {}

Start-Sleep -Milliseconds 600

$t2 = Get-Process -Name 'MsMpEng','NisSrv','MpCmdRun' -ErrorAction SilentlyContinue
$defCpuPct = 0.0
$defWsMB = 0.0
$defThreads = 0
$mpCmdActive = @()
foreach ($p in $t2) {
    try {
        if ($p.ProcessName -eq 'MsMpEng') {
            $defWsMB = [math]::Round($p.WorkingSet64/1MB, 1)
            $defThreads = $p.Threads.Count
        }
        if ($p.ProcessName -eq 'MpCmdRun') {
            $mpCmdActive += "PID $($p.Id)"
        }
        if ($map1.ContainsKey($p.Id)) {
            $dMs = $p.TotalProcessorTime.TotalMilliseconds - $map1[$p.Id].Time
            $pct = ($dMs / (600.0 * $cores)) * 100.0
            if ($pct -gt 0) { $defCpuPct += $pct }
        }
    } catch {}
}
$defCpuPct = [math]::Round([Math]::Min(100.0, $defCpuPct), 1)

$defIoMBs = 0.0
$heavyIoApps = @()
try {
    Get-CimInstance Win32_Process -Filter "Name='MsMpEng.exe' OR Name='cl.exe' OR Name='python.exe' OR Name='git.exe' OR Name='cc1plus.exe'" | ForEach-Object {
        $pidInt = [int]$_.ProcessId
        if ($io1.ContainsKey($pidInt)) {
            $dBytes = ([double]$_.ReadTransferCount - $io1[$pidInt].ReadB) + ([double]$_.WriteTransferCount - $io1[$pidInt].WriteB)
            $mbPerSec = [math]::Round(($dBytes / 0.6) / 1MB, 2)
            if ($_.Name -eq 'MsMpEng.exe') {
                $defIoMBs = $mbPerSec
            } elseif ($mbPerSec -ge 0.5) {
                $heavyIoApps += "$($_.Name) ($mbPerSec MB/s)"
            }
        }
    }
} catch {}

$mp = Get-MpPreference -ErrorAction SilentlyContinue
$cs = Get-MpComputerStatus -ErrorAction SilentlyContinue

$quickRunning = ($cs -and $cs.QuickScanStartTime -and (!$cs.QuickScanEndTime -or $cs.QuickScanStartTime -gt $cs.QuickScanEndTime))
$fullRunning  = ($cs -and $cs.FullScanStartTime -and (!$cs.FullScanEndTime -or $cs.FullScanStartTime -gt $cs.FullScanEndTime))

$activitySummary = 'Riposo / Basso consumo'
if ($fullRunning) {
    $activitySummary = "SCANSIONE COMPLETA IN CORSO (avviata $($cs.FullScanStartTime))"
} elseif ($quickRunning) {
    $activitySummary = "SCANSIONE RAPIDA IN CORSO (avviata $($cs.QuickScanStartTime))"
} elseif ($mpCmdActive.Count -gt 0) {
    $activitySummary = "Task MpCmdRun attivo su riga di comando ($($mpCmdActive -join ', '))"
} elseif ($cs -and -not $cs.RealTimeProtectionEnabled) {
    $activitySummary = "Protezione Real-Time IN PAUSA temporanea"
} elseif ($defCpuPct -ge 12.0 -or $defIoMBs -ge 2.0) {
    if ($heavyIoApps.Count -gt 0) {
        $activitySummary = "Scansione Real-Time su I/O intenso generato da: $($heavyIoApps -join ', ')"
    } else {
        $activitySummary = "Controllo file in tempo reale o manutenzione firme/cache ($defCpuPct% CPU, $defIoMBs MB/s disco)"
    }
}

$eventsText = @()
try {
    $evs = Get-WinEvent -LogName 'Microsoft-Windows-Windows Defender/Operational' -MaxEvents 8 -ErrorAction Stop
    foreach ($e in $evs) {
        $label = switch ($e.Id) {
            1000 { 'Scansione avviata' }
            1001 { 'Scansione completata' }
            1002 { 'Scansione interrotta/fermata' }
            1116 { 'MINACCIA RILEVATA' }
            1117 { 'Azione su minaccia eseguita' }
            1151 { 'Report stato piattaforma' }
            1152 { 'Motore Endpoint avviato' }
            2000 { 'Firme sicurezza aggiornate' }
            2001 { 'Tentativo agg. firme fallito' }
            5000 { 'Protezione Real-Time riattivata' }
            5001 { 'Protezione Real-Time DISATTIVATA' }
            5007 { 'Configurazione/Limiti modificati' }
            default { "Evento $($e.Id)" }
        }
        $line = ($e.Message -split "`r?`n")[0]
        if ($line.Length -gt 90) { $line = $line.Substring(0, 87) + '...' }
        $eventsText += ("[$($e.TimeCreated.ToString('dd/MM HH:mm:ss'))] $label -> $line")
    }
} catch {
    $eventsText += 'Registro eventi Defender non leggibile.'
}

$cpuCap = if ($mp) { [int]$mp.ScanAvgCPULoadFactor } else { -1 }
$lowPrio = if ($mp) { [bool]$mp.EnableLowCpuPriority } else { $false }
$onlySched = if ($mp) { [bool]$mp.ThrottleForScheduledScanOnly } else { $true }
$noIdleThrottle = if ($mp) { [bool]$mp.DisableCpuThrottleOnIdleScans } else { $true }
$cacheMaintOff = if ($mp) { [bool]$mp.DisableCacheMaintenance } else { $false }
$rtEnabled = if ($cs) { [bool]$cs.RealTimeProtectionEnabled } else { $true }
$tamper = if ($cs) { [bool]$cs.IsTamperProtected } else { $false }
$limitOk = ($cpuCap -gt 0 -and $cpuCap -le $MaxCpuTarget -and $lowPrio -and (-not $onlySched) -and (-not $noIdleThrottle))

$reportLines = @(
    "=== STATO IN TEMPO REALE WINDOWS DEFENDER ==="
    "Cosa sta facendo:  $activitySummary"
    "Consumo MsMpEng:   CPU $defCpuPct% | RAM $defWsMB MiB | Disco I/O: $defIoMBs MB/s | Thread: $defThreads"
    "Protezione RT:     $(if($rtEnabled){'ATTIVA'}else{'IN PAUSA (Real-Time sospeso)'}) | Tamper Protection: $(if($tamper){'ATTIVA'}else{'Disattiva'})"
    "Limite Applicato:  $(if($limitOk){"ATTIVO ($cpuCap% lento verificato)"}else{"NON OTTIMALE (Cap attuale: $cpuCap%)"}) | LowPrio: $lowPrio | SoloSched: $onlySched | IdleNoThrottle: $noIdleThrottle | CacheMaintOff: $cacheMaintOff"
    ""
    "=== ULTIME ATTIVITA' DEFENDER (Event Log) ==="
) + $eventsText

$result = [pscustomobject]@{
    ok = $true
    cpu_percent = $defCpuPct
    ws_mib = $defWsMB
    io_mb_s = $defIoMBs
    threads = $defThreads
    realtime_enabled = $rtEnabled
    tamper_protected = $tamper
    scan_cpu_cap = $cpuCap
    low_priority = $lowPrio
    limit_active = $limitOk
    activity_summary = $activitySummary
    events = $eventsText
    formatted_report = ($reportLines -join "`r`n")
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 4 -Compress
} else {
    Write-Output $result.formatted_report
}
