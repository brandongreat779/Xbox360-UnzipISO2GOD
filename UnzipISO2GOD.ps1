Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$ScriptDir     = if ($PSScriptRoot) { $PSScriptRoot } else { [AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\') }
$ConfigFile    = Join-Path $ScriptDir "Xbox360UnzipISO2GOD-Config.json"
$CompletedFile = Join-Path $ScriptDir "Xbox360UnzipISO2GOD-Completed.txt"

$Defaults = @{
    ZipFolder = "D:\Xbox360_Zips"; TempWorkDir = "D:\Xbox360_Temp"
    Iso2GodExe = "C:\Tools\iso2god-rs.exe"; ExtractXisoExe = "C:\Tools\extract-xiso.exe"
    SevenZipExe = "C:\Program Files\7-Zip\7z.exe"; XboxIP = "192.168.1.50"
    FtpUser = "xboxftp"; FtpPass = "xboxftp"; RemoteBasePath = "/Hdd1/Content/0000000000000000"
    Threads = 4; DeleteLocalGod = $true
}

if (Test-Path -LiteralPath $ConfigFile) {
    try {
        $loaded = Get-Content -LiteralPath $ConfigFile -Raw | ConvertFrom-Json
        foreach ($k in @($Defaults.Keys)) { if ($null -ne $loaded.$k) { $Defaults[$k] = $loaded.$k } }
    } catch { }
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
$form.Text          = "Xbox360UnzipISO2GOD"
$form.Size          = [Drawing.Size]::new(790, 835)
$form.MinimumSize   = [Drawing.Size]::new(790, 835)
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
$txtTempDir,     $btnTempBrowse = Add-PathRow $grpPaths "Temp Folder:"             $Defaults.TempWorkDir    49  $true  $false
$txtIso2God,     $btnIsoBrowse  = Add-PathRow $grpPaths "iso2god rs.exe location:" $Defaults.Iso2GodExe     77  $false $false
$txtExtractXiso, $btnXisoBrowse = Add-PathRow $grpPaths "extract-xiso.exe:"        $Defaults.ExtractXisoExe 105 $false $false
$txt7z,          $btn7zBrowse   = Add-PathRow $grpPaths "7z.exe:"                  $Defaults.SevenZipExe    133 $false $false

# Group 2: FTP & Options
$grpFtp = Add-Ctrl $form ([Windows.Forms.GroupBox]@{ Text = "Xbox 360 FTP & Options" }) 12 184 750 86
Add-Label $grpFtp "Xbox IP:"  12  24 60 | Out-Null; $txtXboxIP  = Add-TextBox $grpFtp $Defaults.XboxIP  75  21 130
Add-Label $grpFtp "FTP User:" 220 24 65 | Out-Null; $txtFtpUser = Add-TextBox $grpFtp $Defaults.FtpUser 288 21 100
Add-Label $grpFtp "FTP Pass:" 402 24 65 | Out-Null; $txtFtpPass = Add-TextBox $grpFtp $Defaults.FtpPass 470 21 100 $true
Add-Label $grpFtp "Threads:"  585 24 58 | Out-Null

$numThreads = Add-Ctrl $grpFtp ([Windows.Forms.NumericUpDown]@{ Minimum = 1; Maximum = 32 }) 658 21 80 23
$numThreads.Value = [math]::Max(1, [math]::Min(32, [int]$Defaults.Threads))

Add-Label $grpFtp "Remote Path:" 12 54 85 | Out-Null
$txtRemotePath = Add-TextBox $grpFtp $Defaults.RemoteBasePath 100 51 295

$chkDeleteGod = Add-Ctrl $grpFtp ([Windows.Forms.CheckBox]@{
    Text = "Delete local output files after upload"; Checked = [bool]$Defaults.DeleteLocalGod
}) 408 52 235 22
$btnTestFtp = Add-Button $grpFtp "Test FTP" 658 50 80

# Group 3: Queue
$grpQueue = Add-Ctrl $form ([Windows.Forms.GroupBox]@{ Text = "Queue (Checked items will run in order)" }) 12 276 750 224
$lvQueue  = Add-Ctrl $grpQueue ([Windows.Forms.ListView]@{
    View = "Details"; CheckBoxes = $true; FullRowSelect = $true; GridLines = $true; HideSelection = $false
}) 12 22 726 152
$lvQueue.Columns.Add("#", 48) | Out-Null
$lvQueue.Columns.Add("Game (.zip / .7z / .rar / .iso)", 385) | Out-Null
$lvQueue.Columns.Add("Mode", 100) | Out-Null
$lvQueue.Columns.Add("Status", 165) | Out-Null

$btnRefresh    = Add-Button $grpQueue "Refresh"       12  182 60  28
$btnSelectAll  = Add-Button $grpQueue "All"           76  182 36  28
$btnSelectNone = Add-Button $grpQueue "None"          116 182 44  28
$btnMoveUp     = Add-Button $grpQueue "Up"            164 182 36  28
$btnMoveDown   = Add-Button $grpQueue "Down"          204 182 46  28
$btnToggleMode = Add-Button $grpQueue "Toggle Mode"   254 182 105 28
$btnResetHist  = Add-Button $grpQueue "Reset History" 365 182 95  28
$btnStart      = Add-Button $grpQueue "Start Queue"   512 182 110 28
$btnCancel     = Add-Button $grpQueue "Cancel"        628 182 110 28
$btnCancel.Enabled = $false

# Section 4: Progress & Log
$boldFont           = [Drawing.Font]::new("Segoe UI", 9, [Drawing.FontStyle]::Bold)
$lblOverall         = Add-Label $form "Overall Batch: 0 / 0 games (0%)" 14 508 746; $lblOverall.Font = $boldFont
$progressBarOverall = Add-Ctrl $form ([Windows.Forms.ProgressBar]@{ Minimum = 0; Maximum = 100 }) 12 530 750 18
$lblStatus          = Add-Label $form "Ready." 14 554 746; $lblStatus.Font = $boldFont
$progressBar        = Add-Ctrl $form ([Windows.Forms.ProgressBar]@{ Minimum = 0; Maximum = 100 }) 12 576 750 22

$txtLog = Add-Ctrl $form ([Windows.Forms.TextBox]@{
    Multiline = $true; ReadOnly = $true; ScrollBars = "Vertical"
    BackColor = [Drawing.Color]::FromArgb(24, 24, 24)
    ForeColor = [Drawing.Color]::FromArgb(225, 225, 225)
    Font      = [Drawing.Font]::new("Consolas", 9)
}) 12 606 750 178

# Resize Anchors
$aTLR  = [Windows.Forms.AnchorStyles]"Top, Left, Right"
$aTR   = [Windows.Forms.AnchorStyles]"Top, Right"
$aTBLR = [Windows.Forms.AnchorStyles]"Top, Bottom, Left, Right"

@($grpPaths, $grpFtp, $grpQueue, $txtZipFolder, $txtTempDir, $txtIso2God, $txtExtractXiso,
  $txt7z, $txtRemotePath, $lvQueue, $lblOverall, $progressBarOverall, $lblStatus, $progressBar) | ForEach-Object { $_.Anchor = $aTLR }
@($btnInfo, $btnZipBrowse, $btnTempBrowse, $btnIsoBrowse, $btnXisoBrowse, $btn7zBrowse,
  $chkDeleteGod, $btnTestFtp, $btnStart, $btnCancel) | ForEach-Object { $_.Anchor = $aTR }
$txtLog.Anchor = $aTBLR

# ================= UI LOGIC =================
function Get-CurrentConfig {
    @{
        ZipFolder      = $txtZipFolder.Text.Trim();   TempWorkDir    = $txtTempDir.Text.Trim()
        Iso2GodExe     = $txtIso2God.Text.Trim();     ExtractXisoExe = $txtExtractXiso.Text.Trim()
        SevenZipExe    = $txt7z.Text.Trim();          XboxIP         = $txtXboxIP.Text.Trim()
        FtpUser        = $txtFtpUser.Text;            FtpPass        = $txtFtpPass.Text
        RemoteBasePath = $txtRemotePath.Text.Trim();  Threads        = [int]$numThreads.Value
        DeleteLocalGod = $chkDeleteGod.Checked
    }
}
function Save-Config { try { Get-CurrentConfig | ConvertTo-Json | Set-Content -LiteralPath $ConfigFile -Encoding UTF8 } catch { } }
function Append-Log($m) { $txtLog.AppendText("[$(Get-Date -Format 'HH:mm:ss')] $m`r`n") }

function Load-Queue {
    $lvQueue.Items.Clear()
    $folder = $txtZipFolder.Text.Trim()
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

    $pending = 0
    for ($i = 0; $i -lt $zips.Count; $i++) {
        $done = $completed.Contains($zips[$i].Name)
        $mode = if ($zips[$i].Name -match '(?i)install') { "Install Disc" } else { "Play (GOD)" }
        $item = [Windows.Forms.ListViewItem]::new(($i + 1).ToString())
        $item.SubItems.AddRange(@($zips[$i].Name, $mode, $(if ($done) { "Already Uploaded" } else { "Pending" })))
        $item.Checked = -not $done
        $item.Tag     = $zips[$i].FullName
        if (-not $done) { $pending++ }
        $lvQueue.Items.Add($item) | Out-Null
    }
    $lblStatus.Text = "Loaded $($zips.Count) game(s) ($pending pending, $($zips.Count - $pending) already uploaded)."
}

function Move-QueueItem($delta) {
    if ($lvQueue.SelectedIndices.Count -eq 0) { return }
    $idx = $lvQueue.SelectedIndices[0]
    $new = $idx + $delta
    if ($new -lt 0 -or $new -ge $lvQueue.Items.Count) { return }
    $item = $lvQueue.Items[$idx]
    $lvQueue.Items.RemoveAt($idx)
    $lvQueue.Items.Insert($new, $item)
    $item.Selected = $true; $item.EnsureVisible()
    for ($i = 0; $i -lt $lvQueue.Items.Count; $i++) { $lvQueue.Items[$i].Text = ($i + 1).ToString() }
}

function Set-ControlsEnabled($on) {
    @($txtZipFolder, $btnZipBrowse, $txtTempDir, $btnTempBrowse, $txtIso2God, $btnIsoBrowse,
      $txtExtractXiso, $btnXisoBrowse, $txt7z, $btn7zBrowse, $txtXboxIP, $txtFtpUser, $txtFtpPass,
      $numThreads, $txtRemotePath, $chkDeleteGod, $btnTestFtp, $btnRefresh, $btnSelectAll,
      $btnSelectNone, $btnMoveUp, $btnMoveDown, $btnToggleMode, $btnResetHist, $btnStart, $lvQueue) | ForEach-Object { $_.Enabled = $on }
    $btnCancel.Enabled = -not $on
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
    foreach ($i in $lvQueue.SelectedItems) {
        $i.SubItems[2].Text = if ($i.SubItems[2].Text -eq "Play (GOD)") { "Install Disc" } else { "Play (GOD)" }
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
        Text = "Xbox360UnzipISO2GOD - Information"; Size = [Drawing.Size]::new(450, 340)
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
    $uri = "ftp://$($txtXboxIP.Text.Trim())/$($txtRemotePath.Text.Trim().Trim('/'))/"
    $lblStatus.Text = "Testing FTP connection to $uri ..."; $form.Refresh()
    $resp = $null
    try {
        $req = [Net.FtpWebRequest]::Create($uri)
        $req.Credentials = [Net.NetworkCredential]::new($txtFtpUser.Text, $txtFtpPass.Text)
        $req.Method = [Net.WebRequestMethods+Ftp]::ListDirectory; $req.UsePassive = $true; $req.KeepAlive = $false; $req.Timeout = 5000
        $resp = $req.GetResponse()
        $lblStatus.Text = "FTP test succeeded."; Append-Log "FTP Test OK: $uri"
        [Windows.Forms.MessageBox]::Show("Successfully connected to:`n$uri", "FTP Test Passed", "OK", "Information") | Out-Null
    } catch {
        $lblStatus.Text = "FTP test failed."; Append-Log "FTP Test FAILED ($uri): $($_.Exception.Message)"
        [Windows.Forms.MessageBox]::Show("Could not connect to:`n$uri`n`nError: $($_.Exception.Message)", "FTP Test Failed", "OK", "Error") | Out-Null
    } finally { if ($resp) { $resp.Close() } }
})

# ================= BACKGROUND WORKER =================
$script:Sync = [hashtable]::Synchronized(@{
    Running = $false; CancelRequested = $false; Finished = $false
    StatusText = "Ready."; Progress = 0; ProgressStyle = "Blocks"
    OverallText = "Overall Batch: 0 / 0 games (0%)"; OverallProgress = 0
    Logs = [Collections.Concurrent.ConcurrentQueue[string]]::new()
    QueueUpdates = [Collections.Concurrent.ConcurrentQueue[hashtable]]::new()
})
$script:WorkerRunspace = $script:WorkerPS = $script:WorkerHandle = $null

$workerScript = {
    param($Cfg, $Jobs, $CompletedFile, $Sync)

    function Log($m) { $Sync.Logs.Enqueue($m) }
    function Set-Row($idx, $st, $uncheck = $false) { $Sync.QueueUpdates.Enqueue(@{ RowIndex = $idx; Status = $st; Uncheck = $uncheck }) }
    function Clear-Dir($p) { if (Test-Path -LiteralPath $p) { Get-ChildItem -LiteralPath $p -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue } }
    function Update-Overall($done, $tot) {
        $pct = if ($tot -gt 0) { [int][math]::Min(100, ($done / $tot) * 100) } else { 100 }
        $Sync.OverallProgress = $pct; $Sync.OverallText = "Overall Batch: $done / $tot games ($pct%)"
    }

    function Run-External($Exe, $ArgsStr, $Prefix = "", $Marquee = $false) {
        $psi = [Diagnostics.ProcessStartInfo]@{
            FileName = $Exe; Arguments = $ArgsStr; UseShellExecute = $false; CreateNoWindow = $true
            RedirectStandardOutput = $true; RedirectStandardError = $true
        }
        $proc = $null
        try {
            $Sync.ProgressStyle = if ($Marquee) { "Marquee" } else { "Blocks" }
            if (-not $Marquee) { $Sync.Progress = 0 }
            $proc = [Diagnostics.Process]::Start($psi)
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
                        $Sync.ProgressStyle = "Blocks"; $Sync.Progress = [math]::Min(100, $pct)
                        if ($Prefix) { $Sync.StatusText = "$Prefix ($pct%)" }
                        $last = [datetime]::UtcNow
                    }
                    $rdTask = $proc.StandardOutput.ReadAsync($buf, 0, $buf.Length)
                }
            }
            $proc.WaitForExit()
            $err = $errTask.Result.Trim(); $out = $outBuf.ToString().Trim()
            if ($err) { Log "  [STDERR] $err" } elseif ($proc.ExitCode -ne 0 -and $out) { Log "  [STDOUT] $out" }
            return $proc.ExitCode
        } finally {
            $Sync.ProgressStyle = "Blocks"
            if ($proc) { $proc.Dispose() }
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

            Log "  Uploading: $($item.Name)"
            $req = [Net.FtpWebRequest]::Create($uri)
            $req.Credentials = $Creds; $req.Method = [Net.WebRequestMethods+Ftp]::UploadFile
            $req.UseBinary = $true; $req.UsePassive = $true; $req.KeepAlive = $false
            $req.Timeout = 600000; $req.ReadWriteTimeout = 600000

            $fs = $ftp = $resp = $null
            try {
                $fs  = [IO.File]::OpenRead($item.FullName)
                $ftp = $req.GetRequestStream()
                $buf = [byte[]]::new(65536)
                while (($read = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
                    if ($Sync.CancelRequested) { throw "Cancelled by user." }
                    $ftp.Write($buf, 0, $read)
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
                        $Sync.StatusText = "$QLabel Uploading ($([math]::Round($sent/1MB,1)) / $([math]::Round($tot/1MB,1)) MB - $pct%$spd) [$($item.Name)]"
                        $State.LastUpdate = $now
                    }
                }
                $ftp.Close(); $ftp = $null
                $resp = $req.GetResponse()
            } finally {
                if ($ftp)  { $ftp.Dispose() }
                if ($fs)   { $fs.Dispose() }
                if ($resp) { $resp.Close() }
            }
        }
    }

    try {
        $RemoteBase   = "/" + $Cfg.RemoteBasePath.Trim('/')
        $TempIsoDir   = Join-Path $Cfg.TempWorkDir "iso"
        $TempOutDir   = Join-Path $Cfg.TempWorkDir "output"
        $FailedGodDir = Join-Path $Cfg.TempWorkDir "failed_uploads"
        New-Item -ItemType Directory -Force -Path $TempIsoDir, $TempOutDir | Out-Null

        $Creds = [Net.NetworkCredential]::new($Cfg.FtpUser, $Cfg.FtpPass)
        $Total = $Jobs.Count
        Update-Overall 0 $Total

        for ($i = 0; $i -lt $Total; $i++) {
            if ($Sync.CancelRequested) { Log "Queue cancelled."; break }

            $job = $Jobs[$i]; $rowIdx = $job.RowIndex; $mode = $job.Mode; $isInstall = ($mode -eq "Install Disc")
            $zip = Get-Item -LiteralPath $job.Path
            $cur = $i + 1; $rem = $Total - $cur; $qLabel = "[$cur/$Total]"
            $Sync.Progress = 0

            Log "----------------------------------------"
            Log "$qLabel Processing ($mode): $($zip.Name) ($rem remaining after this)"

            # 1. Extract archive (or use .iso directly)
            if ($zip.Extension -eq ".iso") {
                Set-Row $rowIdx "1/5 Ready (.iso)"
                Log "[1/5] Source is already an .iso (skipping 7-Zip)."
                $isoFiles = @($zip)
            } else {
                Set-Row $rowIdx "1/5 Extracting..."
                $Sync.StatusText = "$qLabel Extracting $($zip.Name)..."
                Log "[1/5] Extracting archive with 7-Zip..."
                Clear-Dir $TempIsoDir

                $code = Run-External $Cfg.SevenZipExe "x `"$($zip.FullName)`" `"-o$TempIsoDir`" -y -bsp1" "$qLabel Extracting $($zip.Name)" $false
                if ($code -eq -999) { Set-Row $rowIdx "Cancelled"; Clear-Dir $TempIsoDir; Log "Extraction cancelled."; break }
                if ($code -ne 0)    { Set-Row $rowIdx "Failed (7-Zip)"; Log "ERROR: 7-Zip failed ($code). Skipping."; Clear-Dir $TempIsoDir; Update-Overall $cur $Total; continue }

                $isoFiles = @(Get-ChildItem -LiteralPath $TempIsoDir -Filter "*.iso" -Recurse)
                if ($isoFiles.Count -eq 0) { Set-Row $rowIdx "Failed (No ISO)"; Log "ERROR: No .iso found. Skipping."; Clear-Dir $TempIsoDir; Update-Overall $cur $Total; continue }
            }

            # 2. Convert (Play) or Extract XISO (Install)
            $jobOutDir = Join-Path $TempOutDir $zip.BaseName
            Clear-Dir $jobOutDir; New-Item -ItemType Directory -Force -Path $jobOutDir | Out-Null
            Set-Row $rowIdx $(if ($isInstall) { "2/5 Extracting XISO..." } else { "2/5 Converting..." })

            $step2Failed = $false
            foreach ($iso in $isoFiles) {
                $exe    = if ($isInstall) { $Cfg.ExtractXisoExe } else { $Cfg.Iso2GodExe }
                $args   = if ($isInstall) { "-s -d `"$jobOutDir`" -x `"$($iso.FullName)`"" } else { "--trim -j $($Cfg.Threads) `"$($iso.FullName)`" `"$jobOutDir`"" }
                $verb   = if ($isInstall) { "Extracting Install Disc" } else { "Converting" }
                $Sync.StatusText = "$qLabel $verb $($iso.Name)..."
                Log "[2/5] $verb $($iso.Name)..."

                $code = Run-External $exe $args "$qLabel $verb $($iso.Name)" $true
                if ($code -eq -999) { $step2Failed = $true; Set-Row $rowIdx "Cancelled"; Log "Cancelled."; break }
                if ($code -ne 0)    { $step2Failed = $true; Set-Row $rowIdx $(if ($isInstall) { "Failed (XISO)" } else { "Failed (ISO2GOD)" }); Log "ERROR: Tool failed ($code)."; break }
            }

            # 3. Delete unzipped ISO(s) (original .iso files are untouched)
            if ($zip.Extension -ne ".iso") {
                Set-Row $rowIdx "3/5 Deleting ISO..."
                $Sync.StatusText = "$qLabel Deleting unzipped ISO(s)..."
                Log "[3/5] Deleting unzipped ISO(s) (keeping original archive)..."
                Clear-Dir $TempIsoDir
            }

            if ($step2Failed) {
                Remove-Item -LiteralPath $jobOutDir -Recurse -Force -ErrorAction SilentlyContinue
                if ($Sync.CancelRequested) { break } else { Update-Overall $cur $Total; continue }
            }

            # 4. Upload via FTP
            Set-Row $rowIdx "4/5 Uploading..."
            $Sync.ProgressStyle = "Blocks"; $Sync.Progress = 0
            $Sync.StatusText = "$qLabel Uploading to $($Cfg.XboxIP)..."
            Log "[4/5] Uploading to ftp://$($Cfg.XboxIP)$RemoteBase ..."
            try {
                if ($isInstall) {
                    $root = Join-Path $jobOutDir "Content\0000000000000000"
                    if (-not (Test-Path -LiteralPath $root)) {
                        $found = Get-ChildItem -LiteralPath $jobOutDir -Directory -Recurse | Where-Object Name -eq "0000000000000000" | Select-Object -First 1
                        if ($found) { $root = $found.FullName }
                    }
                    if (-not (Test-Path -LiteralPath $root)) { throw "No Content\0000000000000000 folder found in Install Disc." }
                    $titleFolders = @(Get-ChildItem -LiteralPath $root -Directory)
                } else {
                    $titleFolders = @(Get-ChildItem -LiteralPath $jobOutDir -Directory)
                }
                if ($titleFolders.Count -eq 0) { throw "No Title ID folder found to upload." }

                $totBytes = [long]0
                foreach ($tf in $titleFolders) { Get-ChildItem -LiteralPath $tf.FullName -File -Recurse | ForEach-Object { $totBytes += $_.Length } }
                $ftpState = @{ TotalBytes = $totBytes; SentBytes = [long]0; StartTime = [datetime]::UtcNow; LastUpdate = [datetime]::MinValue }

                foreach ($tf in $titleFolders) {
                    Upload-FtpDir $tf.FullName "ftp://$($Cfg.XboxIP)$RemoteBase/$($tf.Name)" $Creds $qLabel $ftpState
                }

                # 5. Cleanup
                if ($Cfg.DeleteLocalGod) {
                    Set-Row $rowIdx "5/5 Cleaning up..."
                    $Sync.StatusText = "$qLabel Deleting local output files..."
                    Log "[5/5] Deleting local output files..."
                    Remove-Item -LiteralPath $jobOutDir -Recurse -Force
                }
                try { Add-Content -LiteralPath $CompletedFile -Value $zip.Name -Encoding UTF8 } catch { }
                Set-Row $rowIdx "Done" $true; $Sync.Progress = 100
                Log "SUCCESS: $($zip.Name) complete ($rem left in queue)."
            } catch {
                if ($Sync.CancelRequested) { Set-Row $rowIdx "Cancelled"; Log "Upload cancelled."; break }
                Set-Row $rowIdx "Failed (FTP)"; Log "FTP ERROR on $($zip.Name): $_"
                New-Item -ItemType Directory -Force -Path $FailedGodDir | Out-Null
                $dest = Join-Path $FailedGodDir $zip.BaseName
                if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
                Move-Item -LiteralPath $jobOutDir -Destination $dest -Force
                Log "Saved files to $dest for manual retry."
            }
            Update-Overall $cur $Total
        }
        $Sync.StatusText = if ($Sync.CancelRequested) { "Cancelled." } else { "Queue complete!" }
        if (-not $Sync.CancelRequested) { Log "Queue complete! Processed $Total game(s)." }
    } catch {
        Log "FATAL ERROR: $_"; $Sync.StatusText = "Error occurred."
    } finally {
        $Sync.ProgressStyle = "Blocks"; $Sync.Running = $false; $Sync.Finished = $true
    }
}

# ================= TIMER & START/CANCEL =================
$timer = [Windows.Forms.Timer]@{ Interval = 250 }
$timer.Add_Tick({
    $msg = $null; while ($script:Sync.Logs.TryDequeue([ref]$msg)) { Append-Log $msg }
    $upd = $null; while ($script:Sync.QueueUpdates.TryDequeue([ref]$upd)) {
        if ($upd.RowIndex -lt $lvQueue.Items.Count) {
            $r = $lvQueue.Items[$upd.RowIndex]; $r.SubItems[3].Text = $upd.Status
            if ($upd.Uncheck) { $r.Checked = $false }; $r.EnsureVisible()
        }
    }

    $lblOverall.Text          = $script:Sync.OverallText
    $progressBarOverall.Value = [math]::Max(0, [math]::Min(100, [int]$script:Sync.OverallProgress))
    $lblStatus.Text           = $script:Sync.StatusText

    if ($script:Sync.ProgressStyle -eq "Marquee") {
        if ($progressBar.Style -ne "Marquee") { $progressBar.Style = "Marquee"; $progressBar.MarqueeAnimationSpeed = 30 }
    } else {
        if ($progressBar.Style -ne "Blocks") { $progressBar.Style = "Blocks" }
        $progressBar.Value = [math]::Max(0, [math]::Min(100, [int]$script:Sync.Progress))
    }

    if ($script:Sync.Finished) {
        $timer.Stop(); $script:Sync.Finished = $false; $script:Sync.ProgressStyle = "Blocks"; $progressBar.Style = "Blocks"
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

    foreach ($j in $jobs) { $lvQueue.Items[$j.RowIndex].SubItems[3].Text = "Queued" }
    $txtLog.Clear(); $progressBarOverall.Value = 0; $progressBar.Style = "Blocks"; $progressBar.Value = 0

    $script:Sync.Running = $true; $script:Sync.CancelRequested = $false; $script:Sync.Finished = $false
    $script:Sync.OverallProgress = 0; $script:Sync.OverallText = "Overall Batch: 0 / $($jobs.Count) games (0%)"
    $script:Sync.StatusText = "Starting queue ($($jobs.Count) game(s))..."; $script:Sync.Progress = 0; $script:Sync.ProgressStyle = "Blocks"
    Set-ControlsEnabled $false

    $script:WorkerRunspace = [runspacefactory]::CreateRunspace(); $script:WorkerRunspace.Open()
    $script:WorkerPS = [powershell]::Create(); $script:WorkerPS.Runspace = $script:WorkerRunspace
    [void]$script:WorkerPS.AddScript($workerScript).AddArgument($cfg).AddArgument($jobs).AddArgument($CompletedFile).AddArgument($script:Sync)
    $script:WorkerHandle = $script:WorkerPS.BeginInvoke()
    $timer.Start()
})

$btnCancel.Add_Click({
    if ($script:Sync.Running) {
        $script:Sync.CancelRequested = $true; $btnCancel.Enabled = $false
        $lblStatus.Text = "Cancelling..."; Append-Log "Cancel requested. Stopping current operation..."
    }
})

$form.Add_FormClosing({
    param($s, $e)
    if ($script:Sync.Running) {
        if ([Windows.Forms.MessageBox]::Show("A queue is currently running. Cancel it and exit?", "Confirm Exit", "YesNo", "Warning") -eq "No") {
            $e.Cancel = $true; return
        }
        $script:Sync.CancelRequested = $true
    }
    Save-Config
})

Load-Queue
[void]$form.ShowDialog()
