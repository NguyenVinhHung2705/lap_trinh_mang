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

    public int ExitCode { get { return _proc != null && _proc.HasExited ? _proc.ExitCode : -1; } }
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
            Arguments = "run \"" + scriptPath + "\" " + port.ToString() + " --managed",
            WorkingDirectory = workingDir,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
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
        _proc.OutputDataReceived += (s, e) => { if (!string.IsNullOrEmpty(e.Data)) { _queue.Enqueue(e.Data); while (_queue.Count > 3000) { string old; _queue.TryDequeue(out old); } } };
        _proc.ErrorDataReceived += (s, e) => { if (!string.IsNullOrEmpty(e.Data)) { _queue.Enqueue("[STDERR] " + e.Data); while (_queue.Count > 3000) { string old; _queue.TryDequeue(out old); } } };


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

    public void RequestStop() { if (IsRunning) { _proc.StandardInput.WriteLine("shutdown"); _proc.StandardInput.Flush(); _proc.StandardInput.Close(); } }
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
$script:Logs = New-Object 'System.Collections.Generic.List[string]'
$script:State = 'stopped'
$script:RestartRequested = $false
$script:Closing = $false
$script:Started = $null
$script:StopAt = $null
$script:Dirty = $false
$Bg = [Drawing.ColorTranslator]::FromHtml('#101820')
$Panel = [Drawing.ColorTranslator]::FromHtml('#1B2833')
$Foreground = [Drawing.ColorTranslator]::FromHtml('#E5EDEF')
$Green = [Drawing.ColorTranslator]::FromHtml('#16A36A')
[Windows.Forms.Application]::EnableVisualStyles()
$form = New-Object Windows.Forms.Form
$form.Text = 'Smart Food Life — Server Manager'
$form.Size = New-Object Drawing.Size(1180,820)
$form.MinimumSize = New-Object Drawing.Size(940,700)
$form.StartPosition = 'CenterScreen'
$form.BackColor = $Bg
$form.ForeColor = $Foreground
$form.Font = New-Object Drawing.Font('Segoe UI',10)
$form.AutoScaleMode = 'Dpi'
$root = New-Object Windows.Forms.TableLayoutPanel
$root.Dock = 'Fill'
$root.Padding = New-Object Windows.Forms.Padding(24)
$root.ColumnCount = 1
$root.RowCount = 7
foreach ($height in @(68,64,155,48,48,36)) { [void]$root.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height))) }
[void]$root.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
$form.Controls.Add($root)
function Flow($row) {
    $flow = New-Object Windows.Forms.FlowLayoutPanel
    $flow.Dock = 'Fill'
    $flow.WrapContents = $false
    $root.Controls.Add($flow,0,$row)
    return $flow
}
function Label($parent,$text,$width=180) {
    $control = New-Object Windows.Forms.Label
    $control.Text = $text
    $control.Size = New-Object Drawing.Size($width,36)
    $control.TextAlign = 'MiddleLeft'
    $parent.Controls.Add($control)
    return $control
}
function Button($parent,$text,$width=120) {
    $control = New-Object Windows.Forms.Button
    $control.Text = $text
    $control.Size = New-Object Drawing.Size($width,34)
    $control.FlatStyle = 'Flat'
    $control.FlatAppearance.BorderSize = 0
    $control.BackColor = $Panel
    $control.ForeColor = $Foreground
    $control.Cursor = 'Hand'
    $parent.Controls.Add($control)
    return $control
}
function Input($parent,$value,$width=120) {
    $control = New-Object Windows.Forms.TextBox
    $control.Text = $value
    $control.Width = $width
    $control.BackColor = $Bg
    $control.ForeColor = $Foreground
    $control.BorderStyle = 'FixedSingle'
    $parent.Controls.Add($control)
    return $control
}
$header = Flow 0
$title = Label $header 'Smart Food Life' 250
$title.Font = New-Object Drawing.Font('Segoe UI',20,[Drawing.FontStyle]::Bold)
$status = Label $header 'Đã dừng' 190
$start = Button $header 'Bật server'
$start.BackColor = $Green
$stop = Button $header 'Dừng' 90
$restart = Button $header 'Khởi động lại' 130
$stats = Flow 1
$uptime = Label $stats 'Thời gian chạy   —' 280
$clients = Label $stats 'Client kết nối   0' 250
$commands = Label $stats 'Lệnh đã xử lý   0' 280
foreach ($card in @($uptime,$clients,$commands)) {
    $card.BackColor = $Panel
    $card.Height = 48
    $card.Padding = New-Object Windows.Forms.Padding(12,0,0,0)
    $card.Font = New-Object Drawing.Font('Segoe UI',11)
}
$config = New-Object Windows.Forms.FlowLayoutPanel
$config.Dock = 'Fill'
$config.BackColor = $Panel
$config.Padding = New-Object Windows.Forms.Padding(12)
$config.WrapContents = $true
$root.Controls.Add($config,0,2)
[void](Label $config 'Cổng TCP' 85)
$port = Input $config '9000' 65
[void](Label $config 'Kho dữ liệu' 100)
$mode = New-Object Windows.Forms.ComboBox
$mode.DropDownStyle = 'DropDownList'
$mode.Width = 175
[void]$mode.Items.AddRange(@('PostgreSQL','JSON Offline'))
$mode.SelectedIndex = 0
$config.Controls.Add($mode)
$sql = Button $config 'Mở SQL' 100
$config.SetFlowBreak($sql,$true)
[void](Label $config 'PG Host' 85)
$pgHost = Input $config '127.0.0.1' 140
[void](Label $config 'Cổng' 50)
$pgPort = Input $config '5432' 65
[void](Label $config 'Database' 85)
$pgDb = Input $config 'smart_food_life' 170
$config.SetFlowBreak($pgDb,$true)
[void](Label $config 'Tài khoản' 85)
$pgUser = Input $config 'postgres' 140
[void](Label $config 'Mật khẩu' 90)
$pgPass = Input $config '123456' 170
$pgPass.UseSystemPasswordChar = $true
$show = New-Object Windows.Forms.CheckBox
$show.Text = 'Hiện mật khẩu'
$show.Width = 150
$config.Controls.Add($show)
$network = Flow 3
$address = New-Object Windows.Forms.ComboBox
$address.DropDownStyle = 'DropDownList'
$address.Width = 440
$network.Controls.Add($address)
$copyAddress = Button $network 'Sao chép IP' 120
$refresh = Button $network 'Làm mới IP' 120
$notice = Label $network '' 300
$toolbar = Flow 4
$filter = New-Object Windows.Forms.ComboBox
$filter.DropDownStyle = 'DropDownList'
$filter.Width = 145
[void]$filter.Items.AddRange(@('Tất cả','Gói tin','Kết nối','Lỗi'))
$filter.SelectedIndex = 0
foreach ($combo in @($mode,$address,$filter)) {
    $combo.FlatStyle = 'Flat'
    $combo.BackColor = $Panel
    $combo.ForeColor = $Foreground
}
$toolbar.Controls.Add($filter)
$search = Input $toolbar '' 180
$search.AccessibleName = 'Tìm nhật ký'
$tip = New-Object Windows.Forms.ToolTip
$tip.SetToolTip($search,'Tìm trong nhật ký')
$auto = New-Object Windows.Forms.CheckBox
$auto.Text = 'Tự cuộn'
$auto.Checked = $true
$auto.Width = 95
$toolbar.Controls.Add($auto)
$clear = Button $toolbar 'Xóa' 65
$copy = Button $toolbar 'Sao chép' 95
$export = Button $toolbar 'Xuất đang lọc' 125
$exportAll = Button $toolbar 'Xuất tất cả' 115
$log = New-Object Windows.Forms.RichTextBox
$log.Dock = 'Fill'
$log.ReadOnly = $true
$log.WordWrap = $false
$log.BackColor = [Drawing.ColorTranslator]::FromHtml('#0B1118')
$log.ForeColor = $Foreground
$log.BorderStyle = 'None'
$log.Font = New-Object Drawing.Font('Consolas',10)
$root.Controls.Add($log,0,6)
function Refresh-Addresses {
    $address.Items.Clear()
    [void]$address.Items.Add("127.0.0.1:$($port.Text) — Localhost")
    [void]$address.Items.Add("10.0.2.2:$($port.Text) — Android Emulator")
    foreach ($ip in ((Get-LanIpv4Summary) -split ' \| ')) { [void]$address.Items.Add("${ip}:$($port.Text) — LAN") }
    $address.SelectedIndex = 0
}
function Set-State($value) {
    $script:State = $value
    $status.Text = @{stopped='Đã dừng';starting='Đang khởi động';running='Đang chạy';stopping='Đang dừng';error='Lỗi'}[$value]
    $status.ForeColor = if ($value -eq 'running') { $Green } elseif ($value -eq 'error') { [Drawing.Color]::Salmon } else { $Foreground }
    $idle = $value -in @('stopped','error')
    $start.Enabled = $idle
    $stop.Enabled = $value -eq 'running'
    $restart.Enabled = $value -eq 'running'
    $config.Enabled = $idle
    foreach ($field in @($pgHost,$pgPort,$pgDb,$pgUser,$pgPass,$show)) { $field.Enabled = $mode.SelectedIndex -eq 0 }
}
function Add-Log($line) {
    $script:Logs.Add($line)
    while ($script:Logs.Count -gt 3000) { $script:Logs.RemoveAt(0) }
    $script:Dirty = $true
}
function Render-Logs {
    $position = $log.SelectionStart
    $rows = @($script:Logs | Where-Object {
        $matchesKind = switch ($filter.SelectedIndex) { 1 { $_ -match 'GOI TIN|TRA KET QUA|BROADCAST' } 2 { $_ -match 'Client|Socket|KHOI DONG' } 3 { $_ -match 'ERR|LOI|ERROR|Exception' } default { $true } }
        $matchesKind -and ($_.IndexOf($search.Text,[StringComparison]::OrdinalIgnoreCase) -ge 0)
    })
    $log.Text = $rows -join [Environment]::NewLine
    $log.SelectionStart = if ($auto.Checked) { $log.TextLength } else { [Math]::Min($position,$log.TextLength) }
    $log.ScrollToCaret()
    $script:Dirty = $false
}
function Start-Server {
    try {
        $tcpPort = 0
        if (-not [int]::TryParse($port.Text,[ref]$tcpPort) -or $tcpPort -lt 1 -or $tcpPort -gt 65535) { throw 'Cổng TCP phải từ 1 đến 65535.' }
        $dbPort = 0
        if ($mode.SelectedIndex -eq 0 -and (-not [int]::TryParse($pgPort.Text,[ref]$dbPort) -or $dbPort -lt 1 -or $dbPort -gt 65535 -or -not $pgHost.Text.Trim() -or -not $pgDb.Text.Trim() -or -not $pgUser.Text.Trim())) { throw 'Kiểm tra host, cổng, database và tài khoản PostgreSQL.' }
        if (-not (Test-Path $DartExe) -or -not (Test-Path $ServerScript)) { throw 'Không tìm thấy Dart SDK hoặc file server.' }
        if ([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners().Port -contains $tcpPort) { throw "Cổng $tcpPort đang được sử dụng." }
        $dbMode = if ($mode.SelectedIndex -eq 0) { 'postgres' } else { 'json' }
        $Runner.Start($DartExe,$RepoRoot,$ServerScript,$tcpPort,$dbMode,$pgHost.Text.Trim(),$pgPort.Text.Trim(),$pgDb.Text.Trim(),$pgUser.Text.Trim(),$pgPass.Text,$false)
        $script:Started = $null
        $clients.Text = 'Client kết nối   0'
        $commands.Text = 'Lệnh đã xử lý   0'
        $notice.Text = ''
        Refresh-Addresses
        Set-State 'starting'
    } catch { $notice.Text = $_.Exception.Message; Add-Log "[ERROR] $($_.Exception.Message)"; Set-State 'error' }
}
function Stop-Server {
    try { $Runner.RequestStop(); $script:StopAt = Get-Date; Set-State 'stopping' }
    catch { $notice.Text = $_.Exception.Message }
}
$start.Add_Click({ Start-Server })
$stop.Add_Click({ Stop-Server })
$restart.Add_Click({ $script:RestartRequested = $true; Stop-Server })
$show.Add_CheckedChanged({ $pgPass.UseSystemPasswordChar = -not $show.Checked })
$mode.Add_SelectedIndexChanged({ Set-State $script:State })
$refresh.Add_Click({ Refresh-Addresses })
$port.Add_TextChanged({ Refresh-Addresses })
$copyAddress.Add_Click({ if ($address.SelectedItem) { [Windows.Forms.Clipboard]::SetText(($address.SelectedItem -split ' — ')[0]); $notice.Text = 'Đã sao chép địa chỉ' } })
$sql.Add_Click({ if (Test-Path $SqlFile) { Start-Process notepad.exe -ArgumentList ('"'+$SqlFile+'"') } })
$filter.Add_SelectedIndexChanged({ Render-Logs })
$search.Add_TextChanged({ $script:Dirty = $true })
$clear.Add_Click({ $script:Logs.Clear(); Render-Logs })
$copy.Add_Click({ if ($log.TextLength) { [Windows.Forms.Clipboard]::SetText($log.Text); $notice.Text = 'Đã sao chép nhật ký' } })
function Export-Logs($all) {
    $dialog = New-Object Windows.Forms.SaveFileDialog
    $dialog.Filter = 'Nhật ký UTF-8 (*.txt)|*.txt'
    $dialog.FileName = 'tcp_server_'+(Get-Date -Format 'yyyyMMdd_HHmmss')+'.txt'
    try {
        if ($dialog.ShowDialog() -eq 'OK') {
            $content = if ($all) { $script:Logs -join [Environment]::NewLine } else { $log.Text }
            [IO.File]::WriteAllText($dialog.FileName,$content,(New-Object Text.UTF8Encoding($true)))
            $notice.Text = 'Đã xuất nhật ký'
        }
    } catch { $notice.Text = $_.Exception.Message } finally { $dialog.Dispose() }
}
$export.Add_Click({ Export-Logs $false })
$exportAll.Add_Click({ Export-Logs $true })
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 250
$timer.Add_Tick({
    foreach ($line in $Runner.DrainLogs()) {
        if ($line.StartsWith('@manager ')) {
            try {
                $event = $line.Substring(9) | ConvertFrom-Json
                $clients.Text = "Client kết nối   $($event.clients)"
                $commands.Text = "Lệnh đã xử lý   $($event.commands)"
                if ($event.type -eq 'ready' -and $script:State -eq 'starting') { $script:Started = Get-Date; Set-State 'running' }
            } catch { Add-Log '[ERROR] Sự kiện quản lý không hợp lệ' }
        } else { Add-Log $line }
    }
    if ($script:Started -and $Runner.IsRunning) { $uptime.Text = 'Thời gian chạy   '+((Get-Date)-$script:Started).ToString('hh\:mm\:ss') }
    if (-not $Runner.IsRunning -and $script:State -in @('starting','running','stopping')) {
        $stoppedByUser = $script:State -eq 'stopping'
        if ($stoppedByUser) { Set-State 'stopped' } else { Set-State 'error'; $notice.Text = 'Server đã thoát. Xem nhật ký lỗi.' }
        $clients.Text = 'Client kết nối   0'
        if ($script:Closing) { $form.Close() }
        elseif ($script:RestartRequested) { $script:RestartRequested = $false; Start-Server }
    }
    if ($script:State -eq 'stopping' -and ((Get-Date)-$script:StopAt).TotalSeconds -gt 10) {
        $timer.Stop()
        try {
            $answer = [Windows.Forms.MessageBox]::Show($form,'Server đang chờ tác vụ hoàn tất. Buộc dừng có thể gián đoạn tác vụ. Buộc dừng ngay? Chọn No để tiếp tục đợi.','Đang dừng server','YesNo','Warning')
            if ($answer -eq 'Yes') { $Runner.Stop() }
        } finally {
            $script:StopAt = Get-Date
            if (-not $form.IsDisposed) { $timer.Start() }
        }
    }
    if ($script:Dirty -and $auto.Checked) { Render-Logs }
    elseif ($script:Dirty -and ($search.Focused -or $filter.Focused -or -not $Runner.IsRunning)) { Render-Logs }
})
$form.Add_FormClosing({
    param($sender,$e)
    if ($Runner.IsRunning) {
        $e.Cancel = $true
        if (-not $script:Closing -and [Windows.Forms.MessageBox]::Show('Dừng server và thoát?','Đóng Server Manager','OKCancel','Question') -eq 'OK') {
            $script:Closing = $true
            $script:RestartRequested = $false
            Stop-Server
        }
    }
})
$form.Add_FormClosed({ $timer.Stop(); $Runner.Stop() })
Refresh-Addresses
Set-State 'stopped'
Add-Log '[MANAGER] Sẵn sàng. Chọn kho dữ liệu và bật server.'
Render-Logs
$timer.Start()
[void]$form.ShowDialog()
$timer.Dispose()
$form.Dispose()
