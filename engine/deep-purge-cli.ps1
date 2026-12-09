$ErrorActionPreference = 'Continue'
$engineRoot = $PSScriptRoot
$deepScript = Join-Path $engineRoot 'deep-purge-all.ps1'
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

while ($true) {
    Clear-Host
    Write-Host '================================================================================' -ForegroundColor Cyan
    Write-Host '  CONTROLRAM - SVUOTA TUTTO (WSL + CONTAINER + PROCESSI VAD + KERNEL & LOG)' -ForegroundColor Cyan
    Write-Host '================================================================================' -ForegroundColor Cyan

    $raw = & $deepScript -InspectOnly | Select-Object -Last 1
    $info = $raw | ConvertFrom-Json
    $sn = $info.snapshot

    Write-Host ''
    Write-Host ("  RAM Disponibile : {0,7:N1} / {1:N1} MiB" -f $sn.AvailMiB, $sn.PhysTotalMiB)
    Write-Host ("  Commit Totale   : {0,7:N1} / {1:N1} MiB" -f $sn.CommitTotMiB, $sn.CommitLimMiB)
    Write-Host ("  Kernel NonPaged : {0,7:N1} MiB | Kernel Paged: {1:N1} MiB" -f $sn.NonPagedMiB, $sn.PagedMiB)
    Write-Host ("  Mem. Compressa  : {0,7:N1} MiB | System Cache: {1:N1} MiB | Handle Globali: {2}" -f $sn.CompressionMiB, $sn.SysCacheMiB, $sn.Handles)
    Write-Host ''

    Write-Host '--- [A] WSL2 & CONTAINER RILEVATI ---' -ForegroundColor Yellow
    $wslCnt = @($info.wsl.processes).Count
    $cntCnt = @($info.containers.processes).Count
    Write-Host ("  WSL2       : Attivo={0} | Servizio Running={1} | Processi wsl/vmmem: {2}" -f $info.wsl.active, $info.wsl.service_running, $wslCnt)
    Write-Host ("  Container  : vmcompute={0} | Docker CLI={1} | Podman CLI={2} | Processi host/VM: {3}" -f $info.containers.vmcompute_running, $info.containers.docker_cli, $info.containers.podman_cli, $cntCnt)
    Write-Host ''

    Write-Host '--- [B] PROCESSI VAD / COMMIT ALTO / HANDLE LEAK RILEVATI ---' -ForegroundColor Yellow
    $vads = @($info.vad_candidates)
    $defaultPids = @()
    if ($vads.Count -eq 0) {
        Write-Host '  Nessun processo VAD/pesante rilevato sopra soglia (350 MiB o 5000 handle).' -ForegroundColor DarkGray
    } else {
        $idx = 1
        foreach ($v in $vads) {
            $mark = if ($v.default_selected) { '[*]' } else { '[ ]' }
            if ($v.default_selected) { $defaultPids += [int]$v.pid }
            $col = if ($v.default_selected) { 'White' } else { 'DarkGray' }
            Write-Host ("  {0,2}. {1} PID:{2,-6} {3,-18} Priv:{4,7:N1} MiB | WS:{5,6:N1} MiB | Hnd:{6,6} | {7}" -f $idx, $mark, $v.pid, $v.name, $v.priv_mib, $v.ws_mib, $v.handles, $v.reason) -ForegroundColor $col
            if ($v.cmd) {
                Write-Host ("        Cmd: {0}" -f $v.cmd) -ForegroundColor DarkGray
            }
            $idx++
        }
    }

    Write-Host ''
    Write-Host '================================================================================' -ForegroundColor Cyan
    Write-Host '  [1] Esegui SVUOTA TUTTO CONFERMATO (UAC): chiude VAD [*], WSL, Container e Kernel' -ForegroundColor Red
    Write-Host '  [2] Inserisci manualmente i PID VAD da chiudere + Svuota Tutto (UAC)'
    Write-Host '  [3] Solo WSL + Container + Svuota Kernel/Compressione/Log (UAC, NON chiude app)'
    Write-Host '  [4] Aggiorna analisi'
    Write-Host '  [0] Esci'
    Write-Host '================================================================================' -ForegroundColor Cyan
    $choice = Read-Host 'Scegli un''opzione [0-4]'

    if ($choice -eq '0') { break }
    if ($choice -eq '4' -or [string]::IsNullOrWhiteSpace($choice)) { continue }

    $killArg = @()
    if ($choice -eq '1') {
        $killArg = $defaultPids
        $confirm = Read-Host ("Confermi spegnimento WSL, Container, chiusura di {0} processi VAD [*] e purge finale Kernel? (SI/no)" -f $killArg.Count)
        if ($confirm -notin @('SI', 'si', 'Si', 'S', 's', 'YES', 'yes', 'Y', 'y')) {
            Write-Host 'Operazione annullata.' -ForegroundColor Yellow
            Start-Sleep -Seconds 1
            continue
        }
    } elseif ($choice -eq '2') {
        $rawPids = Read-Host 'Inserisci i PID separati da virgola (es. 13596,27384)'
        $parsed = @()
        foreach ($tok in ($rawPids -split '[,\s;]+')) {
            $num = 0
            if ([int]::TryParse($tok.Trim(), [ref]$num) -and $num -gt 4) { $parsed += $num }
        }
        $killArg = @($parsed | Select-Object -Unique)
    } elseif ($choice -eq '3') {
        $killArg = @()
    } else {
        continue
    }

    $resFile = Join-Path ([IO.Path]::GetTempPath()) ('ame-deep-purge-' + [guid]::NewGuid().ToString('N') + '.json')
    $argParts = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $deepScript + '"'), '-Execute', '-ResultPath', ('"' + $resFile + '"'))
    if ($killArg.Count -gt 0) {
        $argParts += @('-KillPids', ($killArg -join ','))
    }

    Write-Host ''
    Write-Host 'Esecuzione in corso con privilegi Amministratore (conferma UAC)...' -ForegroundColor Yellow
    $isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    try {
        if ($isAdm) {
            $proc = Start-Process -FilePath $psExe -ArgumentList ($argParts -join ' ') -WindowStyle Hidden -Wait -PassThru
        } else {
            $proc = Start-Process -FilePath $psExe -ArgumentList ($argParts -join ' ') -Verb RunAs -WindowStyle Hidden -Wait -PassThru
        }
        if (Test-Path -LiteralPath $resFile) {
            $res = Get-Content -LiteralPath $resFile -Raw | ConvertFrom-Json
            try { [IO.File]::Delete($resFile) } catch {}
            Write-Host ''
            Write-Host '=== RISULTATO SVUOTA TUTTO ===' -ForegroundColor Green
            Write-Host ("  " + $res.message) -ForegroundColor Green
            foreach ($line in @($res.actions_log)) {
                Write-Host ("  - " + $line)
            }
            if ($res.kernel_message) {
                Write-Host ("  - Kernel: " + $res.kernel_message) -ForegroundColor Cyan
            }
        } else {
            Write-Host ("Esecuzione terminata con codice {0}." -f $proc.ExitCode) -ForegroundColor Yellow
        }
    } catch {
        Write-Host ("Operazione annullata o non riuscita: " + $_.Exception.Message) -ForegroundColor Red
        try { if (Test-Path -LiteralPath $resFile) { [IO.File]::Delete($resFile) } } catch {}
    }

    Write-Host ''
    Read-Host 'Premi INVIO per aggiornare lo stato o uscire' | Out-Null
}
