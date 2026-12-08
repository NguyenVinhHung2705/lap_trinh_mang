Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$helperCode = @'
using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

public class DartServerRunner
{
    [DllImport("kernel32.dll")]
    private static extern IntPtr GetConsoleWindow();

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    public static void HideParentConsole()
    {
        try
        {
            var h = GetConsoleWindow();
            if (h != IntPtr.Zero) ShowWindow(h, 0);
        }
        catch { }
    }

    private Process _proc;
    private readonly ConcurrentQueue<string> _queue = new ConcurrentQueue<string>();

    public bool IsRunning
    {
        get { return _proc != null && !_proc.HasExited; }
    }

    public void Start(
        string exePath,
        string workingDir,
        string scriptPath,
        int port,
        string dbMode,
        string dbHost,
        string dbPort,
        string dbName,
        string dbUser,
        string dbPass,
        bool fallbackJson)
    {
        Stop();
        var psi = new ProcessStartInfo
        {
            FileName = exePath,
            Arguments = "run \"" + scriptPath + "\" " + port.ToString(),
            WorkingDirectory = workingDir,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8
        };

        psi.EnvironmentVariables["DB_MODE"] = dbMode;
        psi.EnvironmentVariables["DB_HOST"] = dbHost;
        psi.EnvironmentVariables["DB_PORT"] = dbPort;
        psi.EnvironmentVariables["DB_NAME"] = dbName;
        psi.EnvironmentVariables["DB_USER"] = dbUser;
        psi.EnvironmentVariables["DB_PASS"] = dbPass;
        psi.EnvironmentVariables["DB_SSL"] = "disable";
        psi.EnvironmentVariables["DB_FALLBACK_JSON"] = fallbackJson ? "true" : "false";

        _proc = new Process { StartInfo = psi, EnableRaisingEvents = true };
        _proc.OutputDataReceived += (s, e) => { if (!string.IsNullOrEmpty(e.Data)) _queue.Enqueue(e.Data); };
        _proc.ErrorDataReceived += (s, e) => { if (!string.IsNullOrEmpty(e.Data)) _queue.Enqueue("[STDERR] " + e.Data); };
        _proc.Exited += (s, e) => _queue.Enqueue("[MANAGER] Tien trinh Dart Server da dung (ExitCode=" + _proc.ExitCode + ").");

        _proc.Start();
        _proc.BeginOutputReadLine();
        _proc.BeginErrorReadLine();
    }

    public string[] DrainLogs()
    {
        var list = new System.Collections.Generic.List<string>();
        string line;
        while (_queue.TryDequeue(out line))
        {
            list.Add(line);
        }
        return list.ToArray();
    }

    public void Stop()
    {
        try
        {
            if (_proc != null)
            {
                if (!_proc.HasExited)
                {
                    _proc.Kill();
                    _proc.WaitForExit(1500);
                }
                _proc.Dispose();
                _proc = null;
            }
        }
        catch { }
    }
}
'@

if (-not ("DartServerRunner" -as [type])) {
    Add-Type -TypeDefinition $helperCode -Language CSharp
}

[DartServerRunner]::HideParentConsole()

function Resolve-DartExecutable {
    $candidates = @(
        "C:\flutter\bin\cache\dart-sdk\bin\dart.exe",
        (Join-Path $env:LOCALAPPDATA "flutter\bin\cache\dart-sdk\bin\dart.exe")
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path $c)) { return $c }
    }
    $cmd = Get-Command dart.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $bat = Get-Command dart.bat -ErrorAction SilentlyContinue
    if ($bat) {
        $sdkExe = Join-Path (Split-Path -Parent $bat.Source) "cache\dart-sdk\bin\dart.exe"
        if (Test-Path $sdkExe) { return $sdkExe }
        return $bat.Source
    }
    return "C:\flutter\bin\cache\dart-sdk\bin\dart.exe"
}

function Get-LanIpv4Summary {
    $ips = @()
    try {
        foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($nic.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up -and
                $nic.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) {
                foreach ($ua in $nic.GetIPProperties().UnicastAddresses) {
                    if ($ua.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
                        $ip = $ua.Address.ToString()
                        if (-not $ip.StartsWith("169.254.")) { $ips += $ip }
                    }
                }
            }
        }
    } catch {}
    if ($ips.Count -eq 0) { return "127.0.0.1" }
    return ($ips -join " | ")
}

$RepoRoot = Split-Path -Parent $PSScriptRoot
$ServerScript = Join-Path $PSScriptRoot "bin\server.dart"
$SqlFile = Join-Path $PSScriptRoot "sql\init_full_postgres.sql"
$LogsDir = Join-Path $PSScriptRoot "logs"
$DartExe = Resolve-DartExecutable

$Runner = New-Object DartServerRunner
$AllLogs = New-Object System.Collections.Generic.List[string]
$script:ConnectedClients = 0
$script:TotalPackets = 0

$BgDark    = [System.Drawing.Color]::FromArgb(15, 23, 42)
$BgPanel   = [System.Drawing.Color]::FromArgb(30, 41, 59)
$BgConsole = [System.Drawing.Color]::FromArgb(2, 6, 23)
$Emerald   = [System.Drawing.Color]::FromArgb(22, 163, 106)
$Danger    = [System.Drawing.Color]::FromArgb(220, 38, 38)
$SlateText = [System.Drawing.Color]::FromArgb(226, 232, 240)
$MutedText = [System.Drawing.Color]::FromArgb(148, 163, 184)

[System.Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object System.Windows.Forms.Form
$form.Text = "Smart Food Life - TCP Socket Server Manager"
$form.Size = New-Object System.Drawing.Size(1020, 720)
$form.MinimumSize = New-Object System.Drawing.Size(880, 580)
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
$form.BackColor = $BgDark
$form.ForeColor = $SlateText
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)

# Top Panel (TCP Controls + PostgreSQL Config)
$topPanel = New-Object System.Windows.Forms.Panel
$topPanel.Dock = [System.Windows.Forms.DockStyle]::Top
$topPanel.Height = 148
$topPanel.BackColor = $BgPanel
$form.Controls.Add($topPanel)

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text = "Smart Food Life  •  TCP Socket Server Manager (PostgreSQL + Dart Socket)"
$lblTitle.Font = New-Object System.Drawing.Font("Segoe UI", 12.5, [System.Drawing.FontStyle]::Bold)
$lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(52, 211, 153)
$lblTitle.Location = New-Object System.Drawing.Point(16, 10)
$lblTitle.AutoSize = $true
$topPanel.Controls.Add($lblTitle)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = "  ● ĐÃ TẮT (STOPPED)  "
$lblStatus.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$lblStatus.BackColor = [System.Drawing.Color]::FromArgb(120, 53, 15)
$lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(252, 211, 77)
$lblStatus.Location = New-Object System.Drawing.Point(820, 12)
$lblStatus.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$lblStatus.AutoSize = $true
$lblStatus.Padding = New-Object System.Windows.Forms.Padding(6, 4, 6, 4)
$topPanel.Controls.Add($lblStatus)

# Row 2: Socket Port + Start/Stop + Open SQL
$lblPort = New-Object System.Windows.Forms.Label
$lblPort.Text = "TCP Port:"
$lblPort.ForeColor = $MutedText
$lblPort.Location = New-Object System.Drawing.Point(16, 46)
$lblPort.AutoSize = $true
$topPanel.Controls.Add($lblPort)

$txtPort = New-Object System.Windows.Forms.TextBox
$txtPort.Text = "9000"
$txtPort.Location = New-Object System.Drawing.Point(80, 43)
$txtPort.Size = New-Object System.Drawing.Size(60, 25)
$txtPort.BackColor = $BgDark
$txtPort.ForeColor = [System.Drawing.Color]::White
$txtPort.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$topPanel.Controls.Add($txtPort)

$btnStart = New-Object System.Windows.Forms.Button
$btnStart.Text = "▶ Bật Server"
$btnStart.Location = New-Object System.Drawing.Point(150, 41)
$btnStart.Size = New-Object System.Drawing.Size(118, 29)
$btnStart.BackColor = $Emerald
$btnStart.ForeColor = [System.Drawing.Color]::White
$btnStart.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnStart.FlatAppearance.BorderSize = 0
$btnStart.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$topPanel.Controls.Add($btnStart)

$btnStop = New-Object System.Windows.Forms.Button
$btnStop.Text = "■ Tắt Server"
$btnStop.Location = New-Object System.Drawing.Point(276, 41)
$btnStop.Size = New-Object System.Drawing.Size(114, 29)
$btnStop.BackColor = $Danger
$btnStop.ForeColor = [System.Drawing.Color]::White
$btnStop.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnStop.FlatAppearance.BorderSize = 0
$btnStop.Enabled = $false
$btnStop.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$topPanel.Controls.Add($btnStop)

$btnSql = New-Object System.Windows.Forms.Button
$btnSql.Text = "Mở file SQL"
$btnSql.Location = New-Object System.Drawing.Point(870, 41)
$btnSql.Size = New-Object System.Drawing.Size(120, 29)
$btnSql.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$btnSql.BackColor = [System.Drawing.Color]::FromArgb(51, 65, 85)
$btnSql.ForeColor = $SlateText
$btnSql.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnSql.FlatAppearance.BorderSize = 0
$topPanel.Controls.Add($btnSql)

# Row 3: PostgreSQL Config Bar
$lblDbMode = New-Object System.Windows.Forms.Label
$lblDbMode.Text = "CSDL:"
$lblDbMode.ForeColor = $MutedText
$lblDbMode.Location = New-Object System.Drawing.Point(16, 84)
$lblDbMode.AutoSize = $true
$topPanel.Controls.Add($lblDbMode)

$cmbDbMode = New-Object System.Windows.Forms.ComboBox
$cmbDbMode.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
$cmbDbMode.Location = New-Object System.Drawing.Point(58, 80)
$cmbDbMode.Size = New-Object System.Drawing.Size(165, 25)
$cmbDbMode.BackColor = $BgDark
$cmbDbMode.ForeColor = [System.Drawing.Color]::White
[void]$cmbDbMode.Items.AddRange(@("PostgreSQL (TCP 5432)", "JSON Offline (Dự phòng)"))
$cmbDbMode.SelectedIndex = 0
$topPanel.Controls.Add($cmbDbMode)

$lblPgHost = New-Object System.Windows.Forms.Label
$lblPgHost.Text = "PG Host:"
$lblPgHost.ForeColor = $MutedText
$lblPgHost.Location = New-Object System.Drawing.Point(234, 84)
$lblPgHost.AutoSize = $true
$topPanel.Controls.Add($lblPgHost)

$txtPgHost = New-Object System.Windows.Forms.TextBox
$txtPgHost.Text = "127.0.0.1"
$txtPgHost.Location = New-Object System.Drawing.Point(292, 81)
$txtPgHost.Size = New-Object System.Drawing.Size(105, 25)
$txtPgHost.BackColor = $BgDark
$txtPgHost.ForeColor = [System.Drawing.Color]::White
$txtPgHost.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$topPanel.Controls.Add($txtPgHost)

$lblPgPort = New-Object System.Windows.Forms.Label
$lblPgPort.Text = "Port:"
$lblPgPort.ForeColor = $MutedText
$lblPgPort.Location = New-Object System.Drawing.Point(406, 84)
$lblPgPort.AutoSize = $true
$topPanel.Controls.Add($lblPgPort)

$txtPgPort = New-Object System.Windows.Forms.TextBox
$txtPgPort.Text = "5432"
$txtPgPort.Location = New-Object System.Drawing.Point(442, 81)
$txtPgPort.Size = New-Object System.Drawing.Size(48, 25)
$txtPgPort.BackColor = $BgDark
$txtPgPort.ForeColor = [System.Drawing.Color]::White
$txtPgPort.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$topPanel.Controls.Add($txtPgPort)

$lblPgDb = New-Object System.Windows.Forms.Label
$lblPgDb.Text = "DB:"
$lblPgDb.ForeColor = $MutedText
$lblPgDb.Location = New-Object System.Drawing.Point(500, 84)
$lblPgDb.AutoSize = $true
$topPanel.Controls.Add($lblPgDb)

$txtPgDb = New-Object System.Windows.Forms.TextBox
$txtPgDb.Text = "smart_food_life"
$txtPgDb.Location = New-Object System.Drawing.Point(528, 81)
$txtPgDb.Size = New-Object System.Drawing.Size(115, 25)
$txtPgDb.BackColor = $BgDark
$txtPgDb.ForeColor = [System.Drawing.Color]::White
$txtPgDb.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$topPanel.Controls.Add($txtPgDb)

$lblPgUser = New-Object System.Windows.Forms.Label
$lblPgUser.Text = "User:"
$lblPgUser.ForeColor = $MutedText
$lblPgUser.Location = New-Object System.Drawing.Point(652, 84)
$lblPgUser.AutoSize = $true
$topPanel.Controls.Add($lblPgUser)

$txtPgUser = New-Object System.Windows.Forms.TextBox
$txtPgUser.Text = "postgres"
$txtPgUser.Location = New-Object System.Drawing.Point(690, 81)
$txtPgUser.Size = New-Object System.Drawing.Size(80, 25)
$txtPgUser.BackColor = $BgDark
$txtPgUser.ForeColor = [System.Drawing.Color]::White
$txtPgUser.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$topPanel.Controls.Add($txtPgUser)

$lblPgPass = New-Object System.Windows.Forms.Label
$lblPgPass.Text = "Pass:"
$lblPgPass.ForeColor = $MutedText
$lblPgPass.Location = New-Object System.Drawing.Point(778, 84)
$lblPgPass.AutoSize = $true
$topPanel.Controls.Add($lblPgPass)

$txtPgPass = New-Object System.Windows.Forms.TextBox
$txtPgPass.Text = "123456"
$txtPgPass.Location = New-Object System.Drawing.Point(816, 81)
$txtPgPass.Size = New-Object System.Drawing.Size(84, 25)
$txtPgPass.BackColor = $BgDark
$txtPgPass.ForeColor = [System.Drawing.Color]::White
$txtPgPass.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$topPanel.Controls.Add($txtPgPass)

# Row 4: Network Summary
$lanSummary = Get-LanIpv4Summary
$lblNetInfo = New-Object System.Windows.Forms.Label
$lblNetInfo.Text = "IP LAN: $lanSummary   |   Emulator: 10.0.2.2:9000   |   Client đang nối: 0   |   Gói tin: 0"
$lblNetInfo.ForeColor = [System.Drawing.Color]::FromArgb(125, 211, 252)
$lblNetInfo.Location = New-Object System.Drawing.Point(16, 118)
$lblNetInfo.AutoSize = $true
$topPanel.Controls.Add($lblNetInfo)

# Filter / Export Toolbar
$toolPanel = New-Object System.Windows.Forms.Panel
$toolPanel.Dock = [System.Windows.Forms.DockStyle]::Top
$toolPanel.Height = 46
$toolPanel.BackColor = $BgDark
$form.Controls.Add($toolPanel)
$toolPanel.BringToFront()

$lblFilter = New-Object System.Windows.Forms.Label
$lblFilter.Text = "Lọc log:"
$lblFilter.ForeColor = $MutedText
$lblFilter.Location = New-Object System.Drawing.Point(16, 14)
$lblFilter.AutoSize = $true
$toolPanel.Controls.Add($lblFilter)

$cmbFilter = New-Object System.Windows.Forms.ComboBox
$cmbFilter.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
$cmbFilter.Location = New-Object System.Drawing.Point(72, 10)
$cmbFilter.Size = New-Object System.Drawing.Size(175, 26)
$cmbFilter.BackColor = $BgPanel
$cmbFilter.ForeColor = [System.Drawing.Color]::White
[void]$cmbFilter.Items.AddRange(@("Tất cả log", "Chỉ gói tin CMD / RES", "Kết nối Client Socket", "Chỉ Lỗi (ERR)"))
$cmbFilter.SelectedIndex = 0
$toolPanel.Controls.Add($cmbFilter)

$lblSearch = New-Object System.Windows.Forms.Label
$lblSearch.Text = "Tìm:"
$lblSearch.ForeColor = $MutedText
$lblSearch.Location = New-Object System.Drawing.Point(260, 14)
$lblSearch.AutoSize = $true
$toolPanel.Controls.Add($lblSearch)

$txtSearch = New-Object System.Windows.Forms.TextBox
$txtSearch.Location = New-Object System.Drawing.Point(296, 11)
$txtSearch.Size = New-Object System.Drawing.Size(220, 25)
$txtSearch.BackColor = $BgPanel
$txtSearch.ForeColor = [System.Drawing.Color]::White
$txtSearch.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$toolPanel.Controls.Add($txtSearch)

$btnClear = New-Object System.Windows.Forms.Button
$btnClear.Text = "Xóa log"
$btnClear.Location = New-Object System.Drawing.Point(662, 9)
$btnClear.Size = New-Object System.Drawing.Size(90, 28)
$btnClear.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$btnClear.BackColor = $BgPanel
$btnClear.ForeColor = $SlateText
$btnClear.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnClear.FlatAppearance.BorderSize = 1
$toolPanel.Controls.Add($btnClear)

$btnCopy = New-Object System.Windows.Forms.Button
$btnCopy.Text = "Copy Log"
$btnCopy.Location = New-Object System.Drawing.Point(760, 9)
$btnCopy.Size = New-Object System.Drawing.Size(96, 28)
$btnCopy.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$btnCopy.BackColor = $BgPanel
$btnCopy.ForeColor = [System.Drawing.Color]::FromArgb(56, 189, 248)
$btnCopy.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnCopy.FlatAppearance.BorderSize = 1
$toolPanel.Controls.Add($btnCopy)

$btnExport = New-Object System.Windows.Forms.Button
$btnExport.Text = "Xuất File Log (.txt)"
$btnExport.Location = New-Object System.Drawing.Point(864, 9)
$btnExport.Size = New-Object System.Drawing.Size(130, 28)
$btnExport.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$btnExport.BackColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
$btnExport.ForeColor = [System.Drawing.Color]::White
$btnExport.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnExport.FlatAppearance.BorderSize = 0
$btnExport.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$toolPanel.Controls.Add($btnExport)

# Console Log RichTextBox
$rtbLog = New-Object System.Windows.Forms.RichTextBox
$rtbLog.Dock = [System.Windows.Forms.DockStyle]::Fill
$rtbLog.BackColor = $BgConsole
$rtbLog.ForeColor = $SlateText
$rtbLog.Font = New-Object System.Drawing.Font("Consolas", 10)
$rtbLog.ReadOnly = $true
$rtbLog.WordWrap = $false
$rtbLog.BorderStyle = [System.Windows.Forms.BorderStyle]::None
$form.Controls.Add($rtbLog)
$rtbLog.BringToFront()

function Get-LogLineColor([string]$line) {
    if ($line -match "ERR|LOI|STDERR|ERROR|KHONG HOP LE") { return [System.Drawing.Color]::FromArgb(248, 113, 113) }
    if ($line -match "GOI TIN NHAN|CMD\||SUB\|") { return [System.Drawing.Color]::FromArgb(56, 189, 248) }
    if ($line -match "\[SERVER XU LY\]") { return [System.Drawing.Color]::FromArgb(251, 191, 36) }
    if ($line -match "TRA KET QUA|RES\|.*\|OK|BROADCAST") { return [System.Drawing.Color]::FromArgb(74, 222, 128) }
    if ($line -match "\[SERVER\]") { return [System.Drawing.Color]::FromArgb(192, 132, 252) }
    return $SlateText
}

function Test-LineMatchesFilter([string]$line) {
    $mode = $cmbFilter.SelectedIndex
    if ($mode -eq 1 -and -not ($line -match "GOI TIN NHAN|TRA KET QUA|CMD\||RES\|")) { return $false }
    if ($mode -eq 2 -and -not ($line -match "Tiep nhan ket noi|dong ket noi|KHOI DONG|BROADCAST")) { return $false }
    if ($mode -eq 3 -and -not ($line -match "ERR|LOI|STDERR|ERROR")) { return $false }

    $q = $txtSearch.Text.Trim()
    if ($q.Length -gt 0 -and $line.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
        return $false
    }
    return $true
}

function Append-ColoredLine([string]$line) {
    if (-not (Test-LineMatchesFilter $line)) { return }
    $rtbLog.SelectionStart = $rtbLog.TextLength
    $rtbLog.SelectionLength = 0
    $rtbLog.SelectionColor = Get-LogLineColor $line
    $rtbLog.AppendText($line + [Environment]::NewLine)
    $rtbLog.SelectionStart = $rtbLog.TextLength
    $rtbLog.ScrollToCaret()
}

function Rebuild-ConsoleView {
    $rtbLog.Clear()
    foreach ($line in $AllLogs) {
        if (Test-LineMatchesFilter $line) {
            $rtbLog.SelectionStart = $rtbLog.TextLength
            $rtbLog.SelectionLength = 0
            $rtbLog.SelectionColor = Get-LogLineColor $line
            $rtbLog.AppendText($line + [Environment]::NewLine)
        }
    }
    $rtbLog.SelectionStart = $rtbLog.TextLength
    $rtbLog.ScrollToCaret()
}

function Update-NetStats([string]$line) {
    if ($line -match "Tong Client:\s*(\d+)") { $script:ConnectedClients = [int]$Matches[1] }
    elseif ($line -match "Con lai:\s*(\d+)") { $script:ConnectedClients = [int]$Matches[1] }
    if ($line -match "GOI TIN NHAN \(#(\d+)\)") { $script:TotalPackets = [int]$Matches[1] }

    $p = $txtPort.Text.Trim()
    $lblNetInfo.Text = "IP LAN: $lanSummary   |   Emulator: 10.0.2.2:$p   |   Client đang nối: $($script:ConnectedClients)   |   Gói tin: $($script:TotalPackets)"
}

function Sync-RunningUiState([bool]$isRunning) {
    $btnStart.Enabled = -not $isRunning
    $btnStop.Enabled = $isRunning
    $txtPort.Enabled = -not $isRunning
    $cmbDbMode.Enabled = -not $isRunning
    if ($isRunning) {
        $p = $txtPort.Text.Trim()
        $lblStatus.Text = "  ● ĐANG CHẠY (:$p)  "
        $lblStatus.BackColor = [System.Drawing.Color]::FromArgb(6, 78, 59)
        $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(110, 231, 183)
    } else {
        $lblStatus.Text = "  ● ĐÃ TẮT (STOPPED)  "
        $lblStatus.BackColor = [System.Drawing.Color]::FromArgb(120, 53, 15)
        $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(252, 211, 77)
        $script:ConnectedClients = 0
        Update-NetStats ""
    }
}

$btnStart.Add_Click({
    $port = 9000
    if (-not [int]::TryParse($txtPort.Text.Trim(), [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
        [System.Windows.Forms.MessageBox]::Show("Port phải nằm trong khoảng 1..65535.", "Port không hợp lệ", "OK", "Warning") | Out-Null
        return
    }
    if (-not (Test-Path $DartExe)) {
        [System.Windows.Forms.MessageBox]::Show("Không tìm thấy Dart SDK tại: $DartExe", "Thiếu Dart SDK", "OK", "Error") | Out-Null
        return
    }
    $script:TotalPackets = 0
    $script:ConnectedClients = 0
    $mode = if ($cmbDbMode.SelectedIndex -eq 0) { "postgres" } else { "json" }
    $Runner.Start(
        $DartExe,
        $RepoRoot,
        $ServerScript,
        $port,
        $mode,
        $txtPgHost.Text.Trim(),
        $txtPgPort.Text.Trim(),
        $txtPgDb.Text.Trim(),
        $txtPgUser.Text.Trim(),
        $txtPgPass.Text,
        $false
    )
    Sync-RunningUiState $true
})

$btnStop.Add_Click({
    $Runner.Stop()
    $stopLine = "[$(Get-Date -Format 'HH:mm:ss.fff')] [MANAGER] Người dùng đã tắt Dart TCP Server."
    $AllLogs.Add($stopLine)
    Append-ColoredLine $stopLine
    Sync-RunningUiState $false
})

$btnClear.Add_Click({
    $AllLogs.Clear()
    $rtbLog.Clear()
})

$btnCopy.Add_Click({
    if ($rtbLog.TextLength -gt 0) {
        [System.Windows.Forms.Clipboard]::SetText($rtbLog.Text)
        [System.Windows.Forms.MessageBox]::Show("Đã sao chép toàn bộ log đang hiển thị vào Clipboard.", "Thành công", "OK", "Information") | Out-Null
    }
})

$btnExport.Add_Click({
    if (-not (Test-Path $LogsDir)) { New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.InitialDirectory = $LogsDir
    $dlg.Filter = "Log files (*.log;*.txt)|*.log;*.txt|All files (*.*)|*.*"
    $dlg.FileName = "tcp_server_log_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt"
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $content = ($AllLogs -join [Environment]::NewLine)
        [System.IO.File]::WriteAllText($dlg.FileName, $content, (New-Object System.Text.UTF8Encoding($true)))
        [System.Windows.Forms.MessageBox]::Show("Đã xuất $($AllLogs.Count) dòng log ra file:`n$($dlg.FileName)", "Xuất Log thành công", "OK", "Information") | Out-Null
    }
})

$btnSql.Add_Click({
    if (Test-Path $SqlFile) {
        Start-Process notepad.exe "`"$SqlFile`""
    }
})

$cmbFilter.Add_SelectedIndexChanged({ Rebuild-ConsoleView })
$txtSearch.Add_TextChanged({ Rebuild-ConsoleView })

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 150
$timer.Add_Tick({
    $lines = $Runner.DrainLogs()
    if ($lines.Length -gt 0) {
        foreach ($line in $lines) {
            $AllLogs.Add($line)
            if ($AllLogs.Count -gt 3000) { $AllLogs.RemoveAt(0) }
            Update-NetStats $line
            Append-ColoredLine $line
        }
    }
    if (-not $Runner.IsRunning -and $btnStop.Enabled) {
        Sync-RunningUiState $false
    }
})
$timer.Start()

$form.Add_Shown({
    $form.TopMost = $true
    $form.Activate()
    $form.TopMost = $false
})

$form.Add_FormClosing({
    $timer.Stop()
    $Runner.Stop()
})

$initMsg = "[$(Get-Date -Format 'HH:mm:ss.fff')] [MANAGER] Sẵn sàng. Chọn PostgreSQL (Port 5432) hoặc JSON Offline rồi bấm '▶ Bật Server'."
$AllLogs.Add($initMsg)
Append-ColoredLine $initMsg

[void]$form.ShowDialog()
