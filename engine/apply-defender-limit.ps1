param(
    [ValidateSet('Slow10','StopScan','Pause10Min','ResumeRealtime','DeepTrace5s')][string]$Action = 'Slow10',
    [int]$MaxCpu = 10,
    [string]$WorkspaceRoot = '',
    [string]$ResultPath = ''
)

$ErrorActionPreference = 'Stop'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $msg = 'Privilegi di Amministratore richiesti per modificare Windows Defender.'
    if ($ResultPath) {
        [IO.File]::WriteAllText($ResultPath, (@{ok=$false;requires_admin=$true;message=$msg}|ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
    }
    Write-Error $msg
    exit 2
}

if ($MaxCpu -lt 5) { $MaxCpu = 5 }
if ($MaxCpu -gt 100) { $MaxCpu = 100 }
if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) {
    $WorkspaceRoot = Split-Path -Path $PSScriptRoot -Parent
}

function Write-DefResult($Obj) {
    $json = $Obj | ConvertTo-Json -Depth 5 -Compress
    if (-not [string]::IsNullOrWhiteSpace($ResultPath)) {
        try { [IO.File]::WriteAllText($ResultPath, $json, (New-Object Text.UTF8Encoding($false))) } catch {}
    }
    Write-Output $json
}

if ($Action -eq 'DeepTrace5s') {
    $etlPath = Join-Path ([IO.Path]::GetTempPath()) ('ame-def-trace-' + [guid]::NewGuid().ToString('N') + '.etl')
    try {
        New-MpPerformanceRecording -RecordTo $etlPath -Seconds 5 -ErrorAction Stop | Out-Null
        $rep = Get-MpPerformanceReport -Path $etlPath -TopProcesses 6 -TopPaths 6 -TopExtensions 5 -ErrorAction Stop | Out-String
        Write-DefResult @{
            ok = $true
            action = 'DeepTrace5s'
            report = $rep.Trim()
            message = 'Analisi profonda Windows Defender (5 secondi) completata.'
        }
        exit 0
    } catch {
        Write-DefResult @{
            ok = $false
            action = 'DeepTrace5s'
            report = ''
            message = 'Analisi profonda non riuscita: ' + $_.Exception.Message
        }
        exit 1
    } finally {
        try { if (Test-Path -LiteralPath $etlPath) { [IO.File]::Delete($etlPath) } } catch {}
    }
}

if ($Action -eq 'ResumeRealtime') {
    Set-MpPreference -DisableRealtimeMonitoring $false `
                     -ScanAvgCPULoadFactor $MaxCpu `
                     -ThrottleForScheduledScanOnly $false `
                     -DisableCpuThrottleOnIdleScans $false `
                     -EnableLowCpuPriority $true `
                     -ErrorAction Stop
    Write-DefResult @{
        ok = $true
        action = 'ResumeRealtime'
        message = "Protezione Real-Time di Windows Defender RIATTIVATA con limite lento al $MaxCpu%."
    }
    exit 0
}

if ($Action -eq 'Pause10Min') {
    $stoppedMp = 0
    try {
        Get-Process -Name 'MpCmdRun' -ErrorAction SilentlyContinue | ForEach-Object {
            Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
            $stoppedMp++
        }
    } catch {}

    $cs = Get-MpComputerStatus -ErrorAction SilentlyContinue
    if ($cs -and $cs.IsTamperProtected) {
        Write-DefResult @{
            ok = $false
            action = 'Pause10Min'
            message = "Impossibile mettere in pausa Real-Time: Tamper Protection (Protezione antimanomissione) attiva. Disattivala da Sicurezza di Windows o usa Limite 5-10%."
        }
        exit 1
    }

    Set-MpPreference -DisableRealtimeMonitoring $true -ErrorAction Stop
    # Watchdog di sicurezza indipendente: riattiva Defender Real-Time dopo 10 minuti anche se ControlRAM viene chiuso
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $restoreCmd = "Start-Sleep -Seconds 600; try { Set-MpPreference -DisableRealtimeMonitoring `$false -ScanAvgCPULoadFactor $MaxCpu -EnableLowCpuPriority `$true -ErrorAction SilentlyContinue } catch {}"
    Start-Process -FilePath $psExe -ArgumentList @('-NoProfile','-NonInteractive','-WindowStyle','Hidden','-ExecutionPolicy','Bypass','-Command',$restoreCmd) -WindowStyle Hidden | Out-Null

    Write-DefResult @{
        ok = $true
        action = 'Pause10Min'
        stopped_scans = $stoppedMp
        pause_seconds = 600
        message = "Windows Defender: scansioni fermate ($stoppedMp) e Real-Time in PAUSA per 10 minuti (ripristino automatico garantito)."
    }
    exit 0
}

if ($Action -eq 'StopScan') {
    $stoppedMp = 0
    try {
        Get-Process -Name 'MpCmdRun' -ErrorAction SilentlyContinue | ForEach-Object {
            Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
            $stoppedMp++
        }
    } catch {}
    Set-MpPreference -ScanAvgCPULoadFactor 5 `
                     -ThrottleForScheduledScanOnly $false `
                     -DisableCpuThrottleOnIdleScans $false `
                     -EnableLowCpuPriority $true `
                     -DisableCatchupQuickScan $true `
                     -DisableCatchupFullScan $true `
                     -DisableCacheMaintenance $true `
                     -ScanOnlyIfIdleEnabled $true `
                     -ErrorAction Stop
    Write-DefResult @{
        ok = $true
        action = 'StopScan'
        stopped_scans = $stoppedMp
        message = "Scansioni Defender fermate ($stoppedMp processi MpCmdRun terminati) + limite CPU ridotto al minimo 5% con priorita bassa."
    }
    exit 0
}

# Default: Action -eq 'Slow10' (Modalita Lenta 10% + Priorita Bassa + Stop Catchup + Esclusioni Dev + Flush Firme)
Set-MpPreference -ScanAvgCPULoadFactor $MaxCpu `
                 -ThrottleForScheduledScanOnly $false `
                 -DisableCpuThrottleOnIdleScans $false `
                 -EnableLowCpuPriority $true `
                 -AllowSwitchToAsyncInspection $true `
                 -DisableCatchupQuickScan $true `
                 -DisableCatchupFullScan $true `
                 -ScanOnlyIfIdleEnabled $true `
                 -DisableCacheMaintenance $true `
                 -ErrorAction Stop

try {
    $buildPath = Join-Path $PSScriptRoot 'build'
    $reportsPath = Join-Path $PSScriptRoot 'reports'
    $toExclude = @($WorkspaceRoot, $buildPath, $reportsPath) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and (Test-Path -LiteralPath $_) }
    if ($toExclude.Count -gt 0) {
        Add-MpPreference -ExclusionPath $toExclude -ErrorAction SilentlyContinue
    }
} catch {}

try {
    $mpCmd = Get-ChildItem 'C:\ProgramData\Microsoft\Windows Defender\Platform\*\MpCmdRun.exe' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $mpCmd -and (Test-Path -LiteralPath 'C:\Program Files\Windows Defender\MpCmdRun.exe')) {
        $mpCmd = Get-Item -LiteralPath 'C:\Program Files\Windows Defender\MpCmdRun.exe'
    }
    if ($mpCmd) {
        $proc = Start-Process -FilePath $mpCmd.FullName -ArgumentList '-RemoveDefinitions', '-DynamicSignatures' -WindowStyle Hidden -PassThru -ErrorAction SilentlyContinue
        if ($proc) { [void]$proc.WaitForExit(4000) }
    }
} catch {}

$mp = Get-MpPreference -ErrorAction Stop
$applied = ($mp.ScanAvgCPULoadFactor -le $MaxCpu) -and (-not $mp.ThrottleForScheduledScanOnly) -and (-not $mp.DisableCpuThrottleOnIdleScans) -and ($mp.EnableLowCpuPriority -eq $true)
if (-not $applied) {
    $errMsg = "Verifica Windows Defender fallita: ScanAvgCPULoadFactor=$($mp.ScanAvgCPULoadFactor), OnlySched=$($mp.ThrottleForScheduledScanOnly), NoThrottleIdle=$($mp.DisableCpuThrottleOnIdleScans), LowPrio=$($mp.EnableLowCpuPriority)"
    Write-DefResult @{ ok = $false; action = 'Slow10'; message = $errMsg }
    exit 1
}

Write-DefResult @{
    ok = $true
    action = 'Slow10'
    actual_cpu = [int]$mp.ScanAvgCPULoadFactor
    low_priority = [bool]$mp.EnableLowCpuPriority
    message = "Defender impostato in MODALITA LENTA al $($mp.ScanAvgCPULoadFactor)% CPU (LowPriority=True, Catchup=Off, CacheMaint=Off, SoloIdle=True)."
}
exit 0
