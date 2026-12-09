param(
    [switch]$InspectOnly,
    [switch]$Execute,
    [switch]$SkipWsl,
    [switch]$SkipContainers,
    [switch]$SkipKernelAndLogs,
    [string[]]$KillPids = @(),
    [switch]$AutoApproveVad,
    [int]$VadMinPrivateMiB = 350,
    [int]$VadMinHandles = 5000,
    [string]$ResultPath = ''
)

$ErrorActionPreference = 'Continue'
$engineRoot = $PSScriptRoot
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$ShutdownWsl = (-not $SkipWsl)
$StopContainers = (-not $SkipContainers)
$PurgeKernelAndLogs = (-not $SkipKernelAndLogs)

Add-Type @'
using System;
using System.Runtime.InteropServices;

public static class AmeDeepPurgeNative {
    [StructLayout(LayoutKind.Sequential)]
    public struct PERFORMANCE_INFORMATION {
        public uint cb;
        public UIntPtr CommitTotal;
        public UIntPtr CommitLimit;
        public UIntPtr CommitPeak;
        public UIntPtr PhysicalTotal;
        public UIntPtr PhysicalAvailable;
        public UIntPtr SystemCache;
        public UIntPtr KernelTotal;
        public UIntPtr KernelPaged;
        public UIntPtr KernelNonpaged;
        public UIntPtr PageSize;
        public uint HandleCount;
        public uint ProcessCount;
        public uint ThreadCount;
    }

    [DllImport("psapi.dll", SetLastError = true)]
    public static extern bool GetPerformanceInfo(out PERFORMANCE_INFORMATION pPerformanceInformation, uint cb);
}
'@

function Get-DeepMemSnap {
    $pi = New-Object AmeDeepPurgeNative+PERFORMANCE_INFORMATION
    $pi.cb = [uint32][Runtime.InteropServices.Marshal]::SizeOf($pi)
    [void][AmeDeepPurgeNative]::GetPerformanceInfo([ref]$pi, $pi.cb)
    $ps = [double]$pi.PageSize.ToUInt64()
    $compMiB = 0.0
    try {
        $mc = Get-Process -Name 'MemCompression' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($mc) { $compMiB = [math]::Round($mc.WorkingSet64 / 1MB, 1) }
    } catch {}
    return [pscustomobject]@{
        PhysTotalMiB    = [math]::Round(($pi.PhysicalTotal.ToUInt64() * $ps) / 1MB, 1)
        AvailMiB        = [math]::Round(($pi.PhysicalAvailable.ToUInt64() * $ps) / 1MB, 1)
        CommitTotMiB    = [math]::Round(($pi.CommitTotal.ToUInt64() * $ps) / 1MB, 1)
        CommitLimMiB    = [math]::Round(($pi.CommitLimit.ToUInt64() * $ps) / 1MB, 1)
        SysCacheMiB     = [math]::Round(($pi.SystemCache.ToUInt64() * $ps) / 1MB, 1)
        NonPagedMiB     = [math]::Round(($pi.KernelNonpaged.ToUInt64() * $ps) / 1MB, 1)
        PagedMiB        = [math]::Round(($pi.KernelPaged.ToUInt64() * $ps) / 1MB, 1)
        Handles         = [int]$pi.HandleCount
        CompressionMiB  = $compMiB
    }
}

function Write-DeepResult($Obj) {
    $json = $Obj | ConvertTo-Json -Depth 6 -Compress
    if (-not [string]::IsNullOrWhiteSpace($ResultPath)) {
        try { [IO.File]::WriteAllText($ResultPath, $json, (New-Object Text.UTF8Encoding($false))) } catch {}
    }
    Write-Output $json
}

# Build safety protected PID & name sets
$cimProcs = @(Get-CimInstance -ClassName Win32_Process -Property ProcessId, ParentProcessId, Name, CommandLine -ErrorAction SilentlyContinue)
$cimById = @{}
foreach ($cp in $cimProcs) {
    $cimById[[int]$cp.ProcessId] = $cp
}

$protectedPids = New-Object 'System.Collections.Generic.HashSet[int]'
[void]$protectedPids.Add(0)
[void]$protectedPids.Add(4)
# Protect self and ancestor chain so calling terminal/dashboard/agent is never killed
$cur = [int]$PID
for ($hop = 0; $hop -lt 16 -and $cur -gt 4; $hop++) {
    [void]$protectedPids.Add($cur)
    if ($cimById.ContainsKey($cur)) {
        $cur = [int]$cimById[$cur].ParentProcessId
    } else { break }
}
# Protect active ControlRAM agent PID if running
try {
    $statusPath = Join-Path $engineRoot 'reports\agent\status.json'
    if (Test-Path -LiteralPath $statusPath) {
        $st = Get-Content -LiteralPath $statusPath -Raw | ConvertFrom-Json
        if ($st -and $st.process_id) { [void]$protectedPids.Add([int]$st.process_id) }
    }
} catch {}

# Names strictly protected from VAD termination
$coreProtectedNames = @(
    'system', 'idle', 'registry', 'memcompression', 'smss', 'csrss', 'wininit', 'winlogon',
    'services', 'lsass', 'svchost', 'dwm', 'explorer', 'sihost', 'taskhostw', 'ctfmon', 'conhost',
    'fontdrvhost', 'runtimebroker', 'searchindexer', 'searchhost', 'startmenuexperiencehost',
    'shellexperiencehost', 'shellhost', 'applicationframehost', 'textinputhost', 'dllhost', 'audiodg',
    'msmpeng', 'nissrv', 'securityhealthservice', 'securityhealthsystray', 'sysmon64', 'sysmon',
    'processlens.guardian.service', 'nvcontainer', 'nvdisplay.container', 'sqlservr', 'sqlwriter',
    'ame', 'ame-browser-host', 'antigravity', 'language_server', 'language_server_windows_x64'
)

$wslProcNames = @('vmmemwsl', 'vmmem', 'wsl', 'wslhost', 'wslrelay', 'wslservice')
$containerProcNames = @('vmwp', 'vmcompute', 'docker', 'dockerd', 'com.docker.backend', 'com.docker.build', 'com.docker.dev-envs', 'podman', 'gvproxy', 'vpnkit')
$vadWorkerNames = @('python', 'pythonw', 'python3', 'uvicorn', 'node', 'deno', 'bun', 'java', 'javaw', 'dotnet', 'php', 'ruby', 'cargo', 'rustc', 'tiworker', 'mpcmdrun', 'esbuild', 'ts-node', 'chrome', 'firefox', 'msedge', 'msedgewebview2')

$netProcs = @(Get-Process -ErrorAction SilentlyContinue)
$wslList = @()
$containerList = @()
$vadCandidates = @()

foreach ($np in $netProcs) {
    $procId = [int]$np.Id
    $pName = [string]$np.ProcessName
    $pLower = $pName.ToLowerInvariant()
    $privMiB = [math]::Round($np.PrivateMemorySize64 / 1MB, 1)
    $wsMiB = [math]::Round($np.WorkingSet64 / 1MB, 1)
    $hnd = [int]$np.HandleCount
    $cmdLine = if ($cimById.ContainsKey($procId) -and $cimById[$procId].CommandLine) { [string]$cimById[$procId].CommandLine } else { '' }
    if ($cmdLine.Length -gt 130) { $cmdLine = $cmdLine.Substring(0, 127) + '...' }

    if ($wslProcNames -contains $pLower) {
        $wslList += [pscustomobject]@{ pid = $procId; name = $pName; priv_mib = $privMiB; ws_mib = $wsMiB; handles = $hnd; cmd = $cmdLine }
        continue
    }
    if ($containerProcNames -contains $pLower) {
        $containerList += [pscustomobject]@{ pid = $procId; name = $pName; priv_mib = $privMiB; ws_mib = $wsMiB; handles = $hnd; cmd = $cmdLine }
        continue
    }

    if ($protectedPids.Contains($procId)) { continue }
    if ($coreProtectedNames -contains $pLower) { continue }
    # Protect ControlRAM dashboard/agent PowerShell processes
    if ($pLower -in @('powershell', 'pwsh') -and $cmdLine -match 'agent\.ps1|agent-dashboard\.ps1|hub\.ps1|start-agent\.ps1|deep-purge-all\.ps1|deep-purge-cli\.ps1') { continue }

    $isHandleLeak = ($hnd -ge $VadMinHandles)
    $isHeavyWorker = (($vadWorkerNames -contains $pLower) -and ($privMiB -ge $VadMinPrivateMiB -or $hnd -ge 2500))
    $isHeavyOther = ($privMiB -ge [math]::Max($VadMinPrivateMiB * 2, 700))

    if ($isHandleLeak -or $isHeavyWorker -or $isHeavyOther) {
        $reason = @()
        if ($isHandleLeak) { $reason += "Handle Leak ($hnd)" }
        if ($privMiB -ge $VadMinPrivateMiB) { $reason += "Commit Alto ($privMiB MiB)" }
        if ($hnd -ge 2500 -and -not $isHandleLeak) { $reason += "Handle Elevati ($hnd)" }
        $isInteractiveApp = ($pLower -in @('chrome', 'firefox', 'msedge', 'msedgewebview2', 'brave', 'opera', 'gemini', 'claude', 'chatgpt', 'code', 'cursor', 'discord', 'slack'))
        $vadCandidates += [pscustomobject]@{
            pid = $procId
            name = $pName
            priv_mib = $privMiB
            ws_mib = $wsMiB
            handles = $hnd
            is_browser = $isInteractiveApp
            default_selected = ($isHandleLeak -or (-not $isInteractiveApp))
            reason = ($reason -join ' + ')
            cmd = $cmdLine
        }
    }
}

$vadCandidates = @($vadCandidates | Sort-Object @{Expression={if($_.default_selected){0}else{1}}}, @{Expression={$_.priv_mib};Descending=$true}, @{Expression={$_.handles};Descending=$true})

# Check container/WSL services & Docker daemon
$wslServiceRunning = $false
try {
    $ws = Get-Service -Name 'WSLService' -ErrorAction SilentlyContinue
    if ($ws -and $ws.Status -eq 'Running') { $wslServiceRunning = $true }
} catch {}
$dockerAvailable = [bool](Get-Command 'docker' -ErrorAction SilentlyContinue)
$podmanAvailable = [bool](Get-Command 'podman' -ErrorAction SilentlyContinue)
$vmcomputeRunning = $false
try {
    $vc = Get-Service -Name 'vmcompute' -ErrorAction SilentlyContinue
    if ($vc -and $vc.Status -eq 'Running') { $vmcomputeRunning = $true }
} catch {}

$before = Get-DeepMemSnap

if ($InspectOnly -or -not $Execute) {
    Write-DeepResult @{
        ok = $true
        mode = 'inspect'
        is_admin = $isAdmin
        snapshot = $before
        wsl = @{
            active = ($wslServiceRunning -or $wslList.Count -gt 0)
            service_running = $wslServiceRunning
            processes = $wslList
        }
        containers = @{
            vmcompute_running = $vmcomputeRunning
            docker_cli = $dockerAvailable
            podman_cli = $podmanAvailable
            processes = $containerList
        }
        vad_candidates = $vadCandidates
    }
    exit 0
}

# --- EXECUTE MODE ---
if (-not $isAdmin) {
    Write-DeepResult @{
        ok = $false
        requires_admin = $true
        message = 'Privilegi Amministratore (UAC) richiesti per eseguire lo svuotamento totale (WSL, Container, VAD e Kernel).'
    }
    exit 2
}

$actionsLog = New-Object System.Collections.Generic.List[string]
$vadKilledCount = 0
$vadKilledDetails = @()
$wslStopped = $false
$containersStoppedCount = 0

# 1. Terminate approved VAD / Leak processes
$pidsToKill = @()
if ($KillPids -and $KillPids.Count -gt 0) {
    $parsedPids = New-Object 'System.Collections.Generic.List[int]'
    foreach ($kpRaw in @($KillPids)) {
        foreach ($tok in ([string]$kpRaw -split '[,;\s]+')) {
            $tmpId = 0
            if ([int]::TryParse($tok.Trim(), [ref]$tmpId) -and $tmpId -gt 4) {
                [void]$parsedPids.Add($tmpId)
            }
        }
    }
    $pidsToKill = @($parsedPids | Select-Object -Unique)
} elseif ($AutoApproveVad) {
    $pidsToKill = @($vadCandidates | Where-Object { $_.default_selected } | ForEach-Object { [int]$_.pid })
}

foreach ($kPid in $pidsToKill) {
    if ($protectedPids.Contains([int]$kPid)) { continue }
    try {
        $tp = Get-Process -Id $kPid -ErrorAction SilentlyContinue
        if (-not $tp) { continue }
        $tName = [string]$tp.ProcessName
        if ($coreProtectedNames -contains $tName.ToLowerInvariant()) { continue }
        $privNow = [math]::Round($tp.PrivateMemorySize64 / 1MB, 1)
        $hndNow = [int]$tp.HandleCount
        Stop-Process -Id $kPid -Force -ErrorAction Stop
        $vadKilledCount++
        $vadKilledDetails += "$tName (PID ${kPid}: $privNow MiB, $hndNow hnd)"
    } catch {}
}
if ($vadKilledCount -gt 0) {
    $actionsLog.Add("Terminati $vadKilledCount processi VAD/leak: " + ($vadKilledDetails -join '; '))
}

# 2. Shutdown WSL cleanly then mop up stray WSL host processes
if ($ShutdownWsl) {
    try {
        $wslExe = Get-Command 'wsl.exe' -ErrorAction SilentlyContinue
        if ($wslExe) {
            $pWsl = Start-Process -FilePath $wslExe.Source -ArgumentList '--shutdown' -WindowStyle Hidden -PassThru -ErrorAction SilentlyContinue
            if ($pWsl) { [void]$pWsl.WaitForExit(10000) }
            $wslStopped = $true
        }
        Start-Sleep -Milliseconds 800
        foreach ($wn in @('wsl', 'wslhost', 'wslrelay', 'vmmemWSL')) {
            Get-Process -Name $wn -ErrorAction SilentlyContinue | ForEach-Object {
                if (-not $protectedPids.Contains([int]$_.Id)) {
                    Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
                }
            }
        }
        $actionsLog.Add('WSL2 arrestato completamente (wsl --shutdown + chiusura vmmemWSL/wslhost).')
    } catch {
        $actionsLog.Add("Avviso WSL: $($_.Exception.Message)")
    }
}

# 3. Stop Containers (Docker / Podman / Hyper-V Host Compute / VM worker)
if ($StopContainers) {
    try {
        if ($dockerAvailable) {
            $runningIds = @(& docker ps -q 2>$null | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($runningIds.Count -gt 0) {
                & docker stop -t 5 @runningIds 2>$null | Out-Null
                $containersStoppedCount += $runningIds.Count
            }
        }
        if ($podmanAvailable) {
            $pIds = @(& podman ps -q 2>$null | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($pIds.Count -gt 0) {
                & podman stop -t 5 @pIds 2>$null | Out-Null
                $containersStoppedCount += $pIds.Count
            }
            & podman machine stop 2>$null | Out-Null
        }
        foreach ($cn in @('com.docker.backend', 'com.docker.build', 'com.docker.dev-envs', 'dockerd', 'gvproxy', 'vpnkit', 'vmwp')) {
            Get-Process -Name $cn -ErrorAction SilentlyContinue | ForEach-Object {
                if (-not $protectedPids.Contains([int]$_.Id)) {
                    Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
                    $containersStoppedCount++
                }
            }
        }
        try {
            $vcSvc = Get-Service -Name 'vmcompute' -ErrorAction SilentlyContinue
            if ($vcSvc -and $vcSvc.Status -eq 'Running') {
                Stop-Service -Name 'vmcompute' -Force -ErrorAction SilentlyContinue
                $actionsLog.Add('Servizio vmcompute (Container/Hyper-V Compute) arrestato.')
            }
        } catch {}
        $actionsLog.Add("Container/VM worker arrestati (elementi gestiti: $containersStoppedCount).")
    } catch {
        $actionsLog.Add("Avviso Container: $($_.Exception.Message)")
    }
}

# 4. Final Memory Compression Flush + Kernel Purge + Logs Cleanup
$compFreedMiB = 0.0
$kernelMsg = ''
$listsPurged = 0
$logsRemoved = 0
if ($PurgeKernelAndLogs) {
    # Optional compression drain pulse before final NT list purge
    try {
        $clientCs = Join-Path $engineRoot 'src\resource-api-client.cs'
        $dllPath = Join-Path $engineRoot 'build\ame-resource-api.dll'
        if ((Test-Path -LiteralPath $clientCs) -and (Test-Path -LiteralPath $dllPath)) {
            if (-not ('AmeHub.ResourceApiClient' -as [type])) {
                Add-Type -Path $clientCs -ErrorAction SilentlyContinue
            }
            $cli = New-Object AmeHub.ResourceApiClient($dllPath)
            try {
                $pfBytes = [double]$cli.PulseFlushMemory([uint64]1024MB)
                $compFreedMiB = [math]::Round($pfBytes / 1MB, 1)
            } finally {
                $cli.Dispose()
            }
        }
    } catch {}

    try {
        $purgeScript = Join-Path $engineRoot 'purge-kernel-memory.ps1'
        if (Test-Path -LiteralPath $purgeScript) {
            $kRaw = (& $purgeScript -CleanLogs 2>$null | Select-Object -Last 1)
            if ($kRaw) {
                $kObj = $kRaw | ConvertFrom-Json
                if ($kObj) {
                    $listsPurged = [int]$kObj.lists_purged
                    $logsRemoved = [int]$kObj.logs_removed
                    $kernelMsg = [string]$kObj.message
                }
            }
        }
    } catch {}
    $actionsLog.Add("Pulizia finale Kernel/Compressione/Log completata ($listsPurged/4 liste NT, compressione -${compFreedMiB} MiB, log rimossi: $logsRemoved).")
}

Start-Sleep -Milliseconds 600
$after = Get-DeepMemSnap

$availGain = [math]::Round($after.AvailMiB - $before.AvailMiB, 1)
$commitDrop = [math]::Round($before.CommitTotMiB - $after.CommitTotMiB, 1)
$npDrop = [math]::Round($before.NonPagedMiB - $after.NonPagedMiB, 1)
$pgDrop = [math]::Round($before.PagedMiB - $after.PagedMiB, 1)
$hndDrop = $before.Handles - $after.Handles

$summaryMsg = "SVUOTA TUTTO COMPLETATO: RAM libera {0:N1} -> {1:N1} MiB ({2:+0.0;-0.0;0.0}) | Commit -{3:N1} MiB | NonPaged -{4:N1} MiB | Handle -{5} | VAD chiusi: {6} | WSL off: {7}." -f `
    $before.AvailMiB, $after.AvailMiB, $availGain, $commitDrop, $npDrop, $hndDrop, $vadKilledCount, $wslStopped

Write-DeepResult @{
    ok = $true
    requires_admin = $false
    before = $before
    after = $after
    avail_gain_mib = $availGain
    commit_drop_mib = $commitDrop
    nonpaged_drop_mib = $npDrop
    paged_drop_mib = $pgDrop
    handles_drop = $hndDrop
    comp_freed_mib = $compFreedMiB
    vad_killed_count = $vadKilledCount
    vad_killed = $vadKilledDetails
    wsl_stopped = $wslStopped
    containers_stopped = $containersStoppedCount
    lists_purged = $listsPurged
    logs_removed = $logsRemoved
    actions_log = @($actionsLog)
    kernel_message = $kernelMsg
    message = $summaryMsg
}
exit 0
