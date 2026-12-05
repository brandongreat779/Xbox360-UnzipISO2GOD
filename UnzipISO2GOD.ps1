Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$ScriptDir     = if ($PSScriptRoot) { $PSScriptRoot } else { [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\') }
$ConfigFile    = Join-Path $ScriptDir "Xbox360UnzipISO2GOD-Config.json"
$CompletedFile = Join-Path $ScriptDir "Xbox360UnzipISO2GOD-Completed.txt"
$AppVersion    = "0.07"

$Defaults = @{
    ZipFolder = "D:\Xbox360_Zips"; TempWorkDir = "D:\Xbox360_Temp"
    Iso2GodExe = "C:\Tools\iso2god-rs.exe"; ExtractXisoExe = "C:\Tools\extract-xiso.exe"
    SevenZipExe = "C:\Program Files\7-Zip\7z.exe"; XboxIP = "192.168.1.50"
    FtpUser = "xboxftp"; FtpPass = "xboxftp"; RemoteBasePath = "/Hdd1/Content/0000000000000000"
    Threads = 4; SevenZipThreads = 2; Lookahead = 1; LowImpactPrep = $true; DeleteLocalGod = $true
}

if (Test-Path -LiteralPath $ConfigFile) {
    try {
        $loaded = Get-Content -LiteralPath $ConfigFile -Raw | ConvertFrom-Json
        foreach ($k in @($Defaults.Keys)) { if ($null -ne $loaded.$k) { $Defaults[$k] = $loaded.$k } }
    } catch { }
}

# ================= TEMP DETECTION HELPERS =================
function Test-GameOutputReady($TempWorkDir, $BaseName, $Mode) {
    if ([string]::IsNullOrWhiteSpace($TempWorkDir)) { return $false }
    $dir = Join-Path (Join-Path $TempWorkDir "output") $BaseName
    if (-not (Test-Path -LiteralPath $dir)) { return $false }
    if (Test-Path -LiteralPath (Join-Path $dir "_working.tmp")) { return $false }
    if (Test-Path -LiteralPath (Join-Path $dir "_out.ok")) { return $true }

    if ($Mode -eq "Install Disc") {
        $cDir = Get-ChildItem -LiteralPath $dir -Directory -Recurse -ErrorAction SilentlyContinue |
                Where-Object Name -eq "0000000000000000" | Select-Object -First 1
        if (-not $cDir) { return $false }
        return [bool](Get-ChildItem -LiteralPath $cDir.FullName -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1)
    }

    $tid = Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue |
           Where-Object { $_.Name -match '^[0-9A-Fa-f]{8}$' } | Select-Object -First 1
    if (-not $tid) { return $false }
    return [bool](Get-ChildItem -LiteralPath $tid.FullName -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1)
}

function Get-ReadyIsoFiles($TempWorkDir, $BaseName) {
    if ([string]::IsNullOrWhiteSpace($TempWorkDir)) { return @() }
    $isoRoot = Join-Path $TempWorkDir "iso"
    $dir     = Join-Path $isoRoot $BaseName

    if (Test-Path -LiteralPath $dir) {
        if (Test-Path -LiteralPath (Join-Path $dir "_working.tmp")) { return @() }
        $isos = @(Get-ChildItem -LiteralPath $dir -Filter "*.iso" -File -Recurse -ErrorAction SilentlyContinue | Where-Object Length -gt 0)
        if ($isos.Count -gt 0) { return $isos }
    }

    $single = Join-Path $isoRoot "$BaseName.iso"
    if (Test-Path -LiteralPath $single) {
        $f = Get-Item -LiteralPath $single
        if ($f.Length -gt 0) { return @($f) }
    }
    return @()
}

function Get-InitialRowStatus($ZipItem, $Mode, $IsDone, $TempWorkDir) {
    if ($IsDone) { return "Already Uploaded" }
    if (Test-GameOutputReady $TempWorkDir $ZipItem.BaseName $Mode) {
        return $(if ($Mode -eq "Install Disc") { "XISO Ready (Skip Prep)" } else { "GOD Ready (Skip Prep)" })
    }
    if ($ZipItem.Extension -ne ".iso" -and (Get-ReadyIsoFiles $TempWorkDir $ZipItem.BaseName).Count -gt 0) {
        return "ISO Ready (Skip Unzip)"
    }
    return "Pending"
}

function Test-HasTempFiles($TempWorkDir) {
    if ([string]::IsNullOrWhiteSpace($TempWorkDir)) { return $false }
    foreach ($sub in @("iso", "output")) {
        $p = Join-Path $TempWorkDir $sub
        if (Test-Path -LiteralPath $p) {
            if (Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | Select-Object -First 1) { return $true }
        }
    }
    return $false
}

# ================= GUI HELPERS =================
function Add-Ctrl($parent, $ctrl, $x, $y, $w, $h) {
    $ctrl.Location = [Drawing.Point]::new($x, $y)
    $ctrl.Size     = [Drawing.Size]::new($w, $h)
    $parent.Controls.Add($ctrl)
    return $ctrl
}
function Add-Label($p, $t, $x, $y, $w = 110) {
    $c = [Windows.Forms.Label]::new(); $c.Text = $t; Add-Ctrl $p $c $x $y $w 20
}
function Add-TextBox($p, $t, $x, $y, $w, $pw = $false) {
    $c = [Windows.Forms.TextBox]::new(); $c.Text = $t; $c.UseSystemPasswordChar = $pw; Add-Ctrl $p $c $x $y $w 23
}
function Add-Button($p, $t, $x, $y, $w, $h = 24) {
    $c = [Windows.Forms.Button]::new(); $c.Text = $t; Add-Ctrl $p $c $x $y $w $h
}
function Add-PathRow($p, $label, $val, $y, $isFolder = $false, $reloadQueue = $false) {
    Add-Label $p $label 12 ($y + 3) 135 | Out-Null
    $tb  = Add-TextBox $p $val 150 $y 500
    $btn = Add-Button  $p "Browse..." 658 ($y - 1) 80
    $btn.Tag = @{ TB = $tb; Folder = $isFolder; Reload = $reloadQueue }
    $btn.Add_Click({
        $meta = $this.Tag
        if ($meta.Folder) {
            $dlg = [Windows.Forms.FolderBrowserDialog]::new()
            $dlg.SelectedPath = $meta.TB.Text
            if ($dlg.ShowDialog() -eq "OK") { $meta.TB.Text = $dlg.SelectedPath; if ($meta.Reload) { Load-Queue } }
        } else {
            $dlg = [Windows.Forms.OpenFileDialog]::new()
            $dlg.Filter = "Executables (*.exe)|*.exe|All Files (*.*)|*.*"
            if ($dlg.ShowDialog() -eq "OK") { $meta.TB.Text = $dlg.FileName }
        }
    })
    return @($tb, $btn)
}

# ================= BUILD GUI =================
$form = [Windows.Forms.Form]::new()
$form.Text          = "Xbox360UnzipISO2GOD v$AppVersion"
$form.Size          = [Drawing.Size]::new(790, 903)
$form.MinimumSize   = [Drawing.Size]::new(790, 903)
$form.StartPosition = "CenterScreen"
$form.Font          = [Drawing.Font]::new("Segoe UI", 9)

try {
    $exePath = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    if ($exePath -notlike "*powershell*.exe" -and $exePath -notlike "*pwsh*.exe") {
        $form.Icon = [Drawing.Icon]::ExtractAssociatedIcon($exePath)
    } elseif (Test-Path -LiteralPath (Join-Path $ScriptDir "icon.ico")) {
        $form.Icon = [Drawing.Icon]::new((Join-Path $ScriptDir "icon.ico"))
    }
} catch { }

# Group 1: Folders & Tools
$grpPaths = Add-Ctrl $form ([Windows.Forms.GroupBox]@{ Text = "Folders & Tools" }) 12 10 750 168
$btnInfo  = Add-Button $form "Info" 702 2 60 22
$btnInfo.BringToFront()

$txtZipFolder,   $btnZipBrowse  = Add-PathRow $grpPaths "Archive Folder:"          $Defaults.ZipFolder      21  $true  $true
$txtTempDir,     $btnTempBrowse = Add-PathRow $grpPaths "Temp Folder:"             $Defaults.TempWorkDir    49  $true  $true
$txtIso2God,     $btnIsoBrowse  = Add-PathRow $grpPaths "iso2god rs.exe location:" $Defaults.Iso2GodExe     77  $false $false
$txtExtractXiso, $btnXisoBrowse = Add-PathRow $grpPaths "extract-xiso.exe:"        $Defaults.ExtractXisoExe 105 $false $false
$txt7z,          $btn7zBrowse   = Add-PathRow $grpPaths "7z.exe:"                  $Defaults.SevenZipExe    133 $false $false

# Group 2: FTP & Options
$grpFtp = Add-Ctrl $form ([Windows.Forms.GroupBox]@{ Text = "Xbox 360 FTP & Options" }) 12 184 750 114
Add-Label $grpFtp "Xbox IP:"     12  24 58 | Out-Null; $txtXboxIP  = Add-TextBox $grpFtp $Defaults.XboxIP  74  21 130
Add-Label $grpFtp "FTP User:"    218 24 62 | Out-Null; $txtFtpUser = Add-TextBox $grpFtp $Defaults.FtpUser 284 21 100
Add-Label $grpFtp "FTP Pass:"    398 24 62 | Out-Null; $txtFtpPass = Add-TextBox $grpFtp $Defaults.FtpPass 464 21 100 $true
Add-Label $grpFtp "FTP Threads:" 578 24 82 | Out-Null

$numThreads = Add-Ctrl $grpFtp ([Windows.Forms.NumericUpDown]@{ Minimum = 1; Maximum = 32 }) 664 21 74 23
$numThreads.Value = [math]::Max(1, [math]::Min(32, [int]$Defaults.Threads))

Add-Label $grpFtp "Remote Path:" 12 54 78 | Out-Null
$txtRemotePath = Add-TextBox $grpFtp $Defaults.RemoteBasePath 92 51 410

$lblLookahead = Add-Label $grpFtp "Lookahead:" 514 54 68
$numLookahead = Add-Ctrl $grpFtp ([Windows.Forms.NumericUpDown]@{ Minimum = 0; Maximum = 5 }) 584 51 54 23
$numLookahead.Value = [math]::Max(0, [math]::Min(5, [int]$Defaults.Lookahead))

$btnTestFtp = Add-Button $grpFtp "Test FTP" 658 50 80

Add-Label $grpFtp "7z Threads:" 12 84 78 | Out-Null
$num7zThreads = Add-Ctrl $grpFtp ([Windows.Forms.NumericUpDown]@{ Minimum = 1; Maximum = 32 }) 92 81 54 23
$num7zThreads.Value = [math]::Max(1, [math]::Min(32, [int]$Defaults.SevenZipThreads))

$chkLowImpact = Add-Ctrl $grpFtp ([Windows.Forms.CheckBox]@{
    Text = "Low-Impact Prep (Idle priority, 1 thread during FTP)"; Checked = [bool]$Defaults.LowImpactPrep
}) 162 82 320 22

$chkDeleteGod = Add-Ctrl $grpFtp ([Windows.Forms.CheckBox]@{
    Text = "Delete local output after upload"; Checked = [bool]$Defaults.DeleteLocalGod
}) 496 82 242 22

# Group 3: Queue
$grpQueue = Add-Ctrl $form ([Windows.Forms.GroupBox]@{ Text = "Queue (Checked items will run in order)" }) 12 304 750 224
$lvQueue  = Add-Ctrl $grpQueue ([Windows.Forms.ListView]@{
    View = "Details"; CheckBoxes = $true; FullRowSelect = $true; GridLines = $true; HideSelection = $false
}) 12 22 726 152
$lvQueue.Columns.Add("#", 48) | Out-Null
$lvQueue.Columns.Add("Game (.zip / .7z / .rar / .iso)", 385) | Out-Null
$lvQueue.Columns.Add("Mode", 100) | Out-Null
$lvQueue.Columns.Add("Status", 165) | Out-Null

$script:UpdatingQueueUI = $false
$lvQueue.Add_ItemCheck({
    param($s, $e)
    if ($script:Sync.Running -and -not $script:UpdatingQueueUI) { $e.NewValue = $e.CurrentValue }
})

$btnRefresh    = Add-Button $grpQueue "Refresh"       12  182 60  28
$btnSelectAll  = Add-Button $grpQueue "All"           76  182 36  28
$btnSelectNone = Add-Button $grpQueue "None"          116 182 44  28
$btnMoveUp     = Add-Button $grpQueue "Up"            164 182 36  28
$btnMoveDown   = Add-Button $grpQueue "Down"          204 182 46  28
$btnToggleMode = Add-Button $grpQueue "Toggle Mode"   254 182 105 28
$btnResetHist  = Add-Button $grpQueue "Reset History" 365 182 95  28
$btnStart      = Add-Button $grpQueue "Start Queue"   478 182 90  28
$btnPause      = Add-Button $grpQueue "Pause"         572 182 80  28
$btnCancel     = Add-Button $grpQueue "Cancel"        656 182 82  28
$btnPause.Enabled  = $false
$btnCancel.Enabled = $false

# Section 4: Progress & Log
$boldFont           = [Drawing.Font]::new("Segoe UI", 9, [Drawing.FontStyle]::Bold)
$lblOverall         = Add-Label $form "Overall Batch: 0 / 0 games (0%) | Elapsed: 00:00" 14 536 746; $lblOverall.Font = $boldFont
$progressBarOverall = Add-Ctrl $form ([Windows.Forms.ProgressBar]@{ Minimum = 0; Maximum = 100 }) 12 556 750 16

$lblPrep            = Add-Label $form "Prep: Idle. | Elapsed: 00:00" 14 578 746; $lblPrep.Font = $boldFont
$progressBarPrep    = Add-Ctrl $form ([Windows.Forms.ProgressBar]@{ Minimum = 0; Maximum = 100 }) 12 598 750 18

$lblStatus          = Add-Label $form "FTP Upload: Ready. | Elapsed: 00:00" 14 622 746; $lblStatus.Font = $boldFont
$progressBar        = Add-Ctrl $form ([Windows.Forms.ProgressBar]@{ Minimum = 0; Maximum = 100 }) 12 642 750 18

$txtLog = Add-Ctrl $form ([Windows.Forms.TextBox]@{
    Multiline = $true; ReadOnly = $true; ScrollBars = "Vertical"
    BackColor = [Drawing.Color]::FromArgb(24, 24, 24)
    ForeColor = [Drawing.Color]::FromArgb(225, 225, 225)
    Font      = [Drawing.Font]::new("Consolas", 9)
}) 12 668 750 184

# Resize Anchors
$aTLR  = [Windows.Forms.AnchorStyles]"Top, Left, Right"
$aTR   = [Windows.Forms.AnchorStyles]"Top, Right"
$aTBLR = [Windows.Forms.AnchorStyles]"Top, Bottom, Left, Right"

@($grpPaths, $grpFtp, $grpQueue, $txtZipFolder, $txtTempDir, $txtIso2God, $txtExtractXiso,
  $txt7z, $txtRemotePath, $lvQueue, $lblOverall, $progressBarOverall, $lblPrep, $progressBarPrep,
  $lblStatus, $progressBar) | ForEach-Object { $_.Anchor = $aTLR }
@($btnInfo, $btnZipBrowse, $btnTempBrowse, $btnIsoBrowse, $btnXisoBrowse, $btn7zBrowse,
  $lblLookahead, $numLookahead, $chkDeleteGod, $btnTestFtp, $btnStart, $btnPause, $btnCancel) | ForEach-Object { $_.Anchor = $aTR }
$txtLog.Anchor = $aTBLR

# ================= UI LOGIC =================
function Get-CurrentConfig {
    @{
        ZipFolder       = $txtZipFolder.Text.Trim();   TempWorkDir    = $txtTempDir.Text.Trim()
        Iso2GodExe      = $txtIso2God.Text.Trim();     ExtractXisoExe = $txtExtractXiso.Text.Trim()
        SevenZipExe     = $txt7z.Text.Trim();          XboxIP         = $txtXboxIP.Text.Trim()
        FtpUser         = $txtFtpUser.Text;            FtpPass        = $txtFtpPass.Text
        RemoteBasePath  = $txtRemotePath.Text.Trim();  Threads        = [int]$numThreads.Value
        SevenZipThreads = [int]$num7zThreads.Value;    Lookahead      = [int]$numLookahead.Value
        LowImpactPrep   = $chkLowImpact.Checked;       DeleteLocalGod = $chkDeleteGod.Checked
    }
}
function Save-Config { try { Get-CurrentConfig | ConvertTo-Json | Set-Content -LiteralPath $ConfigFile -Encoding UTF8 } catch { } }
function Append-Log($m) { $txtLog.AppendText("[$(Get-Date -Format 'HH:mm:ss')] $m`r`n") }
function Format-Elapsed($sw) {
    $ts = $sw.Elapsed
    if ($ts.TotalHours -ge 1) { return $ts.ToString("hh\:mm\:ss") }
    return $ts.ToString("mm\:ss")
}

function Load-Queue {
    $lvQueue.Items.Clear()
    $folder  = $txtZipFolder.Text.Trim()
    $tempDir = $txtTempDir.Text.Trim()
    if (-not (Test-Path -LiteralPath $folder)) { $lblStatus.Text = "Archive folder not found."; return }

    $completed = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    if (Test-Path -LiteralPath $CompletedFile) {
        Get-Content -LiteralPath $CompletedFile | ForEach-Object { if ($_.Trim()) { [void]$completed.Add($_.Trim()) } }
    }

    $zips = @(Get-ChildItem -LiteralPath $folder -File | Where-Object {
        if ($_.Name -match '\.(zip|7z)\.(\d{3})$') { return ([int]$Matches[2] -eq 1) }
        if ($_.Extension -notin ".zip", ".7z", ".rar", ".iso") { return $false }
        if ($_.Name -match '\.part(\d+)\.rar$') { return ([int]$Matches[1] -eq 1) }
        return $true
    } | Sort-Object Name)

    $pending = 0; $cached = 0
    for ($i = 0; $i -lt $zips.Count; $i++) {
        $done   = $completed.Contains($zips[$i].Name)
        $mode   = if ($zips[$i].Name -match '(?i)install') { "Install Disc" } else { "Play (GOD)" }
        $status = Get-InitialRowStatus $zips[$i] $mode $done $tempDir
        $item   = [Windows.Forms.ListViewItem]::new(($i + 1).ToString())
        $item.SubItems.AddRange(@($zips[$i].Name, $mode, $status))
        $item.Checked = -not $done
        $item.Tag     = $zips[$i].FullName
        if (-not $done) {
            $pending++
            if ($status -like "*Ready*") { $cached++ }
        }
        $lvQueue.Items.Add($item) | Out-Null
    }
    $cacheNote = if ($cached -gt 0) { ", $cached cached in temp" } else { "" }
    $lblStatus.Text = "Loaded $($zips.Count) game(s) ($pending pending$cacheNote, $($zips.Count - $pending) already uploaded)."
}

function Move-QueueItem($delta) {
    if ($lvQueue.SelectedIndices.Count -eq 0) { return }
    $idx = $lvQueue.SelectedIndices[0]
    $new = $idx + $delta
    if ($new -lt 0 -or $new -ge $lvQueue.Items.Count) { return }

    if ($script:Sync.Running) {
        if ($lvQueue.Items[$idx].SubItems[3].Text -ne "Queued" -or $lvQueue.Items[$new].SubItems[3].Text -ne "Queued") {
            return
        }
    }

    $script:UpdatingQueueUI = $true
    try {
        $item = $lvQueue.Items[$idx]
        $lvQueue.Items.RemoveAt($idx)
        $lvQueue.Items.Insert($new, $item)
        $item.Selected = $true; $item.EnsureVisible()
        for ($i = 0; $i -lt $lvQueue.Items.Count; $i++) { $lvQueue.Items[$i].Text = ($i + 1).ToString() }
    } finally { $script:UpdatingQueueUI = $false }

    if ($script:Sync.Running) {
        [Threading.Monitor]::Enter($script:Sync.PendingJobs.SyncRoot)
        try {
            $script:Sync.PendingJobs.Clear()
            for ($i = 0; $i -lt $lvQueue.Items.Count; $i++) {
                $it = $lvQueue.Items[$i]
                if ($it.SubItems[3].Text -eq "Queued") {
                    [void]$script:Sync.PendingJobs.Add(@{ Path = [string]$it.Tag; Mode = $it.SubItems[2].Text })
                }
            }
        } finally { [Threading.Monitor]::Exit($script:Sync.PendingJobs.SyncRoot) }
    }
}

function Set-ControlsEnabled($on) {
    @($txtZipFolder, $btnZipBrowse, $txtTempDir, $btnTempBrowse, $txtIso2God, $btnIsoBrowse,
      $txtExtractXiso, $btnXisoBrowse, $txt7z, $btn7zBrowse, $txtXboxIP, $txtFtpUser, $txtFtpPass,
      $numThreads, $num7zThreads, $numLookahead, $txtRemotePath, $chkLowImpact, $chkDeleteGod,
      $btnTestFtp, $btnRefresh, $btnSelectAll, $btnSelectNone,
      $btnToggleMode, $btnResetHist, $btnStart) | ForEach-Object { $_.Enabled = $on }
    $btnPause.Enabled  = -not $on
    if ($on) { $btnPause.Text = "Pause" }
    $btnCancel.Enabled = -not $on
}

function Test-FtpConnection {
    $rp   = $txtRemotePath.Text.Trim().Trim('/')
    $uri  = if ($rp) { "ftp://$($txtXboxIP.Text.Trim())/$rp/" } else { "ftp://$($txtXboxIP.Text.Trim())/" }
    $resp = $null
    try {
        $req = [Net.FtpWebRequest]::Create($uri)
        $req.Credentials = [Net.NetworkCredential]::new($txtFtpUser.Text, $txtFtpPass.Text)
        $req.Method = [Net.WebRequestMethods+Ftp]::ListDirectory
        $req.UsePassive = $true; $req.KeepAlive = $false; $req.Timeout = 5000
        $resp = $req.GetResponse()
        return @{ Ok = $true; Uri = $uri; Error = "" }
    } catch {
        return @{ Ok = $false; Uri = $uri; Error = $_.Exception.Message }
    } finally { if ($resp) { $resp.Close() } }
}

$btnRefresh.Add_Click({ Load-Queue })
$btnSelectAll.Add_Click({ foreach ($i in $lvQueue.Items) { $i.Checked = $true } })
$btnSelectNone.Add_Click({ foreach ($i in $lvQueue.Items) { $i.Checked = $false } })
$btnMoveUp.Add_Click({ Move-QueueItem -1 })
$btnMoveDown.Add_Click({ Move-QueueItem 1 })

$btnToggleMode.Add_Click({
    if ($lvQueue.SelectedItems.Count -eq 0) {
        [Windows.Forms.MessageBox]::Show("Select one or more rows first to toggle between Play (GOD) and Install Disc.", "Select a Row", "OK", "Information") | Out-Null
        return
    }
    $tempDir = $txtTempDir.Text.Trim()
    foreach ($i in $lvQueue.SelectedItems) {
        $newMode = if ($i.SubItems[2].Text -eq "Play (GOD)") { "Install Disc" } else { "Play (GOD)" }
        $i.SubItems[2].Text = $newMode
        if ($i.SubItems[3].Text -ne "Already Uploaded") {
            $zipItem = Get-Item -LiteralPath ([string]$i.Tag) -ErrorAction SilentlyContinue
            if ($zipItem) { $i.SubItems[3].Text = Get-InitialRowStatus $zipItem $newMode $false $tempDir }
        }
    }
})

$btnResetHist.Add_Click({
    if (-not (Test-Path -LiteralPath $CompletedFile)) {
        [Windows.Forms.MessageBox]::Show("No completed games history found to clear.", "Reset History", "OK", "Information") | Out-Null; return
    }
    if ([Windows.Forms.MessageBox]::Show("Clear all completed games from history? Previously uploaded games will be marked Pending again.", "Confirm Reset History", "YesNo", "Warning") -eq "Yes") {
        try { Remove-Item -LiteralPath $CompletedFile -Force; Append-Log "Cleared completed games history."; Load-Queue }
        catch { [Windows.Forms.MessageBox]::Show("Failed to clear history: $($_.Exception.Message)", "Error", "OK", "Error") | Out-Null }
    }
})

$btnInfo.Add_Click({
    $f = [Windows.Forms.Form]@{
        Text = "Xbox360UnzipISO2GOD v$AppVersion - Information"; Size = [Drawing.Size]::new(450, 340)
        StartPosition = "CenterParent"; FormBorderStyle = "FixedDialog"
        MaximizeBox = $false; MinimizeBox = $false; Font = [Drawing.Font]::new("Segoe UI", 9)
    }
    Add-Label $f "Required Tools (click a link to open in your browser):" 14 14 410 | Out-Null
    $links = @(
        @{ L = "iso2god-rs (Play Discs - CLI version):";                U = "https://github.com/iliazeus/iso2god-rs/releases";  Y = 42 }
        @{ L = "extract-xiso (Install Discs - extracts Content folder):"; U = "https://github.com/XboxDev/extract-xiso/releases"; Y = 94 }
        @{ L = "7-Zip (Archive extraction):";                           U = "https://github.com/ip7z/7zip/releases";            Y = 146 }
        @{ L = "";                                                      U = "https://www.7-zip.org/";                           Y = 166 }
        @{ L = "Icon: Xbox 360 folder file Icon by tRiBaLmArKiNgS";     U = "https://icon-icons.com/authors/33-tribalmarkings"; Y = 218 }
    )
    foreach ($entry in $links) {
        if ($entry.L) { Add-Label $f $entry.L 14 $entry.Y 410 | Out-Null }
        $lnk = [Windows.Forms.LinkLabel]@{ Text = $entry.U; Location = [Drawing.Point]::new(14, ($entry.Y + 20)); AutoSize = $true }
        $lnk.Add_LinkClicked({ Start-Process $this.Text })
        $f.Controls.Add($lnk)
    }
    $btnClose = Add-Button $f "Close" 345 266 75 26
    $btnClose.Add_Click({ $f.Close() })
    $f.AcceptButton = $btnClose
    [void]$f.ShowDialog($form); $f.Dispose()
})

$btnTestFtp.Add_Click({
    Save-Config
    $lblStatus.Text = "Testing FTP connection..."; $form.Refresh()
    $chk = Test-FtpConnection
    if ($chk.Ok) {
        $lblStatus.Text = "FTP test succeeded."; Append-Log "FTP Test OK: $($chk.Uri)"
        [Windows.Forms.MessageBox]::Show("Successfully connected to:`n$($chk.Uri)", "FTP Test Passed", "OK", "Information") | Out-Null
    } else {
        $lblStatus.Text = "FTP test failed."; Append-Log "FTP Test FAILED ($($chk.Uri)): $($chk.Error)"
        [Windows.Forms.MessageBox]::Show("Could not connect to:`n$($chk.Uri)`n`nError: $($chk.Error)", "FTP Test Failed", "OK", "Error") | Out-Null
    }
})

$btnPause.Add_Click({
    if (-not $script:Sync.Running) { return }
    if (-not $script:Sync.Paused) {
        $script:Sync.Paused = $true
        $script:Sync.OverallSW.Stop()
        $script:Sync.PrepSW.Stop()
        $script:Sync.FtpSW.Stop()
        $btnPause.Text  = "Resume"
        $lblStatus.Text = "FTP Upload: Paused. | Elapsed: $(Format-Elapsed $script:Sync.FtpSW)"
        Append-Log "Queue paused by user."
    } else {
        $btnPause.Enabled = $false
        $lblStatus.Text   = "Checking FTP connection before resuming..."
        $form.Refresh()

        $chk = Test-FtpConnection
        $btnPause.Enabled = $true
        if (-not $chk.Ok) {
            Append-Log "Resume blocked - FTP unreachable ($($chk.Uri)): $($chk.Error)"
            [Windows.Forms.MessageBox]::Show("Cannot resume: Xbox 360 FTP is unreachable.`n$($chk.Uri)`n`nError: $($chk.Error)", "FTP Check Failed", "OK", "Warning") | Out-Null
            $lblStatus.Text = "FTP Upload: Paused (FTP unreachable). | Elapsed: $(Format-Elapsed $script:Sync.FtpSW)"
            return
        }

        Append-Log "FTP connection verified. Resuming queue..."
        $script:Sync.OverallSW.Start()
        if ($script:Sync.PrepActive) { $script:Sync.PrepSW.Start() }
        if ($script:Sync.Uploading)  { $script:Sync.FtpSW.Start() }
        $script:Sync.Paused = $false
        $btnPause.Text      = "Pause"
    }
})

# ================= BACKGROUND WORKER (MODULAR LOOKAHEAD PIPELINE) =================
$script:Sync = [hashtable]::Synchronized(@{
    Running = $false; Paused = $false; CancelRequested = $false; Finished = $false
    Uploading = $false; PrepActive = $false; KeepTempOnExit = $false
    OverallSW = [Diagnostics.Stopwatch]::new()
    PrepSW    = [Diagnostics.Stopwatch]::new()
    FtpSW     = [Diagnostics.Stopwatch]::new()
    StatusText = "FTP Upload: Ready."; Progress = 0; ProgressStyle = "Blocks"
    PrepText = "Prep: Idle."; PrepProgress = 0; PrepStyle = "Blocks"
    OverallText = "Overall Batch: 0 / 0 games (0%)"; OverallProgress = 0
    PendingJobs  = [Collections.ArrayList]::Synchronized([Collections.ArrayList]::new())
    Logs         = [Collections.Concurrent.ConcurrentQueue[string]]::new()
    QueueUpdates = [Collections.Concurrent.ConcurrentQueue[hashtable]]::new()
})
$script:WorkerRunspace = $script:WorkerPS = $script:WorkerHandle = $null

$workerScript = {
    param($Cfg, $Total, $CompletedFile, $Sync)

    try { [Threading.Thread]::CurrentThread.Priority = [Threading.ThreadPriority]::AboveNormal } catch { }

    function Log($m) { $Sync.Logs.Enqueue($m) }
    function Set-Row($path, $st, $uncheck = $false) { $Sync.QueueUpdates.Enqueue(@{ Path = $path; Status = $st; Uncheck = $uncheck }) }
    function Update-Overall($done, $tot) {
        $pct = if ($tot -gt 0) { [int][math]::Min(100, ($done / $tot) * 100) } else { 100 }
        $Sync.OverallProgress = $pct; $Sync.OverallText = "Overall Batch: $done / $tot games ($pct%)"
    }

    function Ensure-FtpPath($XboxIP, $RemoteBase, $Creds) {
        if (-not $RemoteBase) { return }
        $cur = ""
        foreach ($seg in ($RemoteBase.Trim('/').Split('/') | Where-Object { $_ })) {
            $cur += "/$([Uri]::EscapeDataString($seg))"
            $r = $null
            try {
                $mk = [Net.FtpWebRequest]::Create("ftp://$XboxIP$cur")
                $mk.Credentials = $Creds; $mk.Method = [Net.WebRequestMethods+Ftp]::MakeDirectory
                $mk.UsePassive = $true; $mk.KeepAlive = $false; $mk.Timeout = 15000
                $r = $mk.GetResponse()
            } catch { } finally { if ($r) { $r.Close() } }
        }
    }

    function Upload-FtpDir($LocalPath, $RemoteUri, $Creds, $QLabel, $State) {
        $r = $null
        try {
            $mk = [Net.FtpWebRequest]::Create($RemoteUri)
            $mk.Credentials = $Creds; $mk.Method = [Net.WebRequestMethods+Ftp]::MakeDirectory
            $mk.UsePassive = $true; $mk.KeepAlive = $false; $mk.Timeout = 30000
            $r = $mk.GetResponse()
        } catch { } finally { if ($r) { $r.Close() } }

        foreach ($item in Get-ChildItem -LiteralPath $LocalPath) {
            if ($Sync.CancelRequested) { throw "Cancelled by user." }
            $uri = "$RemoteUri/$([Uri]::EscapeDataString($item.Name))"
            if ($item.PSIsContainer) { Upload-FtpDir $item.FullName $uri $Creds $QLabel $State; continue }

            for ($attempt = 1; $attempt -le 3; $attempt++) {
                while ($Sync.Paused -and -not $Sync.CancelRequested) { Start-Sleep -Milliseconds 250 }
                if ($Sync.CancelRequested) { throw "Cancelled by user." }

                Log $(if ($attempt -eq 1) { "  Uploading: $($item.Name)" } else { "  Reconnecting & retrying ($attempt/3): $($item.Name)" })
                $req = [Net.FtpWebRequest]::Create($uri)
                $req.Credentials = $Creds; $req.Method = [Net.WebRequestMethods+Ftp]::UploadFile
                $req.UseBinary = $true; $req.UsePassive = $true; $req.KeepAlive = $false
                $req.Timeout = 600000; $req.ReadWriteTimeout = 600000

                $fs = $ftp = $resp = $null
                $fileBytesSent = [long]0
                try {
                    $fs  = [IO.File]::OpenRead($item.FullName)
                    $ftp = $req.GetRequestStream()
                    $buf = [byte[]]::new(262144)
                    while (($read = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
                        if ($Sync.Paused) {
                            $pauseStart = [datetime]::UtcNow
                            $Sync.StatusText = "FTP Upload: $QLabel Paused [$($item.Name)]"
                            while ($Sync.Paused -and -not $Sync.CancelRequested) { Start-Sleep -Milliseconds 250 }
                            $State.StartTime = $State.StartTime.Add(([datetime]::UtcNow - $pauseStart))
                        }
                        if ($Sync.CancelRequested) { throw "Cancelled by user." }
                        $ftp.Write($buf, 0, $read)
                        $fileBytesSent   += $read
                        $State.SentBytes += $read
                        $now = [datetime]::UtcNow
                        if (($now - $State.LastUpdate).TotalMilliseconds -ge 1000 -or $State.SentBytes -eq $State.TotalBytes) {
                            $tot = $State.TotalBytes; $sent = $State.SentBytes
                            $pct = if ($tot -gt 0) { [int][math]::Min(100, ($sent / $tot) * 100) } else { 100 }
                            $spd = ""
                            $el  = ($now - $State.StartTime).TotalSeconds
                            if ($el -ge 0.5 -and $sent -gt 0) {
                                $bps = $sent / $el
                                $eta = [timespan]::FromSeconds([int][math]::Max(0, ($tot - $sent) / $bps))
                                $etaStr = if ($eta.TotalHours -ge 1) { $eta.ToString("hh\:mm\:ss") } else { $eta.ToString("mm\:ss") }
                                $spd = " | $([math]::Round($bps / 1MB, 2)) MB/s | ETA $etaStr"
                            }
                            $Sync.ProgressStyle = "Blocks"; $Sync.Progress = $pct
                            $Sync.StatusText = "FTP Upload: $QLabel ($([math]::Round($sent/1MB,1)) / $([math]::Round($tot/1MB,1)) MB - $pct%$spd) [$($item.Name)]"
                            $State.LastUpdate = $now
                        }
                    }
                    $ftp.Close(); $ftp = $null
                    $resp = $req.GetResponse()
                    break
                } catch {
                    if ($Sync.CancelRequested -or $attempt -ge 3) { throw }
                    $State.SentBytes -= $fileBytesSent
                    Log "  FTP error on $($item.Name) ($($_.Exception.Message)). Retrying in 2s..."
                    Start-Sleep -Seconds 2
                } finally {
                    if ($ftp)  { $ftp.Dispose() }
                    if ($fs)   { $fs.Dispose() }
                    if ($resp) { $resp.Close() }
                }
            }
        }
    }

    # Producer script: dynamically pulls from PendingJobs up to (1 + Lookahead) games in the pipeline
    $prepScript = {
        param($Cfg, $Total, $TempIsoRoot, $TempOutRoot, $PrepQueue, $Sem, $Sync)

        function Log($m) { $Sync.Logs.Enqueue($m) }
        function Set-Row($path, $st) { $Sync.QueueUpdates.Enqueue(@{ Path = $path; Status = $st; Uncheck = $false }) }
        function Clear-Dir($p) { if (Test-Path -LiteralPath $p) { Get-ChildItem -LiteralPath $p -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue } }

        function Test-GameOutputReady($OutDir, $Mode) {
            if (-not (Test-Path -LiteralPath $OutDir)) { return $false }
            if (Test-Path -LiteralPath (Join-Path $OutDir "_working.tmp")) { return $false }
            if (Test-Path -LiteralPath (Join-Path $OutDir "_out.ok")) { return $true }
            if ($Mode -eq "Install Disc") {
                $cDir = Get-ChildItem -LiteralPath $OutDir -Directory -Recurse -ErrorAction SilentlyContinue |
                        Where-Object Name -eq "0000000000000000" | Select-Object -First 1
                if (-not $cDir) { return $false }
                return [bool](Get-ChildItem -LiteralPath $cDir.FullName -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1)
            }
            $tid = Get-ChildItem -LiteralPath $OutDir -Directory -ErrorAction SilentlyContinue |
                   Where-Object { $_.Name -match '^[0-9A-Fa-f]{8}$' } | Select-Object -First 1
            if (-not $tid) { return $false }
            return [bool](Get-ChildItem -LiteralPath $tid.FullName -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1)
        }

        function Get-ReadyIsoFiles($IsoRoot, $BaseName) {
            $dir = Join-Path $IsoRoot $BaseName
            if (Test-Path -LiteralPath $dir) {
                if (Test-Path -LiteralPath (Join-Path $dir "_working.tmp")) { return @() }
                $isos = @(Get-ChildItem -LiteralPath $dir -Filter "*.iso" -File -Recurse -ErrorAction SilentlyContinue | Where-Object Length -gt 0)
                if ($isos.Count -gt 0) { return $isos }
            }
            $single = Join-Path $IsoRoot "$BaseName.iso"
            if (Test-Path -LiteralPath $single) {
                $f = Get-Item -LiteralPath $single
                if ($f.Length -gt 0) { return @($f) }
            }
            return @()
        }

        function Run-External($Exe, $ArgsStr, $RowPath, $RowPrefix, $StatusPrefix, $Marquee = $false) {
            $psi = [Diagnostics.ProcessStartInfo]@{
                FileName = $Exe; Arguments = $ArgsStr; UseShellExecute = $false; CreateNoWindow = $true
                RedirectStandardOutput = $true; RedirectStandardError = $true
            }
            $proc = $null
            try {
                $Sync.PrepStyle = if ($Marquee) { "Marquee" } else { "Blocks" }
                if (-not $Marquee) { $Sync.PrepProgress = 0 }
                $proc = [Diagnostics.Process]::Start($psi)
                try {
                    $proc.PriorityClass = if ($Cfg.LowImpactPrep) {
                        [Diagnostics.ProcessPriorityClass]::Idle
                    } else {
                        [Diagnostics.ProcessPriorityClass]::BelowNormal
                    }
                } catch { }
                $errTask = $proc.StandardError.ReadToEndAsync()
                $outBuf  = [Text.StringBuilder]::new()
                $buf     = [char[]]::new(256)
                $rdTask  = $proc.StandardOutput.ReadAsync($buf, 0, $buf.Length)
                $last    = [datetime]::MinValue

                while (-not $proc.HasExited -or -not $rdTask.IsCompleted) {
                    if ($Sync.CancelRequested) { try { $proc.Kill() } catch { }; return -999 }
                    if ($rdTask.Wait(200)) {
                        $n = $rdTask.Result
                        if ($n -le 0) { break }
                        $chunk = [string]::new($buf, 0, $n)
                        [void]$outBuf.Append($chunk)
                        $m = [regex]::Matches($chunk, '(\d{1,3})%')
                        if ($m.Count -gt 0 -and ([datetime]::UtcNow - $last).TotalMilliseconds -ge 500) {
                            $pct = [int]$m[$m.Count - 1].Groups[1].Value
                            Set-Row $RowPath "$RowPrefix ($pct%)"
                            $Sync.PrepStyle = "Blocks"; $Sync.PrepProgress = [math]::Min(100, $pct)
                            $Sync.PrepText  = "Prep: $StatusPrefix ($pct%)"
                            $last = [datetime]::UtcNow
                        }
                        $rdTask = $proc.StandardOutput.ReadAsync($buf, 0, $buf.Length)
                    }
                }
                $proc.WaitForExit()
                $err = $errTask.Result.Trim(); $out = $outBuf.ToString().Trim()
                if ($proc.ExitCode -ne 0) {
                    if ($err) { Log "  [STDERR] $err" } elseif ($out) { Log "  [STDOUT] $out" }
                }
                return $proc.ExitCode
            } finally {
                $Sync.PrepStyle = "Blocks"
                if ($proc) { $proc.Dispose() }
            }
        }

        try {
            $preppedIdx = 0
            while ($true) {
                $Sync.PrepActive = $false
                $Sync.PrepSW.Reset()
                $Sync.PrepText = "Prep: Waiting for upload slot..."
                while (-not $Sem.Wait(200)) {
                    if ($Sync.CancelRequested) { return }
                }
                if ($Sync.CancelRequested) { [void]$Sem.Release(); return }

                if ($Sync.Paused) {
                    $Sync.PrepText = "Prep: Paused."
                    while ($Sync.Paused -and -not $Sync.CancelRequested) { Start-Sleep -Milliseconds 250 }
                    if ($Sync.CancelRequested) { [void]$Sem.Release(); return }
                }

                $job = $null
                [Threading.Monitor]::Enter($Sync.PendingJobs.SyncRoot)
                try {
                    if ($Sync.PendingJobs.Count -gt 0) {
                        $job = $Sync.PendingJobs[0]
                        $Sync.PendingJobs.RemoveAt(0)
                    }
                } finally { [Threading.Monitor]::Exit($Sync.PendingJobs.SyncRoot) }
                if ($null -eq $job) { [void]$Sem.Release(); break }

                $preppedIdx++
                $rowPath = $job.Path; $mode = $job.Mode; $isInstall = ($mode -eq "Install Disc")
                $zip = Get-Item -LiteralPath $rowPath
                $qLabel = "[$preppedIdx/$Total]"
                $jobIsoDir = Join-Path $TempIsoRoot $zip.BaseName
                $jobOutDir = Join-Path $TempOutRoot $zip.BaseName

                Log "----------------------------------------"
                Log "$qLabel Prepping ($mode): $($zip.Name)"

                # Check if converted GOD / XISO output already exists in Temp
                if (Test-GameOutputReady $jobOutDir $mode) {
                    Log "Found ready output in Temp ($jobOutDir). Skipping extraction and conversion."
                    Set-Row $rowPath "Ready for FTP (Cached)"
                    $Sync.PrepProgress = 100
                    $Sync.PrepText     = "Prep: $qLabel Cached output ready."
                    $PrepQueue.Add(@{
                        Failed = $false; Path = $rowPath; Mode = $mode
                        ZipName = $zip.Name; ZipBaseName = $zip.BaseName
                        OutDir = $jobOutDir; QLabel = $qLabel
                    })
                    continue
                }

                $Sync.PrepActive = $true
                $Sync.PrepSW.Restart()

                # 1. Extract archive (or reuse cached/direct .iso)
                $cachedIsos = if ($zip.Extension -ne ".iso") { @(Get-ReadyIsoFiles $TempIsoRoot $zip.BaseName) } else { @() }
                if ($zip.Extension -eq ".iso") {
                    Set-Row $rowPath "1/5 Ready (.iso)"
                    $Sync.PrepText = "Prep: $qLabel Ready (.iso)"
                    Log "[1/5] Source is already an .iso (skipping 7-Zip)."
                    $isoFiles = @($zip)
                } elseif ($cachedIsos.Count -gt 0) {
                    Set-Row $rowPath "1/5 ISO Ready (Cached)"
                    $Sync.PrepText = "Prep: $qLabel Using cached .iso..."
                    Log "[1/5] Found ready .iso in Temp (skipping 7-Zip)."
                    $isoFiles = $cachedIsos
                } else {
                    $szThreads = if ($Cfg.LowImpactPrep -and $Sync.Uploading) { 1 } else { [int]$Cfg.SevenZipThreads }
                    Set-Row $rowPath "1/5 Extracting..."
                    $Sync.PrepText = "Prep: $qLabel Extracting $($zip.Name)..."
                    Log "[1/5] Extracting $($zip.Name) with 7-Zip ($szThreads thread(s))..."
                    Clear-Dir $jobIsoDir; New-Item -ItemType Directory -Force -Path $jobIsoDir | Out-Null
                    $isoLock = Join-Path $jobIsoDir "_working.tmp"
                    [IO.File]::WriteAllText($isoLock, "")

                    $code = Run-External $Cfg.SevenZipExe "x `"$($zip.FullName)`" `"-o$jobIsoDir`" -y -bsp1 -mmt=$szThreads" $rowPath "1/5 Extracting" "$qLabel Extracting $($zip.Name)" $false
                    if ($code -eq -999) {
                        Set-Row $rowPath "Cancelled"
                        Remove-Item -LiteralPath $jobIsoDir -Recurse -Force -ErrorAction SilentlyContinue
                        [void]$Sem.Release(); return
                    }
                    if ($code -ne 0) {
                        Set-Row $rowPath "Failed (7-Zip)"; Log "ERROR: 7-Zip failed ($code). Skipping."
                        Remove-Item -LiteralPath $jobIsoDir -Recurse -Force -ErrorAction SilentlyContinue
                        $PrepQueue.Add(@{ Failed = $true; Path = $rowPath }); continue
                    }

                    $isoFiles = @(Get-ChildItem -LiteralPath $jobIsoDir -Filter "*.iso" -Recurse)
                    if ($isoFiles.Count -eq 0) {
                        Set-Row $rowPath "Failed (No ISO)"; Log "ERROR: No .iso found. Skipping."
                        Remove-Item -LiteralPath $jobIsoDir -Recurse -Force -ErrorAction SilentlyContinue
                        $PrepQueue.Add(@{ Failed = $true; Path = $rowPath }); continue
                    }
                    Remove-Item -LiteralPath $isoLock -Force -ErrorAction SilentlyContinue
                    [IO.File]::WriteAllText((Join-Path $jobIsoDir "_iso.ok"), "")
                }

                # 2. Convert (Play) or Extract XISO (Install)
                Clear-Dir $jobOutDir; New-Item -ItemType Directory -Force -Path $jobOutDir | Out-Null
                $outLock = Join-Path $jobOutDir "_working.tmp"
                [IO.File]::WriteAllText($outLock, "")
                Set-Row $rowPath $(if ($isInstall) { "2/5 Extracting XISO..." } else { "2/5 Converting..." })

                $step2Failed = $false
                foreach ($iso in $isoFiles) {
                    $godThreads = if ($Cfg.LowImpactPrep -and $Sync.Uploading) { 1 } else { [int]$Cfg.Threads }
                    $exe  = if ($isInstall) { $Cfg.ExtractXisoExe } else { $Cfg.Iso2GodExe }
                    $args = if ($isInstall) { "-s -d `"$jobOutDir`" -x `"$($iso.FullName)`"" } else { "--trim -j $godThreads `"$($iso.FullName)`" `"$jobOutDir`"" }
                    $verb = if ($isInstall) { "Extracting Install Disc" } else { "Converting" }
                    $Sync.PrepText = "Prep: $qLabel $verb $($iso.Name)..."
                    Log $(if ($isInstall) { "[2/5] $verb $($iso.Name)..." } else { "[2/5] $verb $($iso.Name) ($godThreads thread(s))..." })

                    $code = Run-External $exe $args $rowPath $(if ($isInstall) { "2/5 XISO" } else { "2/5 Converting" }) "$qLabel $verb $($iso.Name)" $true
                    if ($code -eq -999) { $step2Failed = $true; Set-Row $rowPath "Cancelled"; break }
                    if ($code -ne 0)    { $step2Failed = $true; Set-Row $rowPath $(if ($isInstall) { "Failed (XISO)" } else { "Failed (ISO2GOD)" }); Log "ERROR: Tool failed ($code)."; break }
                }

                if ($step2Failed) {
                    Remove-Item -LiteralPath $jobOutDir -Recurse -Force -ErrorAction SilentlyContinue
                    if ($Sync.CancelRequested) {
                        if (-not $Sync.KeepTempOnExit -and $zip.Extension -ne ".iso") {
                            Remove-Item -LiteralPath $jobIsoDir -Recurse -Force -ErrorAction SilentlyContinue
                        }
                        [void]$Sem.Release(); return
                    }
                    $PrepQueue.Add(@{ Failed = $true; Path = $rowPath }); continue
                }

                Remove-Item -LiteralPath $outLock -Force -ErrorAction SilentlyContinue
                [IO.File]::WriteAllText((Join-Path $jobOutDir "_out.ok"), "")

                # 3. Delete unzipped ISO(s)
                if ($zip.Extension -ne ".iso") {
                    Set-Row $rowPath "3/5 Deleting ISO..."
                    Log "[3/5] Deleting unzipped ISO(s) (keeping original archive)..."
                    if (Test-Path -LiteralPath $jobIsoDir) { Remove-Item -LiteralPath $jobIsoDir -Recurse -Force -ErrorAction SilentlyContinue }
                    $singleIso = Join-Path $TempIsoRoot "$($zip.BaseName).iso"
                    if (Test-Path -LiteralPath $singleIso) { Remove-Item -LiteralPath $singleIso -Force -ErrorAction SilentlyContinue }
                }

                Set-Row $rowPath "Ready for FTP"
                $Sync.PrepProgress = 100
                $PrepQueue.Add(@{
                    Failed = $false; Path = $rowPath; Mode = $mode
                    ZipName = $zip.Name; ZipBaseName = $zip.BaseName
                    OutDir = $jobOutDir; QLabel = $qLabel
                })
            }
        } catch {
            Log "PREP ERROR: $_"
        } finally {
            $Sync.PrepActive   = $false
            $Sync.PrepSW.Stop()
            $Sync.PrepStyle    = "Blocks"
            $Sync.PrepProgress = 0
            $Sync.PrepText     = if ($Sync.CancelRequested) { "Prep: Cancelled." } else { "Prep: All games prepped." }
            $PrepQueue.CompleteAdding()
        }
    }

    $prepQueue = [Collections.Concurrent.BlockingCollection[hashtable]]::new()
    $sem       = [Threading.SemaphoreSlim]::new((1 + [int]$Cfg.Lookahead), (1 + [int]$Cfg.Lookahead))
    $prepRS    = $prepPS = $prepHandle = $null

    try {
        $rpTrim       = $Cfg.RemoteBasePath.Trim().Trim('/')
        $RemoteBase   = if ($rpTrim) { "/$rpTrim" } else { "" }
        $TempIsoRoot  = Join-Path $Cfg.TempWorkDir "iso"
        $TempOutRoot  = Join-Path $Cfg.TempWorkDir "output"
        $FailedGodDir = Join-Path $Cfg.TempWorkDir "failed_uploads"
        New-Item -ItemType Directory -Force -Path $TempIsoRoot, $TempOutRoot | Out-Null

        $Creds = [Net.NetworkCredential]::new($Cfg.FtpUser, $Cfg.FtpPass)
        Update-Overall 0 $Total
        Log "Pipeline started (Lookahead: $($Cfg.Lookahead) | Low-Impact Prep: $($Cfg.LowImpactPrep) | 7z Threads: $($Cfg.SevenZipThreads) | FTP Threads: $($Cfg.Threads))."

        $prepRS = [runspacefactory]::CreateRunspace(); $prepRS.Open()
        $prepPS = [powershell]::Create(); $prepPS.Runspace = $prepRS
        [void]$prepPS.AddScript($prepScript).AddArgument($Cfg).AddArgument($Total).AddArgument($TempIsoRoot).AddArgument($TempOutRoot).AddArgument($prepQueue).AddArgument($sem).AddArgument($Sync)
        $prepHandle = $prepPS.BeginInvoke()

        $doneCount = 0
        while (-not $prepQueue.IsCompleted) {
            if ($Sync.CancelRequested) { Log "Queue cancelled."; break }
            $item = $null
            if (-not $prepQueue.TryTake([ref]$item, 250)) { continue }

            try {
                if ($item.Failed) {
                    $doneCount++; Update-Overall $doneCount $Total
                    continue
                }
                if ($Sync.CancelRequested) {
                    Set-Row $item.Path "Cancelled"
                    if (-not $Sync.KeepTempOnExit) {
                        Remove-Item -LiteralPath $item.OutDir -Recurse -Force -ErrorAction SilentlyContinue
                    }
                    break
                }

                # 4. Upload via FTP
                $Sync.Uploading = $true
                $Sync.FtpSW.Restart()
                Set-Row $item.Path "4/5 Uploading..."
                $Sync.ProgressStyle = "Blocks"; $Sync.Progress = 0
                $Sync.StatusText = "FTP Upload: $($item.QLabel) Uploading $($item.ZipName) to $($Cfg.XboxIP)..."
                Log "[4/5] Uploading $($item.ZipName) to ftp://$($Cfg.XboxIP)$RemoteBase ..."

                try {
                    if ($item.Mode -eq "Install Disc") {
                        $root = Join-Path $item.OutDir "Content\0000000000000000"
                        if (-not (Test-Path -LiteralPath $root)) {
                            $found = Get-ChildItem -LiteralPath $item.OutDir -Directory -Recurse | Where-Object Name -eq "0000000000000000" | Select-Object -First 1
                            if ($found) { $root = $found.FullName }
                        }
                        if (-not (Test-Path -LiteralPath $root)) { throw "No Content\0000000000000000 folder found in Install Disc." }
                        $titleFolders = @(Get-ChildItem -LiteralPath $root -Directory)
                    } else {
                        $titleFolders = @(Get-ChildItem -LiteralPath $item.OutDir -Directory)
                    }
                    if ($titleFolders.Count -eq 0) { throw "No Title ID folder found to upload." }

                    Ensure-FtpPath $Cfg.XboxIP $RemoteBase $Creds

                    $totBytes = [long]0
                    foreach ($tf in $titleFolders) { Get-ChildItem -LiteralPath $tf.FullName -File -Recurse | ForEach-Object { $totBytes += $_.Length } }
                    $ftpState = @{ TotalBytes = $totBytes; SentBytes = [long]0; StartTime = [datetime]::UtcNow; LastUpdate = [datetime]::MinValue }

                    foreach ($tf in $titleFolders) {
                        Upload-FtpDir $tf.FullName "ftp://$($Cfg.XboxIP)$RemoteBase/$([Uri]::EscapeDataString($tf.Name))" $Creds $item.QLabel $ftpState
                    }

                    # 5. Cleanup
                    if ($Cfg.DeleteLocalGod) {
                        Set-Row $item.Path "5/5 Cleaning up..."
                        $Sync.StatusText = "FTP Upload: $($item.QLabel) Deleting local output files..."
                        Log "[5/5] Deleting local output files..."
                        Remove-Item -LiteralPath $item.OutDir -Recurse -Force
                    }
                    try { Add-Content -LiteralPath $CompletedFile -Value $item.ZipName -Encoding UTF8 } catch { }
                    Set-Row $item.Path "Done" $true; $Sync.Progress = 100
                    $doneCount++; Update-Overall $doneCount $Total
                    Log "SUCCESS: $($item.ZipName) complete ($($Total - $doneCount) left in queue)."
                } catch {
                    if ($Sync.CancelRequested) { Set-Row $item.Path "Cancelled"; Log "Upload cancelled."; break }
                    Set-Row $item.Path "Failed (FTP)"; Log "FTP ERROR on $($item.ZipName): $_"
                    New-Item -ItemType Directory -Force -Path $FailedGodDir | Out-Null
                    $dest = Join-Path $FailedGodDir $item.ZipBaseName
                    if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
                    Move-Item -LiteralPath $item.OutDir -Destination $dest -Force
                    Log "Saved files to $dest for manual retry."
                    $doneCount++; Update-Overall $doneCount $Total
                } finally {
                    $Sync.Uploading = $false
                    $Sync.FtpSW.Stop()
                }
            } finally {
                [void]$sem.Release()
            }
        }

        $Sync.StatusText = if ($Sync.CancelRequested) { "FTP Upload: Cancelled." } else { "FTP Upload: Queue complete!" }
        if (-not $Sync.CancelRequested) { Log "Queue complete! Processed $Total game(s)." }
    } catch {
        Log "FATAL ERROR: $_"; $Sync.StatusText = "FTP Upload: Error occurred."
    } finally {
        if ($prepPS) { try { $prepPS.EndInvoke($prepHandle) } catch { }; $prepPS.Dispose() }
        if ($prepRS) { $prepRS.Close(); $prepRS.Dispose() }
        if ($Sync.CancelRequested -and -not $Sync.KeepTempOnExit) {
            $leftover = $null
            while ($prepQueue.TryTake([ref]$leftover)) {
                if ($leftover.OutDir -and (Test-Path -LiteralPath $leftover.OutDir)) {
                    Remove-Item -LiteralPath $leftover.OutDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
        $prepQueue.Dispose(); $sem.Dispose()
        $Sync.OverallSW.Stop(); $Sync.PrepSW.Stop(); $Sync.FtpSW.Stop()
        $Sync.Uploading = $false; $Sync.PrepActive = $false
        $Sync.ProgressStyle = "Blocks"; $Sync.PrepStyle = "Blocks"; $Sync.Running = $false; $Sync.Paused = $false; $Sync.Finished = $true
    }
}

# ================= TIMER & START/CANCEL =================
$timer = [Windows.Forms.Timer]@{ Interval = 250 }
$timer.Add_Tick({
    $msg = $null; while ($script:Sync.Logs.TryDequeue([ref]$msg)) { Append-Log $msg }
    $upd = $null; while ($script:Sync.QueueUpdates.TryDequeue([ref]$upd)) {
        foreach ($r in $lvQueue.Items) {
            if ([string]$r.Tag -eq $upd.Path) {
                $r.SubItems[3].Text = $upd.Status
                if ($upd.Uncheck) {
                    $script:UpdatingQueueUI = $true
                    $r.Checked = $false
                    $script:UpdatingQueueUI = $false
                }
                break
            }
        }
    }

    $lblOverall.Text          = "$($script:Sync.OverallText) | Elapsed: $(Format-Elapsed $script:Sync.OverallSW)"
    $progressBarOverall.Value = [math]::Max(0, [math]::Min(100, [int]$script:Sync.OverallProgress))

    $lblPrep.Text = "$($script:Sync.PrepText) | Elapsed: $(Format-Elapsed $script:Sync.PrepSW)"
    if ($script:Sync.PrepStyle -eq "Marquee") {
        if ($progressBarPrep.Style -ne "Marquee") { $progressBarPrep.Style = "Marquee"; $progressBarPrep.MarqueeAnimationSpeed = 30 }
    } else {
        if ($progressBarPrep.Style -ne "Blocks") { $progressBarPrep.Style = "Blocks" }
        $progressBarPrep.Value = [math]::Max(0, [math]::Min(100, [int]$script:Sync.PrepProgress))
    }

    $lblStatus.Text = "$($script:Sync.StatusText) | Elapsed: $(Format-Elapsed $script:Sync.FtpSW)"
    if ($script:Sync.ProgressStyle -eq "Marquee") {
        if ($progressBar.Style -ne "Marquee") { $progressBar.Style = "Marquee"; $progressBar.MarqueeAnimationSpeed = 30 }
    } else {
        if ($progressBar.Style -ne "Blocks") { $progressBar.Style = "Blocks" }
        $progressBar.Value = [math]::Max(0, [math]::Min(100, [int]$script:Sync.Progress))
    }

    if ($script:Sync.Finished) {
        $timer.Stop(); $script:Sync.Finished = $false
        $script:Sync.OverallSW.Stop(); $script:Sync.PrepSW.Stop(); $script:Sync.FtpSW.Stop()
        $script:Sync.ProgressStyle = "Blocks"; $progressBar.Style = "Blocks"
        $script:Sync.PrepStyle     = "Blocks"; $progressBarPrep.Style = "Blocks"
        if ($script:WorkerPS) { try { $script:WorkerPS.EndInvoke($script:WorkerHandle) } catch { }; $script:WorkerPS.Dispose(); $script:WorkerPS = $null }
        if ($script:WorkerRunspace) { $script:WorkerRunspace.Close(); $script:WorkerRunspace.Dispose(); $script:WorkerRunspace = $null }
        Set-ControlsEnabled $true
    }
})

$btnStart.Add_Click({
    Save-Config
    $cfg = Get-CurrentConfig
    if ([string]::IsNullOrWhiteSpace($cfg.TempWorkDir)) {
        [Windows.Forms.MessageBox]::Show("Temp Folder cannot be empty.", "Missing Path", "OK", "Error") | Out-Null; return
    }

    $jobs = @(); $needsGod = $false; $needsXiso = $false; $needs7z = $false
    for ($i = 0; $i -lt $lvQueue.Items.Count; $i++) {
        $it = $lvQueue.Items[$i]
        if ($it.Checked) {
            $m = $it.SubItems[2].Text
            if ($m -eq "Install Disc") { $needsXiso = $true } else { $needsGod = $true }
            if ([IO.Path]::GetExtension([string]$it.Tag) -ne ".iso") { $needs7z = $true }
            $jobs += @{ RowIndex = $i; Path = [string]$it.Tag; Mode = $m }
        }
    }
    if ($jobs.Count -eq 0) {
        [Windows.Forms.MessageBox]::Show("No games are checked in the queue.", "Nothing Selected", "OK", "Warning") | Out-Null; return
    }

    $checks = @(@{ N = "Archive Folder"; P = $cfg.ZipFolder })
    if ($needs7z)   { $checks += @{ N = "7z.exe";           P = $cfg.SevenZipExe } }
    if ($needsGod)  { $checks += @{ N = "iso2god-rs.exe";   P = $cfg.Iso2GodExe } }
    if ($needsXiso) { $checks += @{ N = "extract-xiso.exe"; P = $cfg.ExtractXisoExe } }
    foreach ($c in $checks) {
        if (-not (Test-Path -LiteralPath $c.P)) {
            [Windows.Forms.MessageBox]::Show("$($c.N) not found:`n$($c.P)", "Missing Path", "OK", "Error") | Out-Null; return
        }
    }

    $script:Sync.PendingJobs.Clear()
    foreach ($j in $jobs) {
        $lvQueue.Items[$j.RowIndex].SubItems[3].Text = "Queued"
        [void]$script:Sync.PendingJobs.Add(@{ Path = $j.Path; Mode = $j.Mode })
    }
    $txtLog.Clear()
    $progressBarOverall.Value = 0
    $progressBarPrep.Style    = "Blocks"; $progressBarPrep.Value = 0
    $progressBar.Style        = "Blocks"; $progressBar.Value     = 0

    $script:Sync.Running = $true; $script:Sync.Paused = $false; $script:Sync.CancelRequested = $false; $script:Sync.Finished = $false
    $script:Sync.Uploading = $false; $script:Sync.PrepActive = $false; $script:Sync.KeepTempOnExit = $false
    $script:Sync.OverallSW.Restart(); $script:Sync.PrepSW.Reset(); $script:Sync.FtpSW.Reset()
    $script:Sync.OverallProgress = 0; $script:Sync.OverallText = "Overall Batch: 0 / $($jobs.Count) games (0%)"
    $script:Sync.PrepProgress    = 0; $script:Sync.PrepStyle   = "Blocks"; $script:Sync.PrepText   = "Prep: Starting..."
    $script:Sync.Progress        = 0; $script:Sync.ProgressStyle = "Blocks"; $script:Sync.StatusText = "FTP Upload: Waiting for first game..."
    Set-ControlsEnabled $false

    $script:WorkerRunspace = [runspacefactory]::CreateRunspace(); $script:WorkerRunspace.Open()
    $script:WorkerPS = [powershell]::Create(); $script:WorkerPS.Runspace = $script:WorkerRunspace
    [void]$script:WorkerPS.AddScript($workerScript).AddArgument($cfg).AddArgument($jobs.Count).AddArgument($CompletedFile).AddArgument($script:Sync)
    $script:WorkerHandle = $script:WorkerPS.BeginInvoke()
    $timer.Start()
})

$btnCancel.Add_Click({
    if ($script:Sync.Running) {
        $script:Sync.Paused = $false; $script:Sync.CancelRequested = $true
        $btnPause.Enabled = $false; $btnCancel.Enabled = $false
        $lblStatus.Text = "Cancelling..."; Append-Log "Cancel requested. Stopping current operations..."
    }
})

$form.Add_FormClosing({
    param($s, $e)
    $tempDir = $txtTempDir.Text.Trim()
    $hasTemp = Test-HasTempFiles $tempDir

    if ($script:Sync.Running -or $hasTemp) {
        $prompt = if ($script:Sync.Running) {
            "A queue is currently running.`n`nKeep any already extracted ISOs and converted GOD files for next time?`n`nYes = Keep finished temp files & Exit`nNo = Delete temp files & Exit`nCancel = Stay open"
        } else {
            "Un-uploaded extracted ISOs or converted GOD files were found in the Temp Folder.`n`nKeep them for next time?`n`nYes = Keep & Exit`nNo = Delete & Exit`nCancel = Stay open"
        }

        $res = [Windows.Forms.MessageBox]::Show($prompt, "Confirm Exit", "YesNoCancel", "Warning")
        if ($res -eq "Cancel") { $e.Cancel = $true; return }

        $script:Sync.KeepTempOnExit = ($res -eq "Yes")
        if ($script:Sync.Running) {
            $script:Sync.Paused = $false; $script:Sync.CancelRequested = $true
            $timer.Stop()
        }
        if ($res -eq "No" -and $hasTemp) {
            foreach ($sub in @("iso", "output")) {
                $p = Join-Path $tempDir $sub
                if (Test-Path -LiteralPath $p) {
                    Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
    Save-Config
})

Load-Queue
[void]$form.ShowDialog()
