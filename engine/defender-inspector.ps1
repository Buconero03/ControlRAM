param(
    [switch]$AsJson,
    [int]$MaxCpuTarget = 10,
    [switch]$DeepTrace,
    [switch]$PauseAtEnd,
    [int]$EventLimit = 12,
    [int]$SampleMs = 1200
)

$ErrorActionPreference = 'SilentlyContinue'
if ($SampleMs -lt 400) { $SampleMs = 400 }
if ($EventLimit -lt 4) { $EventLimit = 4 }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

function Format-DurationSpan($Start, $End) {
    if ($null -eq $Start -or $null -eq $End) { return 'N/D' }
    try {
        $sDt = [datetime]$Start
        $eDt = [datetime]$End
    } catch { return 'N/D' }
    if ($sDt.Year -le 1601 -or $eDt.Year -le 1601) { return 'Mai eseguita' }
    $span = $eDt - $sDt
    if ($span.TotalSeconds -lt 0) { return 'In corso / N/D' }
    if ($span.TotalHours -ge 1) { return ("{0}h {1}m {2}s" -f [int]$span.TotalHours, $span.Minutes, $span.Seconds) }
    if ($span.TotalMinutes -ge 1) { return ("{0}m {1}s" -f [int]$span.TotalMinutes, $span.Seconds) }
    return ("{0:N1}s" -f $span.TotalSeconds)
}

function Format-DateTimeSafe($Dt) {
    if ($null -eq $Dt) { return 'Mai' }
    try {
        $d = [datetime]$Dt
    } catch { return 'Mai' }
    if ($d.Year -le 1601) { return 'Mai' }
    return $d.ToString('dd/MM/yyyy HH:mm:ss')
}

function Resolve-ScanSource([int]$Code) {
    switch ($Code) {
        1 { return 'Utente' }
        2 { return 'Sistema/Pianificata' }
        3 { return 'Real-Time' }
        4 { return 'IOAV/Download' }
        default { return "Altro ($Code)" }
    }
}

function Get-TelemetrySnapshot {
    $snap = @{}
    $cimProcs = Get-CimInstance -ClassName Win32_Process -Property ProcessId, Name, ReadTransferCount, WriteTransferCount, ReadOperationCount, WriteOperationCount, CommandLine
    $netProcs = Get-Process
    $procById = @{}
    foreach ($np in $netProcs) {
        $procById[$np.Id] = $np
    }

    foreach ($cp in $cimProcs) {
        $procId = [int]$cp.ProcessId
        if ($procId -eq 0) { continue }
        $np = $procById[$procId]
        $cpuSec = 0.0
        $wsMB = 0.0
        $privMB = 0.0
        $thCount = 0
        if ($np) {
            try { $cpuSec = [double]$np.TotalProcessorTime.TotalSeconds } catch {}
            try { $wsMB = [math]::Round($np.WorkingSet64 / 1MB, 1) } catch {}
            try { $privMB = [math]::Round($np.PrivateMemorySize64 / 1MB, 1) } catch {}
            try { $thCount = [int]$np.Threads.Count } catch {}
        }
        $snap[$procId] = [pscustomobject]@{
            Id        = $procId
            Name      = [string]$cp.Name
            ReadBytes = [double]$cp.ReadTransferCount
            WriteBytes = [double]$cp.WriteTransferCount
            ReadOps   = [double]$cp.ReadOperationCount
            WriteOps  = [double]$cp.WriteOperationCount
            CpuSec    = $cpuSec
            WsMB      = $wsMB
            PrivMB    = $privMB
            Threads   = $thCount
            CmdLine   = [string]$cp.CommandLine
        }
    }
    return $snap
}

function Get-ThreadStateSummary([string]$ProcessName) {
    $p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p -or -not $p.Threads) { return '' }
    $groups = $p.Threads | ForEach-Object {
        if ($_.ThreadState -eq 'Running') { 'Running' }
        elseif ($_.WaitReason) { [string]$_.WaitReason }
        else { [string]$_.ThreadState }
    } | Group-Object | Sort-Object Count -Descending | Select-Object -First 5
    $parts = @()
    foreach ($g in $groups) {
        $parts += "$($g.Name):$($g.Count)"
    }
    return ($parts -join ', ')
}

function Format-DefenderEventDetail($EventRecord) {
    $ts = $EventRecord.TimeCreated.ToString('dd/MM HH:mm:ss')
    $id = [int]$EventRecord.Id
    $data = [ordered]@{}
    try {
        $xml = [xml]$EventRecord.ToXml()
        foreach ($d in $xml.Event.EventData.Data) {
            $k = if ($d.Name) { [string]$d.Name } else { 'Valore' }
            $v = [string]$d.'#text'
            if (-not [string]::IsNullOrWhiteSpace($v)) {
                $data[$k] = $v.Trim()
            }
        }
    } catch {}

    $cleanReg = {
        param([string]$s)
        if (-not $s) { return '' }
        return ($s -replace 'HKLM\\SOFTWARE\\Microsoft\\Windows Defender\\', '' -replace 'HKLM\\SOFTWARE\\Policies\\Microsoft\\Windows Defender\\', 'Policy\')
    }

    switch ($id) {
        5007 {
            $oldRaw = & $cleanReg $data['Old Value']
            $newRaw = & $cleanReg $data['New Value']
            if ($oldRaw -or $newRaw) {
                return "[$ts] [ID 5007 Config Modificata]`r`n    Prima: $oldRaw`r`n    Dopo:  $newRaw"
            }
        }
        2000 {
            $t = $data['Security intelligence Type']
            $ut = $data['Update Type']
            $prev = $data['Previous security intelligence Version']
            $curr = $data['Current security intelligence Version']
            $eng = $data['Current Engine Version']
            $usr = if ($data['User']) { "$($data['Domain'])\$($data['User'])" } else { 'SYSTEM' }
            return "[$ts] [ID 2000 Firme Aggiornate] $t ($ut): $prev -> $curr | Engine: $eng | Utente: $usr"
        }
        2001 {
            $t = $data['Security intelligence Type']
            $err = $data['Error Description']
            $code = $data['Error Code']
            return "[$ts] [ID 2001 Errore Aggiornamento Firme] $t | Codice: $code | $err"
        }
        1000 {
            return "[$ts] [ID 1000 Scansione AVVIATA] Tipo: $($data['Scan Type']) | Parametri: $($data['Scan Parameters']) | Utente: $($data['User']) | ID: $($data['Scan ID'])"
        }
        1001 {
            return "[$ts] [ID 1001 Scansione COMPLETATA] Tipo: $($data['Scan Type']) | Parametri: $($data['Scan Parameters']) | Durata: $($data['Scan Time']) | Utente: $($data['User'])"
        }
        1002 {
            return "[$ts] [ID 1002 Scansione INTERROTTA] Tipo: $($data['Scan Type']) | Parametri: $($data['Scan Parameters']) | Utente: $($data['User'])"
        }
        1150 {
            return "[$ts] [ID 1150 Servizio Integro] Piattaforma: $($data['Platform version']) | Engine: $($data['Engine version']) | Firme: $($data['Security intelligence version'])"
        }
        1151 {
            return "[$ts] [ID 1151 Report Integrita] RTP=$($data['RTP state']), OA=$($data['OA state']), IOAV=$($data['IOAV state']), BM=$($data['BM state']) | QuickScan: $($data['Last quick scan start time']) -> $($data['Last quick scan end time']) (UTC) | Status: $($data['Product status'])"
        }
        1152 {
            return "[$ts] [ID 1152 Avvio Servizio] PID=$($data['Process ID']) | Init=$($data['Initialization Duration (ms)'])ms | Dopo arresto anomalo: $($data['Startup After Dirty Shutdown'])"
        }
        1116 {
            return "[$ts] [ID 1116 MINACCIA RILEVATA] $($data['Threat Name']) | Sev: $($data['Severity Name']) | Path: $($data['Path']) | Processo: $($data['Process Name'])"
        }
        1117 {
            return "[$ts] [ID 1117 Azione su Minaccia] $($data['Threat Name']) | Azione: $($data['Action Name']) | Path: $($data['Path'])"
        }
        5001 {
            return "[$ts] [ID 5001 ATTENZIONE: Real-Time DISATTIVATA]"
        }
        5004 {
            return "[$ts] [ID 5004 Configurazione Real-Time Modificata] $($data['Feature Name'])"
        }
    }

    $msgClean = (($EventRecord.Message -replace '\r?\n\s*', ' | ') -replace '\s{2,}', ' ').Trim()
    if (-not $msgClean -and $data.Count -gt 0) {
        $pairs = foreach ($k in $data.Keys) { "$k=$($data[$k])" }
        $msgClean = $pairs -join ' | '
    }
    return "[$ts] [ID $id] $msgClean"
}

# 1. Campionamento telemetria processi in due istanti
$logicalCpu = [int]$env:NUMBER_OF_PROCESSORS
if ($logicalCpu -lt 1) { $logicalCpu = 1 }

$sw = [Diagnostics.Stopwatch]::StartNew()
$snap1 = Get-TelemetrySnapshot
Start-Sleep -Milliseconds $SampleMs
$snap2 = Get-TelemetrySnapshot
$sw.Stop()
$dtSec = [math]::Max(0.3, $sw.Elapsed.TotalSeconds)

$defenderNames = @('MsMpEng.exe', 'NisSrv.exe', 'MpCmdRun.exe')
$defenderProcList = @()
$otherIoProcs = @()

foreach ($procId in $snap2.Keys) {
    $s2 = $snap2[$procId]
    $s1 = $snap1[$procId]
    $dReadB = if ($s1) { [math]::Max(0.0, $s2.ReadBytes - $s1.ReadBytes) } else { 0.0 }
    $dWriteB = if ($s1) { [math]::Max(0.0, $s2.WriteBytes - $s1.WriteBytes) } else { 0.0 }
    $dReadOps = if ($s1) { [math]::Max(0.0, $s2.ReadOps - $s1.ReadOps) } else { 0.0 }
    $dWriteOps = if ($s1) { [math]::Max(0.0, $s2.WriteOps - $s1.WriteOps) } else { 0.0 }
    $dCpu = if ($s1) { [math]::Max(0.0, $s2.CpuSec - $s1.CpuSec) } else { 0.0 }

    $cpuPct = [math]::Round(($dCpu / ($dtSec * $logicalCpu)) * 100.0, 1)
    if ($cpuPct -gt 100) { $cpuPct = 100.0 }
    $readMBs = [math]::Round(($dReadB / $dtSec) / 1MB, 2)
    $writeMBs = [math]::Round(($dWriteB / $dtSec) / 1MB, 2)
    $totMBs = [math]::Round($readMBs + $writeMBs, 2)
    $readOpsS = [math]::Round($dReadOps / $dtSec, 0)
    $writeOpsS = [math]::Round($dWriteOps / $dtSec, 0)

    $entry = [pscustomobject]@{
        Pid       = $s2.Id
        Name      = $s2.Name
        CpuPct    = $cpuPct
        WsMB      = $s2.WsMB
        PrivMB    = $s2.PrivMB
        ReadMBs   = $readMBs
        WriteMBs  = $writeMBs
        TotalMBs  = $totMBs
        ReadOpsS  = $readOpsS
        WriteOpsS = $writeOpsS
        Threads   = $s2.Threads
        CmdLine   = $s2.CmdLine
    }

    if ($defenderNames -contains $s2.Name) {
        $defenderProcList += $entry
    } elseif ($totMBs -ge 0.05 -or $cpuPct -ge 2.0) {
        $otherIoProcs += $entry
    }
}

$msmp = $defenderProcList | Where-Object { $_.Name -eq 'MsMpEng.exe' } | Select-Object -First 1
$nis  = $defenderProcList | Where-Object { $_.Name -eq 'NisSrv.exe' } | Select-Object -First 1
$mpcmd = $defenderProcList | Where-Object { $_.Name -eq 'MpCmdRun.exe' }

$defCpuPct = if ($msmp) { $msmp.CpuPct } else { 0.0 }
$defWsMB   = if ($msmp) { $msmp.WsMB } else { 0.0 }
$defPrivMB = if ($msmp) { $msmp.PrivMB } else { 0.0 }
$defReadMBs  = if ($msmp) { $msmp.ReadMBs } else { 0.0 }
$defWriteMBs = if ($msmp) { $msmp.WriteMBs } else { 0.0 }
$defIoMBs  = if ($msmp) { $msmp.TotalMBs } else { 0.0 }
$defThreads = if ($msmp) { $msmp.Threads } else { 0 }
$msmpThreadStates = Get-ThreadStateSummary 'MsMpEng'

$totalDefWsMB = [math]::Round((($defenderProcList | Measure-Object -Property WsMB -Sum).Sum), 1)
$totalDefPrivMB = [math]::Round((($defenderProcList | Measure-Object -Property PrivMB -Sum).Sum), 1)

$topIoProcs = $otherIoProcs | Sort-Object TotalMBs, CpuPct -Descending | Select-Object -First 8
$heavyNames = @('cl.exe', 'link.exe', 'python.exe', 'python3.exe', 'git.exe', 'cc1plus.exe', 'node.exe', 'cargo.exe', 'rustc.exe', 'gcc.exe', 'powershell.exe', 'pwsh.exe')
$activeHeavy = $otherIoProcs | Where-Object { ($heavyNames -contains $_.Name.ToLower()) -or ($_.TotalMBs -ge 1.0) } | Sort-Object TotalMBs -Descending | Select-Object -First 5

# 2. Stato MpComputerStatus & MpPreference & Minacce
$cs = Get-MpComputerStatus
$pref = Get-MpPreference
$threats = @()
try { $threats = @(Get-MpThreatDetection -ErrorAction SilentlyContinue) } catch {}
$threatCatalog = @{}
try {
    foreach ($tc in (Get-MpThreat -ErrorAction SilentlyContinue)) {
        $threatCatalog[[string]$tc.ThreatID] = $tc
    }
} catch {}

$rtEnabled   = if ($cs) { [bool]$cs.RealTimeProtectionEnabled } else { $true }
$oaEnabled   = if ($cs) { [bool]$cs.OnAccessProtectionEnabled } else { $false }
$bmEnabled   = if ($cs) { [bool]$cs.BehaviorMonitorEnabled } else { $false }
$ioavEnabled = if ($cs) { [bool]$cs.IoavProtectionEnabled } else { $false }
$nisEnabled  = if ($cs) { [bool]$cs.NISEnabled } else { $false }
$tamper      = if ($cs) { [bool]$cs.IsTamperProtected } else { $false }
$amMode      = if ($cs) { [string]$cs.AMRunningMode } else { 'N/D' }

$cpuCap        = if ($pref) { [int]$pref.ScanAvgCPULoadFactor } else { -1 }
$lowPrio       = if ($pref) { [bool]$pref.EnableLowCpuPriority } else { $false }
$schedOnly     = if ($pref) { [bool]$pref.ThrottleForScheduledScanOnly } else { $true }
$idleNoThrot   = if ($pref) { [bool]$pref.DisableCpuThrottleOnIdleScans } else { $true }
$cacheMaintOff = if ($pref) { [bool]$pref.DisableCacheMaintenance } else { $false }
$catchupQOff   = if ($pref) { [bool]$pref.DisableCatchupQuickScan } else { $false }
$catchupFOff   = if ($pref) { [bool]$pref.DisableCatchupFullScan } else { $false }
$onlyIdle      = if ($pref) { [bool]$pref.ScanOnlyIfIdleEnabled } else { $false }

$limitReasons = @()
if ($cpuCap -gt $MaxCpuTarget -or $cpuCap -lt 0) { $limitReasons += "Cap CPU = $cpuCap% (target <= $MaxCpuTarget%)" }
if (-not $lowPrio) { $limitReasons += "LowCpuPriority = False" }
if ($schedOnly) { $limitReasons += "ThrottleForScheduledScanOnly = True (real-time non limitato)" }
if ($idleNoThrot) { $limitReasons += "DisableCpuThrottleOnIdleScans = True (ignora cap in idle)" }
if (-not $cacheMaintOff) { $limitReasons += "DisableCacheMaintenance = False (cache attiva)" }
$limitOk = ($limitReasons.Count -eq 0)

# 3. Event Log dettagliati senza troncamento
$rawEvents = @()
try {
    $rawEvents = @(Get-WinEvent -LogName 'Microsoft-Windows-Windows Defender/Operational' -MaxEvents $EventLimit)
} catch {}

$eventsText = @()
foreach ($ev in $rawEvents) {
    $eventsText += Format-DefenderEventDetail $ev
}
if ($eventsText.Count -eq 0) {
    $eventsText = @("Nessun evento recente accessibile in Microsoft-Windows-Windows Defender/Operational.")
}

# 4. Classificazione attivita corrente precisa
$activitySummary = ''
$recentUpdate = $rawEvents | Where-Object { ($_.Id -eq 2000) -and ((Get-Date) - $_.TimeCreated).TotalMinutes -lt 5 } | Select-Object -First 1
$recentScanStart = $rawEvents | Where-Object { $_.Id -eq 1000 } | Select-Object -First 1
$recentScanEnd = $rawEvents | Where-Object { $_.Id -in @(1001, 1002) } | Select-Object -First 1
$scanOpenInLog = ($recentScanStart -and (-not $recentScanEnd -or $recentScanStart.TimeCreated -gt $recentScanEnd.TimeCreated) -and ((Get-Date) - $recentScanStart.TimeCreated).TotalHours -lt 4)

if (-not $rtEnabled) {
    $activitySummary = 'Protezione Real-Time SOSPESA/DISATTIVATA (carico minimo).'
} elseif ($mpcmd -and @($mpcmd).Count -gt 0) {
    $activitySummary = "Scansione manuale/pianificata attiva (MpCmdRun.exe attivo, $(@($mpcmd).Count) istanze)."
} elseif ($scanOpenInLog) {
    $activitySummary = "Scansione periodica ancora aperta nei log dalle $($recentScanStart.TimeCreated.ToString('HH:mm:ss'))."
} elseif ($recentUpdate -and $defCpuPct -gt 1.5) {
    $activitySummary = "Compilazione/verifica firme appena aggiornate ($($recentUpdate.TimeCreated.ToString('HH:mm:ss')))."
} elseif ($defCpuPct -gt 12 -or $defIoMBs -gt 2.0) {
    if ($activeHeavy -and @($activeHeavy).Count -gt 0) {
        $topList = ($activeHeavy | ForEach-Object { "$($_.Name) [PID $($_.Pid): R=$($_.ReadMBs) W=$($_.WriteMBs) MB/s]" }) -join ', '
        $activitySummary = "Scansione Real-Time su I/O disco attivo. Principali sorgenti rilevate: $topList"
    } else {
        $activitySummary = "Scansione interna cache/sistema di Defender in background (I/O MsMpEng=$($defIoMBs) MB/s senza altri picchi app evidenti)."
    }
} elseif ($defCpuPct -gt 1.0 -or $defIoMBs -ge 0.2) {
    $activitySummary = "Analisi file leggera / telemetria in background (CPU $($defCpuPct)%, I/O $($defIoMBs) MB/s)."
} else {
    $activitySummary = "In ascolto (Idle/Basso carico). Nessuna scansione attiva al momento."
}

# 5. Deep Trace opzionale (solo se richiesto con -DeepTrace e privilegi Admin)
$deepTraceSection = @()
if ($DeepTrace) {
    $deepTraceSection += ''
    $deepTraceSection += '=== ANALISI PROFONDA FILE / PERCORSI DEFENDER (5 SECONDI) ==='
    if (-not $isAdmin) {
        $deepTraceSection += 'Richiesti privilegi di Amministratore per eseguire New-MpPerformanceRecording.'
    } else {
        $etlPath = Join-Path ([IO.Path]::GetTempPath()) ('ame-def-insp-' + [guid]::NewGuid().ToString('N') + '.etl')
        try {
            New-MpPerformanceRecording -RecordTo $etlPath -Seconds 5 -ErrorAction Stop | Out-Null
            $perfRep = (Get-MpPerformanceReport -Path $etlPath -TopFiles 10 -TopPaths 8 -TopExtensions 6 -TopProcesses 8 -TopScans 6 -ErrorAction Stop | Out-String).Trim()
            if ($perfRep) {
                $deepTraceSection += ($perfRep -split "`r?`n")
            } else {
                $deepTraceSection += 'Nessuna attivita di scansione file significativa registrata nei 5 secondi.'
            }
        } catch {
            $deepTraceSection += "Errore durante Deep Trace: $($_.Exception.Message)"
        } finally {
            if (Test-Path -LiteralPath $etlPath) { Remove-Item -LiteralPath $etlPath -Force -ErrorAction SilentlyContinue }
        }
    }
}

# 6. Costruzione Report Dettagliato Un-Truncated
$lines = New-Object System.Collections.Generic.List[string]
$lines.Add('================================================================================')
$lines.Add("  ISPETTORE DETTAGLIATO WINDOWS DEFENDER  ($(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')) | Admin: $isAdmin")
$lines.Add('================================================================================')
$lines.Add('')
$lines.Add('--- [1] SINTESI ATTIVITA ATTUALE ---')
$lines.Add("Stato Attuale:     $activitySummary")
$lines.Add("Modalita Motore:   $amMode | Init: $(if($cs){$cs.InitializationProgress}else{'N/D'}) | Riavvio richiesto: $(if($cs){$cs.RebootRequired}else{'N/D'})")
$lines.Add("RAM Totale Def.:   $totalDefWsMB MiB WorkingSet ($totalDefPrivMB MiB Private Commit su $($defenderProcList.Count) processi)")
$lines.Add('')
$lines.Add('--- [2] PROCESSI WINDOWS DEFENDER (campione ' + [math]::Round($dtSec, 2) + 's) ---')
if ($defenderProcList.Count -eq 0) {
    $lines.Add('Nessun processo Defender rilevato in esecuzione.')
} else {
    foreach ($dp in $defenderProcList) {
        $lines.Add(("  {0,-14} PID:{1,-6} CPU:{2,5}% | RAM:{3,6} MiB (Priv:{4,6}) | R:{5,6} MB/s ({6} op/s) | W:{7,6} MB/s ({8} op/s) | Thr:{9}" -f `
            $dp.Name, $dp.Pid, $dp.CpuPct, $dp.WsMB, $dp.PrivMB, $dp.ReadMBs, $dp.ReadOpsS, $dp.WriteMBs, $dp.WriteOpsS, $dp.Threads))
    }
    if ($msmpThreadStates) {
        $lines.Add("  Stati Thread MsMpEng.exe: $msmpThreadStates")
    }
}

$lines.Add('')
$lines.Add('--- [3] TOP PROCESSI CON I/O DISCO O CPU ATTIVI ORA (possibili trigger scansione) ---')
if ($topIoProcs.Count -eq 0) {
    $lines.Add('  Nessun processo utente con I/O disco (>= 0.05 MB/s) o CPU (>= 2%) rilevato nella finestra.')
} else {
    foreach ($tp in $topIoProcs) {
        $cmdShow = if ([string]::IsNullOrWhiteSpace($tp.CmdLine)) { '(CommandLine non accessibile / sistema)' }
                   elseif ($tp.CmdLine.Length -gt 140) { $tp.CmdLine.Substring(0, 137) + '...' }
                   else { $tp.CmdLine }
        $lines.Add(("  PID:{0,-6} {1,-26} TotIO:{2,6} MB/s (R:{3,5} / W:{4,5}) | CPU:{5,5}% | RAM:{6,6} MiB" -f `
            $tp.Pid, $tp.Name, $tp.TotalMBs, $tp.ReadMBs, $tp.WriteMBs, $tp.CpuPct, $tp.WsMB))
        $lines.Add("           Cmd: $cmdShow")
    }
}

$lines.Add('')
$lines.Add('--- [4] MODULI PROTEZIONE, FIRME & STORICO SCANSIONI ---')
if ($cs) {
    $lines.Add("  Real-Time: $rtEnabled | On-Access: $oaEnabled | BehaviorMonitor: $bmEnabled | Download(IOAV): $ioavEnabled | Rete(NIS): $nisEnabled")
    $lines.Add("  Antivirus: $($cs.AntivirusEnabled) | Antispyware: $($cs.AntispywareEnabled) | Tamper Protection: $tamper (Sorgente: $($cs.TamperProtectionSource)) | SmartAppControl: $($cs.SmartAppControlState)")
    $lines.Add("  Versioni:  Piattaforma $($cs.AMProductVersion) | Engine $($cs.AMEngineVersion) | NIS Engine $($cs.NISEngineVersion)")
    $lines.Add("  Firme AV:  $($cs.AntivirusSignatureVersion) (Aggiornate: $(Format-DateTimeSafe $cs.AntivirusSignatureLastUpdated), Eta: $($cs.AntivirusSignatureAge)g, Scadute: $($cs.DefenderSignaturesOutOfDate))")
    $lines.Add("  Firme AS/NIS: AS=$($cs.AntispywareSignatureVersion) | NIS=$($cs.NISSignatureVersion)")
    $qDur = Format-DurationSpan $cs.QuickScanStartTime $cs.QuickScanEndTime
    $qSrc = Resolve-ScanSource ([int]$cs.LastQuickScanSource)
    $lines.Add("  Ultima Scansione Veloce:   $(Format-DateTimeSafe $cs.QuickScanStartTime) -> $(Format-DateTimeSafe $cs.QuickScanEndTime) (Durata: $qDur | Origine: $qSrc | Overdue: $($cs.QuickScanOverdue))")
    if ($cs.FullScanStartTime -and $cs.FullScanStartTime.Year -gt 1601) {
        $fDur = Format-DurationSpan $cs.FullScanStartTime $cs.FullScanEndTime
        $fSrc = Resolve-ScanSource ([int]$cs.LastFullScanSource)
        $lines.Add("  Ultima Scansione Completa: $(Format-DateTimeSafe $cs.FullScanStartTime) -> $(Format-DateTimeSafe $cs.FullScanEndTime) (Durata: $fDur | Origine: $fSrc | Overdue: $($cs.FullScanOverdue) | Richiesta: $($cs.FullScanRequired))")
    } else {
        $lines.Add("  Ultima Scansione Completa: Mai eseguita (Overdue: $($cs.FullScanOverdue) | Richiesta: $($cs.FullScanRequired))")
    }
} else {
    $lines.Add('  Impossibile leggere Get-MpComputerStatus.')
}

$lines.Add('')
$lines.Add('--- [5] CONFIGURAZIONE LIMITI CPU, THROTTLING & ESCLUSIONI ---')
$statusLabel = if ($limitOk) { "OTTIMALE (Profilo Slow $MaxCpuTarget% attivo su tutti i parametri)" } else { "NON OTTIMALE -> " + ($limitReasons -join '; ') }
$lines.Add("  Valutazione Profilo Slow10: $statusLabel")
if ($pref) {
    $dirDesc = switch ([int]$pref.RealTimeScanDirection) { 0 {'0 = In + Out (entrambi)'} 1 {'1 = Solo Incoming (lettura)'} 2 {'2 = Solo Outgoing (scrittura)'} default {[string]$pref.RealTimeScanDirection} }
    $lines.Add("  ScanAvgCPULoadFactor:          $cpuCap%   (Target: <= $MaxCpuTarget%)")
    $lines.Add("  EnableLowCpuPriority:          $lowPrio  (Target: True)")
    $lines.Add("  ThrottleForScheduledScanOnly:  $schedOnly  (Target: False -> altrimenti real-time e cache NON vengono limitati)")
    $lines.Add("  DisableCpuThrottleOnIdleScans: $idleNoThrot  (Target: False -> altrimenti toglie il limite quando il PC e in idle)")
    $lines.Add("  DisableCacheMaintenance:       $cacheMaintOff  (Target: True -> evita scansioni cache di sistema)")
    $lines.Add("  ScanOnlyIfIdleEnabled:         $onlyIdle | DisableCatchupQuick: $catchupQOff | DisableCatchupFull: $catchupFOff")
    $lines.Add("  RealTimeScanDirection:         $dirDesc | AsyncInspection: $($pref.AllowSwitchToAsyncInspection)")
    $lines.Add("  Archivi/Script/Behavior Off:   DisableArchive=$($pref.DisableArchiveScanning) | DisableScript=$($pref.DisableScriptScanning) | DisableBehavior=$($pref.DisableBehaviorMonitoring)")
    $lines.Add("  Pianificazione:                Day=$($pref.ScanScheduleDay) (0=Ogni giorno) | QuickTime=$($pref.ScanScheduleQuickScanTime) | FullTime=$($pref.ScanScheduleTime)")

    $exPath = @($pref.ExclusionPath)
    $exProc = @($pref.ExclusionProcess)
    $exExt  = @($pref.ExclusionExtension)
    if ($isAdmin) {
        $lines.Add("  Esclusioni Percorsi ($($exPath.Count)): $(if($exPath.Count -gt 0){$exPath -join '; '}else{'Nessuna'})")
        $lines.Add("  Esclusioni Processi ($($exProc.Count)): $(if($exProc.Count -gt 0){$exProc -join '; '}else{'Nessuna'})")
        $lines.Add("  Esclusioni Estens.  ($($exExt.Count)):  $(if($exExt.Count -gt 0){$exExt -join '; '}else{'Nessuna'})")
    } else {
        $lines.Add("  Esclusioni configurate:        [Avvia come Amministratore (es. opzione [2] nel menu CMD) per visualizzarle]")
    }
}

$lines.Add('')
$lines.Add('--- [6] MINACCE RILEVATE / QUARANTENA ---')
if ($threats.Count -eq 0) {
    $lines.Add('  Nessuna minaccia rilevata o attiva nella cronologia recente.')
} else {
    foreach ($th in ($threats | Select-Object -First 8)) {
        $tInfo = $threatCatalog[[string]$th.ThreatID]
        $tName = if ($tInfo) { $tInfo.ThreatName } else { "ThreatID $($th.ThreatID)" }
        $resList = if ($th.Resources) { ($th.Resources -join '; ') } else { 'N/D' }
        $lines.Add("  [$($th.InitialDetectionTime)] $tName | Processo: $($th.ProcessName) | Successo Azione: $($th.ActionSuccess) | Risorse: $resList")
    }
}

$lines.Add('')
$lines.Add("--- [7] LOG EVENTI OPERATIVI DEFENDER (ultimi $($eventsText.Count), integrali) ---")
foreach ($et in $eventsText) {
    $lines.Add("  $et")
}

if ($deepTraceSection.Count -gt 0) {
    foreach ($dl in $deepTraceSection) {
        $lines.Add($dl)
    }
}

$formatted = ($lines -join "`r`n")

$result = [pscustomobject]@{
    ok               = $true
    is_admin         = $isAdmin
    cpu_percent      = $defCpuPct
    ws_mib           = $defWsMB
    priv_mib         = $defPrivMB
    total_def_ws_mib = $totalDefWsMB
    read_mb_s        = $defReadMBs
    write_mb_s       = $defWriteMBs
    io_mb_s          = $defIoMBs
    threads          = $defThreads
    realtime_enabled = $rtEnabled
    tamper_protected = $tamper
    scan_cpu_cap     = $cpuCap
    low_priority     = $lowPrio
    sched_only       = $schedOnly
    idle_no_throttle = $idleNoThrot
    limit_active     = $limitOk
    activity_summary = $activitySummary
    top_io_processes = $topIoProcs
    events           = $eventsText
    formatted_report = $formatted
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 6
} else {
    Write-Output $formatted
    if ($PauseAtEnd) {
        Write-Host ''
        Read-Host 'Premi INVIO per tornare al menu' | Out-Null
    }
}
