param()
$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -eq 'Core'){& powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File $PSCommandPath;return}
. (Join-Path $PSScriptRoot 'agent-state.ps1')
. (Join-Path $PSScriptRoot 'process-reduction-api.ps1')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# --- Modulo Nativo Misurazione CPU ad Altissima Efficienza (Zero Overhead) ---
try {
    Add-Type @'
    using System;
    using System.Runtime.InteropServices;

    public static class AmeCpuMeter {
        [StructLayout(LayoutKind.Sequential)]
        public struct FILETIME {
            public uint dwLowDateTime;
            public uint dwHighDateTime;
            public ulong ToUInt64() {
                return ((ulong)dwHighDateTime << 32) | (ulong)dwLowDateTime;
            }
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetSystemTimes(out FILETIME lpIdleTime, out FILETIME lpKernelTime, out FILETIME lpUserTime);

        private static ulong _prevIdle = 0;
        private static ulong _prevKernel = 0;
        private static ulong _prevUser = 0;

        public static double GetSystemCpuUsage() {
            FILETIME idle, kernel, user;
            if (!GetSystemTimes(out idle, out kernel, out user)) return 0.0;
            ulong idleVal = idle.ToUInt64();
            ulong kernelVal = kernel.ToUInt64();
            ulong userVal = user.ToUInt64();

            if (_prevKernel == 0 && _prevUser == 0) {
                _prevIdle = idleVal;
                _prevKernel = kernelVal;
                _prevUser = userVal;
                return 0.0;
            }
            ulong deltaIdle = idleVal - _prevIdle;
            ulong deltaKernel = kernelVal - _prevKernel;
            ulong deltaUser = userVal - _prevUser;

            _prevIdle = idleVal;
            _prevKernel = kernelVal;
            _prevUser = userVal;

            ulong total = deltaKernel + deltaUser;
            if (total <= 0) return 0.0;
            if (deltaIdle > total) return 0.0;

            double pct = (double)(total - deltaIdle) * 100.0 / (double)total;
            if (pct < 0.0) pct = 0.0;
            if (pct > 100.0) pct = 100.0;
            return pct;
        }
    }
'@ -ErrorAction SilentlyContinue
} catch {}

# --- Palette Colori Professionale (Theme: Deep Cyber Slate) ---
$cBg = [Drawing.Color]::FromArgb(15, 23, 42)          # #0F172A Deep Slate Background
$cCardBg = [Drawing.Color]::FromArgb(30, 41, 59)      # #1E293B Card/Panel Background
$cCardAlt = [Drawing.Color]::FromArgb(22, 32, 51)     # #162033 Darker Slate Alternate
$cConsoleBg = [Drawing.Color]::FromArgb(10, 14, 23)   # #0A0E17 Terminal Console Background
$cText = [Drawing.Color]::FromArgb(248, 250, 252)     # #F8FAFC Bright White
$cTextDim = [Drawing.Color]::FromArgb(148, 163, 184)  # #94A3B8 Dim Muted Slate Text
$cCyanLight = [Drawing.Color]::FromArgb(56, 189, 248) # #38BDF8 Sky Cyan Accent
$cGreen = [Drawing.Color]::FromArgb(16, 185, 129)     # #10B981 Emerald Green
$cRed = [Drawing.Color]::FromArgb(239, 68, 68)        # #EF4444 Vibrant Coral Red
$cAmber = [Drawing.Color]::FromArgb(245, 158, 11)     # #F59E0B Amber Orange
$cViolet = [Drawing.Color]::FromArgb(139, 92, 246)    # #8B5CF6 Neon Violet

# --- Stili Pulsanti Professionali (Design Coerente Slate & Action Focus) ---
$cBtnBaseBg            = [Drawing.Color]::FromArgb(30, 41, 59)      # #1E293B Slate Base
$cBtnBaseBorder        = [Drawing.Color]::FromArgb(51, 65, 85)      # #334155 Slate 1px Border
$cBtnBaseText          = [Drawing.Color]::FromArgb(226, 232, 240)  # #E2E8F0 Clean Slate Text
$cBtnBaseHover         = [Drawing.Color]::FromArgb(51, 65, 85)      # #334155 Slate Hover

$cBtnPrimaryBg         = [Drawing.Color]::FromArgb(2, 132, 199)     # #0284C7 Blue/Cyan Primary CTA
$cBtnPrimaryBorder     = [Drawing.Color]::FromArgb(14, 165, 233)    # #0EA5E9
$cBtnPrimaryText       = [Drawing.Color]::White
$cBtnPrimaryHover      = [Drawing.Color]::FromArgb(3, 105, 161)     # #0369A1

$cBtnDangerBg          = [Drawing.Color]::FromArgb(45, 24, 30)       # #2D181E Muted Deep Burgundy
$cBtnDangerBorder      = [Drawing.Color]::FromArgb(127, 29, 29)      # #7F1D1D Crimson Border
$cBtnDangerText        = [Drawing.Color]::FromArgb(252, 165, 165)    # #FCA5A5 Soft Coral Text
$cBtnDangerHover       = [Drawing.Color]::FromArgb(127, 29, 29)      # #7F1D1D

$cBtnGreenActiveBg     = [Drawing.Color]::FromArgb(6, 78, 59)       # #064E3B Deep Emerald Active
$cBtnGreenActiveBorder = [Drawing.Color]::FromArgb(16, 185, 129)    # #10B981
$cBtnGreenActiveText   = [Drawing.Color]::FromArgb(209, 250, 229)   # #D1FAE5
$cBtnGreenActiveHover  = [Drawing.Color]::FromArgb(4, 120, 87)      # #047857

$cBtnVioletActiveBg    = [Drawing.Color]::FromArgb(76, 29, 149)     # #4C1D95 Royal Violet Active
$cBtnVioletActiveBorder= [Drawing.Color]::FromArgb(139, 92, 246)    # #8B5CF6
$cBtnVioletActiveText  = [Drawing.Color]::FromArgb(237, 233, 254)   # #EDE9FE
$cBtnVioletActiveHover = [Drawing.Color]::FromArgb(109, 40, 217)    # #6D28D9

$cBtnAmberBg           = [Drawing.Color]::FromArgb(69, 39, 12)      # #45270C Deep Amber Kernel Action
$cBtnAmberBorder       = [Drawing.Color]::FromArgb(217, 119, 6)     # #D97706
$cBtnAmberText         = [Drawing.Color]::FromArgb(253, 230, 138)   # #FDE68A
$cBtnAmberHover        = [Drawing.Color]::FromArgb(146, 64, 14)     # #92400E

# --- Finestra Principale ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$adminTag = if ($isAdmin) { ' [AMMINISTRATORE]' } else { '' }
$view = New-Object Windows.Forms.Form
$view.Text = 'ControlRAM v0.5.0 R22 - Dashboard' + $adminTag
$view.Size = New-Object Drawing.Size(1120, 820)
$view.MinimumSize = New-Object Drawing.Size(940, 680)
$view.StartPosition = 'CenterScreen'
$view.Font = New-Object Drawing.Font('Segoe UI', 9.5)
$view.BackColor = $cBg
$view.ForeColor = $cText
$dbProp = [System.Windows.Forms.Control].GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]::NonPublic -bor [System.Reflection.BindingFlags]::Instance)
if ($dbProp) { $dbProp.SetValue($view, $true, $null) }

# Layout verticale a 5 righe
$layout = New-Object Windows.Forms.TableLayoutPanel
$layout.Dock = 'Fill'
$layout.Padding = New-Object Windows.Forms.Padding(16, 14, 16, 14)
$layout.RowCount = 5
$layout.ColumnCount = 1
$layout.BackColor = $cBg

# Altezze righe: [Hero/KPI: 105px, Pulsanti: 82px, Info/Stato: 94px, Griglia: 100%, Console: 145px]
foreach($h in @(105, 82, 94, 0, 145)){
    $row = New-Object Windows.Forms.RowStyle
    if($h){$row.SizeType = 'Absolute'; $row.Height = $h}else{$row.SizeType = 'Percent'; $row.Height = 100}
    [void]$layout.RowStyles.Add($row)
}
$view.Controls.Add($layout)

# --- RIGA 0: KPI & Hero Cards (5 Riquadri Monitoraggio Vivaci) ---
$kpiTable = New-Object Windows.Forms.TableLayoutPanel
$kpiTable.Dock = 'Fill'
$kpiTable.ColumnCount = 5
$kpiTable.RowCount = 1
$kpiTable.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 8)
for($i=0; $i -lt 5; $i++){
    $col = New-Object Windows.Forms.ColumnStyle([Windows.Forms.SizeType]::Percent, 20)
    [void]$kpiTable.ColumnStyles.Add($col)
}
$layout.Controls.Add($kpiTable, 0, 0)

function New-KpiCard([string]$title, [string]$val, [string]$sub, [Drawing.Color]$valColor) {
    $p = New-Object Windows.Forms.Panel
    $p.Dock = 'Fill'
    $p.Margin = New-Object Windows.Forms.Padding(4, 0, 4, 0)
    $p.BackColor = $cCardBg
    $p.Padding = New-Object Windows.Forms.Padding(12, 8, 12, 8)

    $lblTitle = New-Object Windows.Forms.Label
    $lblTitle.Dock = 'Top'
    $lblTitle.Height = 20
    $lblTitle.Text = $title.ToUpper()
    $lblTitle.Font = New-Object Drawing.Font('Segoe UI', 8.5, [Drawing.FontStyle]::Bold)
    $lblTitle.ForeColor = $cTextDim

    $lblVal = New-Object Windows.Forms.Label
    $lblVal.Dock = 'Top'
    $lblVal.Height = 36
    $lblVal.Text = $val
    $lblVal.Font = New-Object Drawing.Font('Segoe UI', 13.5, [Drawing.FontStyle]::Bold)
    $lblVal.ForeColor = $valColor

    $lblSub = New-Object Windows.Forms.Label
    $lblSub.Dock = 'Fill'
    $lblSub.Text = $sub
    $lblSub.Font = New-Object Drawing.Font('Segoe UI', 8.5)
    $lblSub.ForeColor = $cTextDim

    [void]$p.Controls.Add($lblSub)
    [void]$p.Controls.Add($lblVal)
    [void]$p.Controls.Add($lblTitle)
    $p.Tag = @{Title=$lblTitle; Value=$lblVal; Sub=$lblSub}
    return $p
}

$cardStatus = New-KpiCard 'Stato Agente AME' 'INIZIALIZZAZIONE...' 'Controllo in corso' $cCyanLight
$cardRam    = New-KpiCard 'Pressione RAM' '...' 'Telemetria in acquisizione' $cCyanLight
$cardCpu    = New-KpiCard 'Attivita CPU' '...' 'EcoQoS: rilevamento...' $cCyanLight
$cardMode   = New-KpiCard 'Modalita Operativa' 'STANDARD' 'Multi-Lane Automatico' $cGreen
$cardSaving = New-KpiCard 'Memoria e Risparmio' '0.0 MiB' 'Compressione: N/D' $cGreen

$kpiTable.Controls.Add($cardStatus, 0, 0)
$kpiTable.Controls.Add($cardRam, 1, 0)
$kpiTable.Controls.Add($cardCpu, 2, 0)
$kpiTable.Controls.Add($cardMode, 3, 0)
$kpiTable.Controls.Add($cardSaving, 4, 0)

# --- RIGA 1: Barra Pulsanti di Controllo (Stile Professionale Slate & Focus) ---
$buttons = New-Object Windows.Forms.FlowLayoutPanel
$buttons.Dock = 'Fill'
$buttons.Margin = New-Object Windows.Forms.Padding(0, 2, 0, 4)
$buttons.BackColor = $cBg
$layout.Controls.Add($buttons, 0, 1)

function New-StyledButton(
    [string]$text,
    [Drawing.Size]$size,
    [Drawing.Color]$bg,
    [Drawing.Color]$border,
    [Drawing.Color]$textCol,
    [Drawing.Color]$hover
) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text
    $b.Size = $size
    $b.Margin = New-Object Windows.Forms.Padding(3, 4, 3, 4)
    $b.FlatStyle = [Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 1
    $b.FlatAppearance.BorderColor = $border
    $b.FlatAppearance.MouseOverBackColor = $hover
    $b.BackColor = $bg
    $b.ForeColor = $textCol
    $b.Font = New-Object Drawing.Font('Segoe UI', 9.25, [Drawing.FontStyle]::Bold)
    $b.Cursor = [Windows.Forms.Cursors]::Hand
    return $b
}

function Set-ButtonStyle(
    [Windows.Forms.Button]$b,
    [Drawing.Color]$bg,
    [Drawing.Color]$border,
    [Drawing.Color]$textCol,
    [Drawing.Color]$hover
) {
    $b.BackColor = $bg
    $b.FlatAppearance.BorderColor = $border
    $b.ForeColor = $textCol
    $b.FlatAppearance.MouseOverBackColor = $hover
}

$startBtn      = New-StyledButton 'Avvia Agente'             (New-Object Drawing.Size(120, 32)) $cBtnBaseBg        $cBtnBaseBorder        $cTextDim              $cBtnBaseHover
$stop          = New-StyledButton 'Ferma e Ripristina'      (New-Object Drawing.Size(150, 32)) $cBtnDangerBg      $cBtnDangerBorder      $cBtnDangerText        $cBtnDangerHover
$restartBtn    = New-StyledButton 'Riavvia e Resetta'       (New-Object Drawing.Size(140, 32)) $cBtnBaseBg        $cBtnBaseBorder        $cBtnBaseText          $cBtnBaseHover
$optimizeBtn   = New-StyledButton 'Ottimizza Ora'           (New-Object Drawing.Size(130, 32)) $cBtnPrimaryBg     $cBtnPrimaryBorder     $cBtnPrimaryText       $cBtnPrimaryHover
$flushCompBtn  = New-StyledButton 'Svuota Compressione'     (New-Object Drawing.Size(165, 32)) $cBtnBaseBg        $cBtnBaseBorder        $cBtnBaseText          $cBtnBaseHover
$defenderBtn   = New-StyledButton 'Limita Defender'         (New-Object Drawing.Size(140, 32)) $cBtnBaseBg        $cBtnBaseBorder        $cBtnBaseText          $cBtnBaseHover
$purgeKernelBtn= New-StyledButton 'Svuota Kernel & Log'     (New-Object Drawing.Size(162, 32)) $cBtnAmberBg       $cBtnAmberBorder       $cBtnAmberText         $cBtnAmberHover
$fullPurgeBtn  = New-StyledButton 'Svuota Tutto'            (New-Object Drawing.Size(122, 32)) $cBtnDangerBg      $cBtnDangerBorder      $cBtnDangerText        $cBtnDangerHover
$clampBtn      = New-StyledButton 'Modalita Gioco (Clamp)'  (New-Object Drawing.Size(176, 32)) $cBtnBaseBg        $cBtnBaseBorder        $cBtnBaseText          $cBtnBaseHover
$startupBtn    = New-StyledButton 'Avvio Windows: OFF'      (New-Object Drawing.Size(148, 32)) $cBtnBaseBg        $cBtnBaseBorder        $cTextDim              $cBtnBaseHover
$export        = New-StyledButton 'Esporta Diagnosi'        (New-Object Drawing.Size(136, 32)) $cBtnBaseBg        $cBtnBaseBorder        $cBtnBaseText          $cBtnBaseHover
$folder        = New-StyledButton 'Regole Config'           (New-Object Drawing.Size(116, 32)) $cBtnBaseBg        $cBtnBaseBorder        $cBtnBaseText          $cBtnBaseHover

foreach($btn in @($startBtn, $stop, $restartBtn, $optimizeBtn, $flushCompBtn, $defenderBtn, $purgeKernelBtn, $fullPurgeBtn, $clampBtn, $startupBtn, $export, $folder)){ [void]$buttons.Controls.Add($btn) }

# --- RIGA 2: Card Dettaglio Interventi & Telemetria ---
$infoPanel = New-Object Windows.Forms.Panel
$infoPanel.Dock = 'Fill'
$infoPanel.BackColor = $cCardBg
$infoPanel.Padding = New-Object Windows.Forms.Padding(14, 10, 14, 10)
$infoPanel.Margin = New-Object Windows.Forms.Padding(0, 4, 0, 6)
$layout.Controls.Add($infoPanel, 0, 2)

$infoLayout = New-Object Windows.Forms.TableLayoutPanel
$infoLayout.Dock = 'Fill'
$infoLayout.RowCount = 2
$infoLayout.ColumnCount = 1
$infoLayout.BackColor = $cCardBg
$r0 = New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent, 56); [void]$infoLayout.RowStyles.Add($r0)
$r1 = New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent, 44); [void]$infoLayout.RowStyles.Add($r1)
$infoPanel.Controls.Add($infoLayout)

$lblIntervention = New-Object Windows.Forms.Label
$lblIntervention.Dock = 'Fill'
$lblIntervention.Font = New-Object Drawing.Font('Segoe UI', 9.5, [Drawing.FontStyle]::Bold)
$lblIntervention.ForeColor = $cCyanLight
$lblIntervention.Text = 'Inizializzazione telemetria in tempo reale...'
$infoLayout.Controls.Add($lblIntervention, 0, 0)

$lblDetails = New-Object Windows.Forms.Label
$lblDetails.Dock = 'Fill'
$lblDetails.Font = New-Object Drawing.Font('Segoe UI', 9.0)
$lblDetails.ForeColor = $cTextDim
$lblDetails.Text = 'Sistema Multi-Lane in ascolto automatico (Chrome, Firefox, Processi Interni e Processi Windows).'
$infoLayout.Controls.Add($lblDetails, 0, 1)

# --- RIGA 3: Tabella Processi Stilizzata (Dark Slate con Accenti) ---
$grid = New-Object Windows.Forms.DataGridView
$grid.Dock = 'Fill'
$grid.ReadOnly = $true
$grid.AllowUserToAddRows = $false
$grid.AllowUserToDeleteRows = $false
$grid.RowHeadersVisible = $false
$grid.SelectionMode = [Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
$grid.AutoSizeColumnsMode = 'Fill'
$grid.BackgroundColor = $cBg
$grid.BorderStyle = [Windows.Forms.BorderStyle]::None
$grid.CellBorderStyle = [Windows.Forms.DataGridViewCellBorderStyle]::SingleHorizontal
$grid.GridColor = [Drawing.Color]::FromArgb(40, 53, 75)
$grid.EnableHeadersVisualStyles = $false
$grid.Font = New-Object Drawing.Font('Segoe UI', 9.25)
$grid.Margin = New-Object Windows.Forms.Padding(0, 2, 0, 6)

# Header stile Cyber Dark
$grid.ColumnHeadersDefaultCellStyle.BackColor = $cCardBg
$grid.ColumnHeadersDefaultCellStyle.ForeColor = $cCyanLight
$grid.ColumnHeadersDefaultCellStyle.Font = New-Object Drawing.Font('Segoe UI', 9.5, [Drawing.FontStyle]::Bold)
$grid.ColumnHeadersDefaultCellStyle.Padding = New-Object Windows.Forms.Padding(6, 4, 6, 4)
$grid.ColumnHeadersHeight = 32
$grid.ColumnHeadersHeightSizeMode = [Windows.Forms.DataGridViewColumnHeadersHeightSizeMode]::DisableResizing

# Default e Alternating Rows
$grid.DefaultCellStyle.BackColor = $cBg
$grid.DefaultCellStyle.ForeColor = $cText
$grid.DefaultCellStyle.SelectionBackColor = [Drawing.Color]::FromArgb(37, 99, 235)
$grid.DefaultCellStyle.SelectionForeColor = [Drawing.Color]::White
$grid.DefaultCellStyle.Padding = New-Object Windows.Forms.Padding(4, 2, 4, 2)
$grid.RowTemplate.Height = 28

$grid.AlternatingRowsDefaultCellStyle.BackColor = $cCardAlt
$grid.AlternatingRowsDefaultCellStyle.ForeColor = $cText
$grid.AlternatingRowsDefaultCellStyle.SelectionBackColor = [Drawing.Color]::FromArgb(37, 99, 235)
$grid.AlternatingRowsDefaultCellStyle.SelectionForeColor = [Drawing.Color]::White

# Double-buffered per eliminare ogni sfarfallio
$prop = [System.Windows.Forms.Control].GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]::NonPublic -bor [System.Reflection.BindingFlags]::Instance)
if ($prop) { $prop.SetValue($grid, $true, $null) }

# Colonne con larghezze e allineamenti dedicati
$colName = New-Object Windows.Forms.DataGridViewTextBoxColumn; $colName.Name = 'name'; $colName.HeaderText = '  Applicazione'; $colName.FillWeight = 190
$colCount = New-Object Windows.Forms.DataGridViewTextBoxColumn; $colCount.Name = 'count'; $colCount.HeaderText = 'Processi'; $colCount.FillWeight = 75; $colCount.DefaultCellStyle.Alignment = [Windows.Forms.DataGridViewContentAlignment]::MiddleCenter
$colMem = New-Object Windows.Forms.DataGridViewTextBoxColumn; $colMem.Name = 'memory'; $colMem.HeaderText = 'RAM Privata MiB'; $colMem.FillWeight = 115; $colMem.DefaultCellStyle.Alignment = [Windows.Forms.DataGridViewContentAlignment]::MiddleRight
$colMethod = New-Object Windows.Forms.DataGridViewTextBoxColumn; $colMethod.Name = 'method'; $colMethod.HeaderText = 'Strategia di Ottimizzazione'; $colMethod.FillWeight = 260
foreach($col in @($colName, $colCount, $colMem, $colMethod)){ [void]$grid.Columns.Add($col) }
$layout.Controls.Add($grid, 0, 3)

# --- RIGA 4: Console Log / Event Terminal ---
$logPanel = New-Object Windows.Forms.Panel
$logPanel.Dock = 'Fill'
$logPanel.BackColor = $cConsoleBg
$logPanel.Padding = New-Object Windows.Forms.Padding(10, 6, 10, 6)
$layout.Controls.Add($logPanel, 0, 4)

$logTitle = New-Object Windows.Forms.Label
$logTitle.Dock = 'Top'
$logTitle.Height = 20
$logTitle.Text = 'EVENTI E TELEMETRIA AGENTE IN TEMPO REALE'
$logTitle.Font = New-Object Drawing.Font('Segoe UI', 8.5, [Drawing.FontStyle]::Bold)
$logTitle.ForeColor = $cCyanLight
$logPanel.Controls.Add($logTitle)

$log = New-Object Windows.Forms.TextBox
$log.Dock = 'Fill'
$log.Multiline = $true
$log.ReadOnly = $true
$log.ScrollBars = 'Vertical'
$log.BackColor = $cConsoleBg
$log.ForeColor = [Drawing.Color]::FromArgb(167, 243, 208)
$log.Font = New-Object Drawing.Font('Consolas', 9.0)
$log.BorderStyle = [Windows.Forms.BorderStyle]::None
$logPanel.Controls.Add($log)
$log.BringToFront()

# --- Funzioni di Supporto ---
function Test-StartupEnabled {
    $lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'AME Automatico.lnk'
    return (Test-Path -LiteralPath $lnk)
}

function Show-ClampDialog {
    $s = Get-AgentLiveStatus
    $dist = if($s){$s.distributed}else{$null}
    $curProc = if($dist -and $dist.clamp_target_process){$dist.clamp_target_process}else{''}
    if($grid.SelectedRows.Count -gt 0 -and $grid.SelectedRows[0].Cells['name'].Value){
        $curProc = [string]$grid.SelectedRows[0].Cells['name'].Value
    }
    if(!$curProc){$curProc = 'gioco.exe'}
    $curThresh = if($dist -and $dist.clamp_target_threshold_mib){[int]$dist.clamp_target_threshold_mib}else{1200}
    $curMode = if($dist -and $dist.operation_mode){[string]$dist.operation_mode}else{'standard'}

    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = 'Modalita Gioco / App - RAM Clamping (Mix A + B)'
    $dlg.Size = New-Object Drawing.Size(510, 290)
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $cBg
    $dlg.ForeColor = $cText
    $dlg.Font = New-Object Drawing.Font('Segoe UI', 9.5)

    $lblInfo = New-Object Windows.Forms.Label
    $lblInfo.Location = New-Object Drawing.Point(20, 14); $lblInfo.Size = New-Object Drawing.Size(460, 42)
    $lblInfo.Text = 'Combina Hard Working Set Quota (Tecnica A) e In-Memory Compression (Tecnica B) per limitare la RAM fisica del processo senza scatti ne stuttering.'
    $lblInfo.ForeColor = $cCyanLight

    $lblProc = New-Object Windows.Forms.Label
    $lblProc.Location = New-Object Drawing.Point(20, 68); $lblProc.Size = New-Object Drawing.Size(190, 24)
    $lblProc.Text = 'Processo (es. gioco.exe):'
    $lblProc.ForeColor = $cText

    $txtProc = New-Object Windows.Forms.TextBox
    $txtProc.Location = New-Object Drawing.Point(215, 65); $txtProc.Size = New-Object Drawing.Size(250, 26)
    $txtProc.BackColor = $cCardBg
    $txtProc.ForeColor = [Drawing.Color]::White
    $txtProc.BorderStyle = [Windows.Forms.BorderStyle]::FixedSingle
    $txtProc.Text = $curProc

    $lblThresh = New-Object Windows.Forms.Label
    $lblThresh.Location = New-Object Drawing.Point(20, 106); $lblThresh.Size = New-Object Drawing.Size(190, 24)
    $lblThresh.Text = 'Soglia RAM massima (MiB):'
    $lblThresh.ForeColor = $cText

    $numThresh = New-Object Windows.Forms.NumericUpDown
    $numThresh.Location = New-Object Drawing.Point(215, 103); $numThresh.Size = New-Object Drawing.Size(130, 26)
    $numThresh.BackColor = $cCardBg
    $numThresh.ForeColor = $cCyanLight
    $numThresh.BorderStyle = [Windows.Forms.BorderStyle]::FixedSingle
    $numThresh.Minimum = 64; $numThresh.Maximum = 65536
    $numThresh.Value = [math]::Max(64, [math]::Min(65536, $curThresh))

    $lblCur = New-Object Windows.Forms.Label
    $lblCur.Location = New-Object Drawing.Point(20, 142); $lblCur.Size = New-Object Drawing.Size(460, 22)
    $lblCur.Text = ('Stato attuale: ' + $curMode.ToUpper() + $(if($dist -and $dist.clamp_target_process){' | Target: ' + $dist.clamp_target_process + ' @ ' + $dist.clamp_target_threshold_mib + ' MiB'}else{''}))
    $lblCur.Font = New-Object Drawing.Font('Segoe UI', 9, [Drawing.FontStyle]::Italic)
    $lblCur.ForeColor = $cTextDim

    $btnActivate = New-Object Windows.Forms.Button
    $btnActivate.Location = New-Object Drawing.Point(20, 184); $btnActivate.Size = New-Object Drawing.Size(170, 38)
    $btnActivate.Text = 'Attiva Modalita Clamp'
    $btnActivate.FlatStyle = [Windows.Forms.FlatStyle]::Flat
    $btnActivate.FlatAppearance.BorderSize = 1
    $btnActivate.FlatAppearance.BorderColor = $cBtnVioletActiveBorder
    $btnActivate.FlatAppearance.MouseOverBackColor = $cBtnVioletActiveHover
    $btnActivate.BackColor = $cBtnVioletActiveBg
    $btnActivate.ForeColor = [Drawing.Color]::White
    $btnActivate.Font = New-Object Drawing.Font('Segoe UI', 9.5, [Drawing.FontStyle]::Bold)
    $btnActivate.Cursor = [Windows.Forms.Cursors]::Hand
    $btnActivate.DialogResult = [Windows.Forms.DialogResult]::OK
    $btnActivate.Add_Click({
        $dlg.Tag = @{Action='clamp'; Process=$txtProc.Text.Trim(); Threshold=[int]$numThresh.Value}
        $dlg.Close()
    })

    $btnDeactivate = New-Object Windows.Forms.Button
    $btnDeactivate.Location = New-Object Drawing.Point(200, 184); $btnDeactivate.Size = New-Object Drawing.Size(155, 38)
    $btnDeactivate.Text = 'Ripristina Standard'
    $btnDeactivate.FlatStyle = [Windows.Forms.FlatStyle]::Flat
    $btnDeactivate.FlatAppearance.BorderSize = 1
    $btnDeactivate.FlatAppearance.BorderColor = $cBtnBaseBorder
    $btnDeactivate.FlatAppearance.MouseOverBackColor = $cBtnBaseHover
    $btnDeactivate.BackColor = $cBtnBaseBg
    $btnDeactivate.ForeColor = $cBtnBaseText
    $btnDeactivate.Font = New-Object Drawing.Font('Segoe UI', 9.5, [Drawing.FontStyle]::Bold)
    $btnDeactivate.Cursor = [Windows.Forms.Cursors]::Hand
    $btnDeactivate.Add_Click({
        $dlg.Tag = @{Action='standard'}
        $dlg.Close()
    })

    $btnCancel = New-Object Windows.Forms.Button
    $btnCancel.Location = New-Object Drawing.Point(365, 184); $btnCancel.Size = New-Object Drawing.Size(105, 38)
    $btnCancel.Text = 'Annulla'
    $btnCancel.FlatStyle = [Windows.Forms.FlatStyle]::Flat
    $btnCancel.FlatAppearance.BorderSize = 1
    $btnCancel.FlatAppearance.BorderColor = $cBtnBaseBorder
    $btnCancel.FlatAppearance.MouseOverBackColor = $cBtnBaseHover
    $btnCancel.BackColor = $cCardBg
    $btnCancel.ForeColor = $cTextDim
    $btnCancel.Font = New-Object Drawing.Font('Segoe UI', 9.5)
    $btnCancel.Cursor = [Windows.Forms.Cursors]::Hand
    $btnCancel.DialogResult = [Windows.Forms.DialogResult]::Cancel
    $btnCancel.Add_Click({
        $dlg.Tag = $null
        $dlg.Close()
    })

    foreach($ctrl in @($lblInfo, $lblProc, $txtProc, $lblThresh, $numThresh, $lblCur, $btnActivate, $btnDeactivate, $btnCancel)){ [void]$dlg.Controls.Add($ctrl) }
    [void]$dlg.ShowDialog($view)
    return $dlg.Tag
}

function Update-AgentView {
    try{
        $startupOn = Test-StartupEnabled
        if($startupOn){
            $startupBtn.Text = 'Avvio Windows: ATTIVO'
            Set-ButtonStyle $startupBtn $cBtnGreenActiveBg $cBtnGreenActiveBorder $cBtnGreenActiveText $cBtnGreenActiveHover
        }else{
            $startupBtn.Text = 'Avvio Windows: OFF'
            Set-ButtonStyle $startupBtn $cBtnBaseBg $cBtnBaseBorder $cTextDim $cBtnBaseHover
        }

        $s = Get-AgentLiveStatus
        if(!$s){
            $failure = Read-AgentJson (Join-Path (Get-AgentDirectory) 'startup-error.json') 4096
            $cardStatus.Tag.Value.Text = 'NON ATTIVO'
            $cardStatus.Tag.Value.ForeColor = $cRed
            $cardStatus.Tag.Sub.Text = if($failure){'Errore: '+$failure.message}else{'Premi "Avvia Agente"'}
            $stop.Enabled = $true; $optimizeBtn.Enabled = $false; $flushCompBtn.Enabled = $false; $clampBtn.Enabled = $false; $startBtn.Enabled = $true; $restartBtn.Enabled = $true
            Set-ButtonStyle $startBtn $cBtnGreenActiveBg $cBtnGreenActiveBorder $cBtnGreenActiveText $cBtnGreenActiveHover
            return
        }

        $alive = $s.identity_alive
        $stop.Enabled = $true
        $optimizeBtn.Enabled = ($alive -and $s.responding)
        $flushCompBtn.Enabled = ($alive -and $s.responding)
        $clampBtn.Enabled = ($alive -and $s.responding)
        $startBtn.Enabled = (!$alive)
        $restartBtn.Enabled = $true

        if(!$alive){
            Set-ButtonStyle $startBtn $cBtnGreenActiveBg $cBtnGreenActiveBorder $cBtnGreenActiveText $cBtnGreenActiveHover
        }else{
            Set-ButtonStyle $startBtn $cBtnBaseBg $cBtnBaseBorder $cTextDim $cBtnBaseHover
        }

        # Aggiornamento Card 0: Stato Agente
        if(!$alive){
            $cardStatus.Tag.Value.Text = 'AGENTE FERMO'
            $cardStatus.Tag.Value.ForeColor = $cRed
            $cardStatus.Tag.Sub.Text = 'Processi ripristinati'
        }elseif(!$s.responding){
            $cardStatus.Tag.Value.Text = 'IN ATTESA'
            $cardStatus.Tag.Value.ForeColor = $cAmber
            $cardStatus.Tag.Sub.Text = 'Aggiornamenti in coda'
        }else{
            $cardStatus.Tag.Value.Text = 'ATTIVO'
            $cardStatus.Tag.Value.ForeColor = $cGreen
            $own = if($null -eq $s.own_private_bytes){'N/D'}else{'{0:N1} MiB' -f ($s.own_private_bytes/1MB)}
            $cardStatus.Tag.Sub.Text = ('PID: ' + $s.process_id + ' | Costo: ' + $own)
        }

        # Aggiornamento Card 1: Pressione RAM Sistema
        if($s.pressure -and $null -ne $s.pressure.Percent){
            $pct = [double]$s.pressure.Percent
            $dispMiB = [double]$s.pressure.AvailableBytes / 1MB
            $totMiB = [double]$s.pressure.TotalBytes / 1MB
            $cardRam.Tag.Value.Text = ('{0:N1}%' -f $pct)
            $cardRam.Tag.Value.ForeColor = if($pct -ge 85){$cRed}elseif($pct -ge 75){$cAmber}else{$cCyanLight}
            $cardRam.Tag.Sub.Text = ('Liberi: {0:N0} MiB su {1:N0} MiB' -f $dispMiB, $totMiB)
        }else{
            $cardRam.Tag.Value.Text = 'Acquisizione...'
            $cardRam.Tag.Sub.Text = 'Telemetria in arrivo'
        }

        # Aggiornamento Card 2: Attivita CPU Sistema & EcoQoS
        try {
            $sysCpu = [AmeCpuMeter]::GetSystemCpuUsage()
            $cardCpu.Tag.Value.Text = ('{0:N1}%' -f $sysCpu)
            $cardCpu.Tag.Value.ForeColor = if($sysCpu -ge 85){$cRed}elseif($sysCpu -ge 65){$cAmber}else{$cCyanLight}
            $ecoStr = if($s.configuration -and $s.configuration.background_cpu_priority_demotion){'EcoQoS: Attivo'}else{'EcoQoS: Off'}
            $ameCpuStr = if($null -ne $s.own_cpu_percent){'{0:N1}%' -f $s.own_cpu_percent}else{'0.0%'}
            $cardCpu.Tag.Sub.Text = ('AME: ' + $ameCpuStr + ' | ' + $ecoStr)
        } catch {
            $cardCpu.Tag.Value.Text = 'N/D'
            $cardCpu.Tag.Sub.Text = 'Misura CPU non disp.'
        }

        $dist = $s.distributed
        $modeTag = if($dist -and $dist.operation_mode){$dist.operation_mode.ToUpper()}else{'STANDARD'}

        # Aggiornamento Card 3: Modalita Operativa
        if($dist -and $dist.operation_mode -eq 'clamp'){
            $cardMode.Tag.Value.Text = 'GIOCO (CLAMP)'
            $cardMode.Tag.Value.ForeColor = $cViolet
            $cardMode.Tag.Sub.Text = ($dist.clamp_target_process + ' limitato a ' + $dist.clamp_target_threshold_mib + ' MiB')
            $clampBtn.Text = 'Gioco: ATTIVO'
            Set-ButtonStyle $clampBtn $cBtnVioletActiveBg $cBtnVioletActiveBorder $cBtnVioletActiveText $cBtnVioletActiveHover
        }else{
            $cardMode.Tag.Value.Text = $modeTag
            $cardMode.Tag.Value.ForeColor = $cGreen
            $cardMode.Tag.Sub.Text = 'Multi-Lane Automatico'
            $clampBtn.Text = 'Modalita Gioco (Clamp)'
            Set-ButtonStyle $clampBtn $cBtnBaseBg $cBtnBaseBorder $cBtnBaseText $cBtnBaseHover
        }

        # Aggiornamento Card 4: Risparmio & Compressione (o Allerta Kernel Pool / Handle Leak)
        $compStr = if($dist -and $null -ne $dist.compression_mib){$dist.compression_mib.ToString()+' MiB (F:'+$dist.compression_flushes+')'}else{'N/D'}
        $winReclaims = if($dist){$dist.windows_reclaims}else{0}
        $browserReclaims = if($dist){$dist.browser_subprocess_reclaims}else{0}
        $defSubTag = if($dist -and $dist.defender_governor_active){' | Def: 10% OK'}else{' | Def: No'}
        $hasKernelAlert = ($dist -and ![string]::IsNullOrWhiteSpace([string]$dist.kernel_pool_warning))
        if($hasKernelAlert){
            $npMiB = if($null -ne $dist.kernel_nonpaged_mib){[math]::Round([double]$dist.kernel_nonpaged_mib,0)}else{0}
            $lkName = if($dist.kernel_leak_process){[string]$dist.kernel_leak_process}else{'Kernel'}
            $lkHandles = if($dist.kernel_leak_handles){[math]::Round([double]$dist.kernel_leak_handles/1000,0)}else{0}
            $cardSaving.Tag.Value.Text = ('Kernel NP: ' + $npMiB + ' MiB (!)')
            $cardSaving.Tag.Value.ForeColor = if($npMiB -ge 1500 -or $lkHandles -ge 250){$cRed}else{$cAmber}
            $cardSaving.Tag.Sub.Text = ('Leak: ' + $lkName + ' (' + $lkHandles + 'k h) | Comp: ' + $compStr)
        }else{
            $cardSaving.Tag.Value.Text = ('Win: ' + $winReclaims + ' | Web: ' + $browserReclaims)
            $cardSaving.Tag.Value.ForeColor = $cGreen
            $cardSaving.Tag.Sub.Text = ('Comp: ' + $compStr + $defSubTag)
        }

        if($dist -and $dist.defender_governor_active){
            $defenderBtn.Text = 'Defender: 10% OK'
            Set-ButtonStyle $defenderBtn $cBtnGreenActiveBg $cBtnGreenActiveBorder $cBtnGreenActiveText $cBtnGreenActiveHover
        }else{
            $defenderBtn.Text = 'Gestisci Defender'
            Set-ButtonStyle $defenderBtn $cBtnBaseBg $cBtnBaseBorder $cBtnBaseText $cBtnBaseHover
        }

        # Pannello Telemetria / Ultimo Intervento
        if($hasKernelAlert){
            $lblIntervention.Text = ([string]$dist.kernel_pool_warning)
            $lblIntervention.ForeColor = $cAmber
        }elseif($s.last_result){
            $diffStr = if($s.last_result.assessment){' [Differenza netta: {0:+0.0;-0.0;0.0} MiB]' -f ($s.last_result.assessment.NetObservedDropBytes/1MB)}else{''}
            $lblIntervention.Text = ('ULTIMO INTERVENTO: ' + $s.last_result.message + $diffStr)
            $lblIntervention.ForeColor = $cCyanLight
        }else{
            $lblIntervention.Text = 'IN ASCOLTO: Monitoraggio dinamico della memoria attivo su tutti i processi di sistema.'
            $lblIntervention.ForeColor = $cCyanLight
        }
        $kernelDetails = if($dist -and $null -ne $dist.kernel_nonpaged_mib -and [double]$dist.kernel_nonpaged_mib -gt 0){' | Kernel NP: '+[math]::Round([double]$dist.kernel_nonpaged_mib,0)+' MiB'}else{''}
        $lblDetails.Text = ('Processi osservati: ' + $s.process_count + ' | Scaricamenti schede: ' + $s.confirmed_discards + ' | Ripristinati al risveglio: ' + $(if($dist){$dist.restored_processes}else{0}) + $kernelDetails)

        # Popolamento Tabella Processi
        $grid.Rows.Clear()
        foreach($p in @($s.processes)){
            $methodCol = if($p.distributed_api -and $p.distributed_api -ne 'Non attiva'){$p.distributed_api}else{$p.method}
            $memStr = if($null -eq $p.private_bytes){'N/D'}else{'{0:N1}' -f ($p.private_bytes/1MB)}
            $idx = $grid.Rows.Add('  ' + $p.name, $p.count, $memStr, $methodCol)
            $rowObj = $grid.Rows[$idx]

            # Evidenziazione colore per tipo processo
            if($methodCol -like '*RAM Clamping*'){
                $rowObj.DefaultCellStyle.ForeColor = [Drawing.Color]::FromArgb(216, 180, 254)
                $rowObj.DefaultCellStyle.Font = New-Object Drawing.Font('Segoe UI', 9.25, [Drawing.FontStyle]::Bold)
            }elseif($methodCol -like '*browser*'){
                $rowObj.DefaultCellStyle.ForeColor = [Drawing.Color]::FromArgb(125, 211, 252)
            }elseif($methodCol -like '*Windows*'){
                $rowObj.DefaultCellStyle.ForeColor = [Drawing.Color]::FromArgb(167, 243, 208)
            }
        }

        # Aggiornamento Console Eventi
        $connections = @($s.profiles|ForEach-Object {$_.browser+': '+$(if($_.ready){'COLLEGATO'}else{'IN COLLEGAMENTO'})+'; schede autorizzate '+$_.authorized_tabs})
        $log.Text = ($connections + @($s.recent)) -join "`r`n"
        $log.SelectionStart = $log.Text.Length
        $log.ScrollToCaret()

    }catch{
        $cardStatus.Tag.Value.Text = 'ERRORE LETTURA'
        $cardStatus.Tag.Value.ForeColor = $cRed
        $cardStatus.Tag.Sub.Text = $_.Exception.Message
    }
}

# --- Gestione Eventi Click ---
$startBtn.Add_Click({
    try{
        $cardStatus.Tag.Value.Text = 'AVVIO IN CORSO...'
        $cardStatus.Tag.Value.ForeColor = $cAmber
        $view.Refresh()
        & (Join-Path $PSScriptRoot 'agent-control.ps1') -Action Start | Out-Null
        Update-AgentView
    }catch{$cardStatus.Tag.Sub.Text = 'Errore avvio: '+$_.Exception.Message}
})

$stop.Add_Click({
    try{
        $res = Request-AgentStop
        $cardStatus.Tag.Value.Text = 'ARRESTATO'
        $cardStatus.Tag.Value.ForeColor = $cRed
        $cardStatus.Tag.Sub.Text = 'Tutti i processi ripristinati alle priorita normali'
        Update-AgentView
    }catch{$cardStatus.Tag.Sub.Text = $_.Exception.Message}
})

$restartBtn.Add_Click({
    try{
        $cardStatus.Tag.Value.Text = 'RIAVVIO IN CORSO...'
        $cardStatus.Tag.Value.ForeColor = $cAmber
        $view.Refresh()
        & (Join-Path $PSScriptRoot 'agent-control.ps1') -Action Restart | Out-Null
        Update-AgentView
    }catch{$cardStatus.Tag.Sub.Text = 'Errore riavvio: '+$_.Exception.Message}
})

$optimizeBtn.Add_Click({
    try{
        $cRes = Invoke-AmeInternalApiCommand -Command @{command='compact_internal'} -Root $PSScriptRoot
        $dRes = Invoke-AmeInternalApiCommand -Command @{command='distribute_budget'} -Root $PSScriptRoot
        $freedMiB = if($cRes -and $null -ne $cRes.freed_bytes){[math]::Round([double]$cRes.freed_bytes/1MB,1)}else{0.0}
        $lblIntervention.Text = ('OTTIMIZZAZIONE ESEGUITA: Compattazione interna ' + $freedMiB + ' MiB liberati.')
        Update-AgentView
    }catch{$lblIntervention.Text = 'Errore ottimizzazione: '+$_.Exception.Message}
})

$flushCompBtn.Add_Click({
    try{
        $lblIntervention.Text = 'Esecuzione Memory Pulse Flush e sblocco a cascata memoria compressa...'
        $view.Refresh()
        $fRes = Invoke-AmeInternalApiCommand -Command @{command='flush_compression'} -Root $PSScriptRoot
        $freedMiB = if($fRes -and $null -ne $fRes.freed_bytes){[math]::Round([double]$fRes.freed_bytes/1MB,1)}else{0.0}
        if($freedMiB -gt 0){
            $lblIntervention.Text = ('MEMORY PULSE FLUSH COMPLETATO: Svuotati ' + $freedMiB + ' MiB dalla memoria compressa.')
        }elseif($fRes -and $fRes.message){
            $lblIntervention.Text = $fRes.message
        }else{
            $lblIntervention.Text = 'MEMORY PULSE FLUSH: Sblocco a cascata eseguito su WSL2 e processi in background.'
        }
        Update-AgentView
    }catch{$lblIntervention.Text = 'Errore svuotamento compressione: '+$_.Exception.Message}
})

function Invoke-ElevatedDefenderAction([string]$DefAction, [int]$MaxCpu = 10) {
    $applyScript = Join-Path $PSScriptRoot 'apply-defender-limit.ps1'
    $wsRoot = Split-Path -Path $PSScriptRoot -Parent
    $resFile = Join-Path ([IO.Path]::GetTempPath()) ('ame-def-' + [guid]::NewGuid().ToString('N') + '.json')
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    try {
        if ($isAdm) {
            & $applyScript -Action $DefAction -MaxCpu $MaxCpu -WorkspaceRoot $wsRoot -ResultPath $resFile | Out-Null
            $exit = $LASTEXITCODE
        } else {
            $arg = ('-NoProfile -ExecutionPolicy Bypass -File "' + $applyScript + '" -Action ' + $DefAction + ' -MaxCpu ' + $MaxCpu + ' -WorkspaceRoot "' + $wsRoot + '" -ResultPath "' + $resFile + '"')
            $elev = Start-Process -FilePath $psExe -ArgumentList $arg -Verb RunAs -WindowStyle Hidden -Wait -PassThru
            $exit = $elev.ExitCode
        }
        $data = $null
        if (Test-Path -LiteralPath $resFile) {
            try { $data = Get-Content -LiteralPath $resFile -Raw | ConvertFrom-Json } catch {}
        }
        return [pscustomobject]@{ ExitCode = $exit; Data = $data }
    } finally {
        try { if (Test-Path -LiteralPath $resFile) { [IO.File]::Delete($resFile) } } catch {}
    }
}

function Show-DefenderDialog {
    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = 'ControlRAM - Ispettore & Controllo Windows Defender'
    $dlg.Size = New-Object Drawing.Size(760, 520)
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $cBg
    $dlg.ForeColor = $cText
    $dlg.Font = New-Object Drawing.Font('Segoe UI', 9.5)

    $lblHead = New-Object Windows.Forms.Label
    $lblHead.Location = New-Object Drawing.Point(16, 12); $lblHead.Size = New-Object Drawing.Size(720, 24)
    $lblHead.Text = 'DIAGNOSTICA IN TEMPO REALE E CONTROLLO CPU WINDOWS DEFENDER (MsMpEng.exe)'
    $lblHead.Font = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold)
    $lblHead.ForeColor = $cCyanLight

    $txtReport = New-Object Windows.Forms.TextBox
    $txtReport.Location = New-Object Drawing.Point(16, 42); $txtReport.Size = New-Object Drawing.Size(716, 360)
    $txtReport.Multiline = $true
    $txtReport.ReadOnly = $true
    $txtReport.ScrollBars = 'Vertical'
    $txtReport.BackColor = $cConsoleBg
    $txtReport.ForeColor = [Drawing.Color]::FromArgb(226, 232, 240)
    $txtReport.Font = New-Object Drawing.Font('Consolas', 9.0)
    $txtReport.BorderStyle = [Windows.Forms.BorderStyle]::FixedSingle

    $refreshReport = {
        $txtReport.Text = "Campionamento CPU, I/O disco e Event Log di Windows Defender in corso..."
        $dlg.Refresh()
        try {
            $inspScript = Join-Path $PSScriptRoot 'defender-inspector.ps1'
            $repOut = (& $inspScript -MaxCpuTarget 10) | Out-String
            $txtReport.Text = $repOut.Trim()
        } catch {
            $txtReport.Text = 'Errore ispezione Defender: ' + $_.Exception.Message
        }
    }

    $btnSlow10  = New-StyledButton 'Applica 10% Lento'    (New-Object Drawing.Size(155, 34)) $cBtnGreenActiveBg $cBtnGreenActiveBorder $cBtnGreenActiveText $cBtnGreenActiveHover
    $btnSlow10.Location = New-Object Drawing.Point(16, 418)

    $btnTrace   = New-StyledButton 'Analisi 5s (Cosa scansiona)' (New-Object Drawing.Size(195, 34)) $cBtnPrimaryBg $cBtnPrimaryBorder $cBtnPrimaryText $cBtnPrimaryHover
    $btnTrace.Location = New-Object Drawing.Point(179, 418)

    $btnStop    = New-StyledButton 'Stop Scan / Pausa 10m' (New-Object Drawing.Size(185, 34)) $cBtnDangerBg $cBtnDangerBorder $cBtnDangerText $cBtnDangerHover
    $btnStop.Location = New-Object Drawing.Point(382, 418)

    $btnResume  = New-StyledButton 'Riattiva / Aggiorna'  (New-Object Drawing.Size(158, 34)) $cBtnBaseBg $cBtnBaseBorder $cBtnBaseText $cBtnBaseHover
    $btnResume.Location = New-Object Drawing.Point(574, 418)

    $btnSlow10.Add_Click({
        try {
            $txtReport.Text = "Applicazione Modalita Lenta 10% CPU + LowPriority + NoCatchup (conferma eventuale UAC)..."
            $dlg.Refresh()
            $res = Invoke-ElevatedDefenderAction 'Slow10' 10
            try { [void](Invoke-AmeInternalApiCommand -Command @{command='optimize_defender'} -Root $PSScriptRoot) } catch {}
            & $refreshReport
            if ($res.Data -and $res.Data.message) { $lblIntervention.Text = [string]$res.Data.message }
        } catch {
            $txtReport.Text = "Operazione annullata o non riuscita: " + $_.Exception.Message
        }
    })

    $btnTrace.Add_Click({
        try {
            $txtReport.Text = "Registrazione traccia profonda di Windows Defender per 5 secondi (conferma UAC)..."
            $dlg.Refresh()
            $res = Invoke-ElevatedDefenderAction 'DeepTrace5s' 10
            if ($res.Data -and $res.Data.ok) {
                $txtReport.Text = ("=== ANALISI PROFONDA DEFENDER (5 SECONDI) ===`r`n" + [string]$res.Data.report)
            } else {
                $msgErr = if($res.Data -and $res.Data.message){$res.Data.message}else{'Trace non completata.'}
                $txtReport.Text = $msgErr
            }
        } catch {
            $txtReport.Text = "Analisi profonda annullata: " + $_.Exception.Message
        }
    })

    $btnStop.Add_Click({
        $choice = [Windows.Forms.MessageBox]::Show(
            "Scegli come fermare Windows Defender adesso:`r`n`r`n- SI': Ferma scansioni attive + PAUSA Real-Time per 10 minuti (si riattiva in automatico).`r`n- NO: Ferma solo scansioni MpCmdRun attive e riduci CPU al 5% mantenendo Real-Time acceso.`r`n- ANNULLA: Nessuna modifica.",
            'Stop / Frena Windows Defender',
            [Windows.Forms.MessageBoxButtons]::YesNoCancel,
            [Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($choice -eq [Windows.Forms.DialogResult]::Cancel) { return }
        $act = if ($choice -eq [Windows.Forms.DialogResult]::Yes) { 'Pause10Min' } else { 'StopScan' }
        try {
            $res = Invoke-ElevatedDefenderAction $act 10
            try { [void](Invoke-AmeInternalApiCommand -Command @{command='optimize_defender'} -Root $PSScriptRoot) } catch {}
            & $refreshReport
            if ($res.Data -and $res.Data.message) { $lblIntervention.Text = [string]$res.Data.message }
        } catch {
            $txtReport.Text = "Comando annullato: " + $_.Exception.Message
        }
    })

    $btnResume.Add_Click({
        try {
            $inspScript = Join-Path $PSScriptRoot 'defender-inspector.ps1'
            $curJson = (& $inspScript -AsJson -MaxCpuTarget 10) | ConvertFrom-Json
            if ($curJson -and -not $curJson.realtime_enabled) {
                $res = Invoke-ElevatedDefenderAction 'ResumeRealtime' 10
                try { [void](Invoke-AmeInternalApiCommand -Command @{command='optimize_defender'} -Root $PSScriptRoot) } catch {}
                if ($res.Data -and $res.Data.message) { $lblIntervention.Text = [string]$res.Data.message }
            }
        } catch {}
        & $refreshReport
    })

    [void]$dlg.Controls.AddRange(@($lblHead, $txtReport, $btnSlow10, $btnTrace, $btnStop, $btnResume))
    $dlg.Add_Shown({ & $refreshReport })
    [void]$dlg.ShowDialog($view)
}

$defenderBtn.Add_Click({
    try{
        Show-DefenderDialog
        Update-AgentView
    }catch{$lblIntervention.Text = 'Errore Defender: '+$_.Exception.Message}
})

$purgeKernelBtn.Add_Click({
    try{
        $lblIntervention.Text = 'Svuotamento Kernel Cache, Standby List e pulizia log in corso...'
        $lblIntervention.ForeColor = $cAmber
        $view.Refresh()
        try { [void](Invoke-AmeInternalApiCommand -Command @{command='flush_compression'} -Root $PSScriptRoot) } catch {}
        $purgeRes = $null
        try {
            $purgeRes = Invoke-AmeInternalApiCommand -Command @{command='purge_kernel'} -Root $PSScriptRoot
        } catch {
            $purgeRes = @{ ok = $false; requires_admin = $true }
        }
        if($purgeRes -and $purgeRes.requires_admin){
            $lblIntervention.Text = 'Richiesta elevazione Amministratore (UAC) per svuotare il Kernel e i log...'
            $view.Refresh()
            $purgeScript = Join-Path $PSScriptRoot 'purge-kernel-memory.ps1'
            $resFile = Join-Path ([IO.Path]::GetTempPath()) ('ame-kernel-purge-' + [guid]::NewGuid().ToString('N') + '.json')
            $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            try{
                $elev = Start-Process -FilePath $psExe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $purgeScript + '" -CleanLogs -ResultPath "' + $resFile + '"') -Verb RunAs -WindowStyle Hidden -Wait -PassThru
                if($elev.ExitCode -eq 0){
                    $pData = $null
                    if(Test-Path -LiteralPath $resFile){
                        try { $pData = Get-Content -LiteralPath $resFile -Raw | ConvertFrom-Json } catch {}
                        try { [IO.File]::Delete($resFile) } catch {}
                    }
                    $finalMsg = if($pData -and $pData.message){ [string]$pData.message }else{ 'Svuotamento Kernel Cache, Standby List e pulizia log completati.' }
                    try { [void](Invoke-AmeInternalApiCommand -Command @{command='clear_logs';message=$finalMsg} -Root $PSScriptRoot) } catch {}
                    $log.Text = ''
                    $lblIntervention.Text = $finalMsg
                    $lblIntervention.ForeColor = $cGreen
                }else{
                    try { if(Test-Path -LiteralPath $resFile){ [IO.File]::Delete($resFile) } } catch {}
                    $lblIntervention.Text = 'Svuotamento Kernel non riuscito (codice ' + $elev.ExitCode + ').'
                    $lblIntervention.ForeColor = $cRed
                }
            }catch{
                try { if(Test-Path -LiteralPath $resFile){ [IO.File]::Delete($resFile) } } catch {}
                $lblIntervention.Text = 'Elevazione UAC annullata: svuotamento Kernel e log non eseguito.'
                $lblIntervention.ForeColor = $cAmber
            }
        }elseif($purgeRes -and $purgeRes.ok){
            $log.Text = ''
            $lblIntervention.Text = $(if($purgeRes.message){$purgeRes.message}else{'Svuotamento Kernel Cache e pulizia log completati.'})
            $lblIntervention.ForeColor = $cGreen
        }else{
            $lblIntervention.Text = $(if($purgeRes -and $purgeRes.message){$purgeRes.message}else{'Impossibile svuotare la memoria Kernel.'})
            $lblIntervention.ForeColor = $cAmber
        }
        Update-AgentView
    }catch{
        $lblIntervention.Text = 'Errore svuotamento Kernel: ' + $_.Exception.Message
        $lblIntervention.ForeColor = $cRed
    }
})

function Show-DeepPurgeDialog {
    $deepScript = Join-Path $PSScriptRoot 'deep-purge-all.ps1'
    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = 'ControlRAM - Svuota Tutto (WSL, Container, VAD e Kernel)'
    $dlg.Size = New-Object Drawing.Size(780, 560)
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.BackColor = $cBg; $dlg.ForeColor = $cText
    $dlg.Font = New-Object Drawing.Font('Segoe UI', 9.5)

    $lblHead = New-Object Windows.Forms.Label
    $lblHead.Location = New-Object Drawing.Point(16, 12); $lblHead.Size = New-Object Drawing.Size(740, 22)
    $lblHead.Text = 'SVUOTAMENTO TOTALE: WSL2 + CONTAINER + PROCESSI VAD/LEAK + PULIZIA FINALE KERNEL'
    $lblHead.Font = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold)
    $lblHead.ForeColor = $cRed

    $lblSnap = New-Object Windows.Forms.Label
    $lblSnap.Location = New-Object Drawing.Point(16, 38); $lblSnap.Size = New-Object Drawing.Size(740, 36)
    $lblSnap.ForeColor = $cTextDim
    $lblSnap.Text = 'Scansione memoria, WSL, container e processi VAD in corso...'

    $chkWsl = New-Object Windows.Forms.CheckBox
    $chkWsl.Location = New-Object Drawing.Point(16, 80); $chkWsl.Size = New-Object Drawing.Size(740, 22)
    $chkWsl.Checked = $true; $chkWsl.ForeColor = $cText
    $chkWsl.Text = 'Spegni WSL2 (wsl --shutdown + vmmemWSL / wslhost / wslservice)'

    $chkCont = New-Object Windows.Forms.CheckBox
    $chkCont.Location = New-Object Drawing.Point(16, 104); $chkCont.Size = New-Object Drawing.Size(740, 22)
    $chkCont.Checked = $true; $chkCont.ForeColor = $cText
    $chkCont.Text = 'Ferma Container & VM Host (Docker / Podman / vmwp / vmcompute)'

    $chkKernel = New-Object Windows.Forms.CheckBox
    $chkKernel.Location = New-Object Drawing.Point(16, 128); $chkKernel.Size = New-Object Drawing.Size(740, 22)
    $chkKernel.Checked = $true; $chkKernel.ForeColor = $cText
    $chkKernel.Text = 'Pulizia finale completa: Compressione + 4 Liste Kernel NT + FileCache + Log AME'

    $lblVad = New-Object Windows.Forms.Label
    $lblVad.Location = New-Object Drawing.Point(16, 158); $lblVad.Size = New-Object Drawing.Size(740, 20)
    $lblVad.Text = 'Processi VAD / Commit Alto / Handle Leak rilevati (spunta quelli da chiudere):'
    $lblVad.ForeColor = $cAmber; $lblVad.Font = New-Object Drawing.Font('Segoe UI', 9.25, [Drawing.FontStyle]::Bold)

    $clbVad = New-Object Windows.Forms.CheckedListBox
    $clbVad.Location = New-Object Drawing.Point(16, 182); $clbVad.Size = New-Object Drawing.Size(734, 175)
    $clbVad.CheckOnClick = $true
    $clbVad.BackColor = $cConsoleBg; $clbVad.ForeColor = $cText
    $clbVad.Font = New-Object Drawing.Font('Consolas', 8.75)
    $clbVad.BorderStyle = [Windows.Forms.BorderStyle]::FixedSingle

    $txtOut = New-Object Windows.Forms.TextBox
    $txtOut.Location = New-Object Drawing.Point(16, 366); $txtOut.Size = New-Object Drawing.Size(734, 90)
    $txtOut.Multiline = $true; $txtOut.ReadOnly = $true; $txtOut.ScrollBars = 'Vertical'
    $txtOut.BackColor = $cConsoleBg; $txtOut.ForeColor = [Drawing.Color]::FromArgb(226, 232, 240)
    $txtOut.Font = New-Object Drawing.Font('Consolas', 8.75)
    $txtOut.BorderStyle = [Windows.Forms.BorderStyle]::FixedSingle

    $script:deepVadItems = @()
    $loadInspect = {
        $clbVad.Items.Clear()
        $script:deepVadItems = @()
        try {
            $raw = (& $deepScript -InspectOnly | Select-Object -Last 1)
            $info = $raw | ConvertFrom-Json
            $sn = $info.snapshot
            $wslCnt = @($info.wsl.processes).Count
            $cntCnt = @($info.containers.processes).Count
            $lblSnap.Text = ("RAM lib.: {0:N1}/{1:N1} MiB | Commit: {2:N1}/{3:N1} MiB | NonPaged: {4:N1} MiB | Comp: {5:N1} MiB | Handle: {6}`r`nWSL2: attivo={7} ({8} proc.) | Container/VM: vmcompute={9} ({10} proc.)" -f `
                $sn.AvailMiB, $sn.PhysTotalMiB, $sn.CommitTotMiB, $sn.CommitLimMiB, $sn.NonPagedMiB, $sn.CompressionMiB, $sn.Handles, $info.wsl.active, $wslCnt, $info.containers.vmcompute_running, $cntCnt)
            foreach ($v in @($info.vad_candidates)) {
                $script:deepVadItems += $v
                $label = ("PID:{0,-6} {1,-16} Priv:{2,7:N1} MiB | Hnd:{3,6} | {4} | {5}" -f $v.pid, $v.name, $v.priv_mib, $v.handles, $v.reason, $v.cmd)
                $idx = $clbVad.Items.Add($label)
                $clbVad.SetItemChecked($idx, [bool]$v.default_selected)
            }
            if ($clbVad.Items.Count -eq 0) {
                $txtOut.Text = 'Nessun processo VAD/pesante sopra soglia rilevato al momento.'
            }
        } catch {
            $lblSnap.Text = 'Errore ispezione: ' + $_.Exception.Message
        }
    }

    $btnSelNone = New-StyledButton 'Deseleziona VAD' (New-Object Drawing.Size(130, 34)) $cBtnBaseBg $cBtnBaseBorder $cBtnBaseText $cBtnBaseHover
    $btnSelNone.Location = New-Object Drawing.Point(16, 468)
    $btnSelNone.Add_Click({
        for ($i = 0; $i -lt $clbVad.Items.Count; $i++) { $clbVad.SetItemChecked($i, $false) }
    })

    $btnRefresh = New-StyledButton 'Aggiorna Lista' (New-Object Drawing.Size(125, 34)) $cBtnBaseBg $cBtnBaseBorder $cBtnBaseText $cBtnBaseHover
    $btnRefresh.Location = New-Object Drawing.Point(154, 468)
    $btnRefresh.Add_Click({ & $loadInspect })

    $btnExec = New-StyledButton 'Esegui Svuota Tutto (UAC)' (New-Object Drawing.Size(220, 34)) $cBtnDangerBg $cBtnDangerBorder $cBtnDangerText $cBtnDangerHover
    $btnExec.Location = New-Object Drawing.Point(530, 468)
    $btnExec.Add_Click({
        $selectedPids = @()
        for ($i = 0; $i -lt $clbVad.Items.Count; $i++) {
            if ($clbVad.GetItemChecked($i) -and $i -lt $script:deepVadItems.Count) {
                $selectedPids += [int]$script:deepVadItems[$i].pid
            }
        }
        $ask = [Windows.Forms.MessageBox]::Show(
            ("Confermi l'esecuzione completa?`r`n- Spegni WSL2: {0}`r`n- Ferma Container/vmcompute: {1}`r`n- Termina processi VAD selezionati: {2}`r`n- Pulizia finale Kernel/Compressione/Log: {3}" -f $chkWsl.Checked, $chkCont.Checked, $selectedPids.Count, $chkKernel.Checked),
            'Conferma Svuota Tutto',
            [Windows.Forms.MessageBoxButtons]::YesNo,
            [Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($ask -ne [Windows.Forms.DialogResult]::Yes) { return }

        $txtOut.Text = 'Esecuzione Svuota Tutto in corso (conferma eventuale prompt UAC)...'
        $dlg.Refresh()
        $resFile = Join-Path ([IO.Path]::GetTempPath()) ('ame-deep-gui-' + [guid]::NewGuid().ToString('N') + '.json')
        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $argsList = @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $deepScript + '"'), '-Execute',
            '-ResultPath', ('"' + $resFile + '"')
        )
        if (-not $chkWsl.Checked) { $argsList += '-SkipWsl' }
        if (-not $chkCont.Checked) { $argsList += '-SkipContainers' }
        if (-not $chkKernel.Checked) { $argsList += '-SkipKernelAndLogs' }
        if ($selectedPids.Count -gt 0) {
            $argsList += @('-KillPids', ($selectedPids -join ','))
        }
        try {
            $isAdmNow = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
            if ($isAdmNow) {
                $proc = Start-Process -FilePath $psExe -ArgumentList ($argsList -join ' ') -WindowStyle Hidden -Wait -PassThru
            } else {
                $proc = Start-Process -FilePath $psExe -ArgumentList ($argsList -join ' ') -Verb RunAs -WindowStyle Hidden -Wait -PassThru
            }
            if (Test-Path -LiteralPath $resFile) {
                $res = Get-Content -LiteralPath $resFile -Raw | ConvertFrom-Json
                try { [IO.File]::Delete($resFile) } catch {}
                $outLines = @([string]$res.message) + @($res.actions_log | ForEach-Object { "- $_" })
                if ($res.kernel_message) { $outLines += ("- " + [string]$res.kernel_message) }
                $txtOut.Text = ($outLines -join "`r`n")
                $lblIntervention.Text = [string]$res.message
                $lblIntervention.ForeColor = $cGreen
                if ($chkKernel.Checked) {
                    try { [void](Invoke-AmeInternalApiCommand -Command @{command='clear_logs';message=[string]$res.message} -Root $PSScriptRoot) } catch {}
                    $log.Text = ''
                }
            } else {
                $txtOut.Text = "Completato con codice $($proc.ExitCode)."
            }
            & $loadInspect
            Update-AgentView
        } catch {
            try { if (Test-Path -LiteralPath $resFile) { [IO.File]::Delete($resFile) } } catch {}
            $txtOut.Text = 'Operazione annullata o non riuscita: ' + $_.Exception.Message
        }
    })

    [void]$dlg.Controls.AddRange(@($lblHead, $lblSnap, $chkWsl, $chkCont, $chkKernel, $lblVad, $clbVad, $txtOut, $btnSelNone, $btnRefresh, $btnExec))
    $dlg.Add_Shown({ & $loadInspect })
    [void]$dlg.ShowDialog($view)
}

$fullPurgeBtn.Add_Click({
    try {
        Show-DeepPurgeDialog
        Update-AgentView
    } catch {
        $lblIntervention.Text = 'Errore Svuota Tutto: ' + $_.Exception.Message
        $lblIntervention.ForeColor = $cRed
    }
})

$clampBtn.Add_Click({
    try{
        $res = Show-ClampDialog
        if($res){
            if($res.Action -eq 'clamp'){
                if(!$res.Process){throw 'Inserire il nome del processo target.'}
                $cRes = Invoke-AmeInternalApiCommand -Command @{command='set_mode';mode='clamp';target_process=$res.Process;target_threshold_mib=$res.Threshold} -Root $PSScriptRoot
                $lblIntervention.Text = ('MODALITA CLAMP ATTIVATA per "' + $res.Process + '" limitato a ' + $res.Threshold + ' MiB (Mix A+B).')
            }elseif($res.Action -eq 'standard'){
                $cRes = Invoke-AmeInternalApiCommand -Command @{command='set_mode';mode='standard'} -Root $PSScriptRoot
                $lblIntervention.Text = 'MODALITA STANDARD RIPRISTINATA (clamping rimosso).'
            }
            Update-AgentView
        }
    }catch{$lblIntervention.Text = 'Errore clamping: '+$_.Exception.Message}
})

$startupBtn.Add_Click({
    try{
        $act = if(Test-StartupEnabled){'DisableStartup'}else{'EnableStartup'}
        & (Join-Path $PSScriptRoot 'agent-control.ps1') -Action $act | Out-Null
        Update-AgentView
    }catch{$lblIntervention.Text = $_.Exception.Message}
})

$export.Add_Click({
    try{
        $zip = & (Join-Path $PSScriptRoot 'agent-control.ps1') -Action Export
        if($zip){ Start-Process explorer.exe -ArgumentList ('/select,"'+$zip.Path+'"') }
    }catch{$lblIntervention.Text = $_.Exception.Message}
})

$folder.Add_Click({
    Start-Process notepad.exe -ArgumentList ('"'+(Join-Path $PSScriptRoot 'agent-config.json')+'"')
})

# --- Timer di Aggiornamento Telemetrico (Ogni 2 Secondi) ---
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({ Update-AgentView })

try{
    Update-AgentView
    $timer.Start()
    [void]$view.ShowDialog()
}finally{
    $timer.Stop()
    $timer.Dispose()
    $view.Dispose()
}