# Run with Windows PowerShell -STA. Uses an isolated temporary JSON store.
$ErrorActionPreference = 'Stop'
$managerPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Server_Manager.ps1'
$managerSource = Get-Content -Raw -Encoding UTF8 $managerPath
$serverDirectory = Split-Path -Parent $managerPath
$managerSource = $managerSource.Replace('$PSScriptRoot', "'$($serverDirectory.Replace("'", "''"))'")
$managerSource = $managerSource.Replace('[DartServerRunner]::HideParentConsole()', '')
$testBody = @'
$form.Opacity = 0
$form.ShowInTaskbar = $false
$env:DB_PATH = Join-Path $env:TEMP ('manager-test-' + [Guid]::NewGuid() + '.json')
$probe = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
$probe.Start()
$port.Text = $probe.LocalEndpoint.Port.ToString()
$probe.Stop()
$mode.SelectedIndex = 1
$form.Show()
function Wait-ManagerState($targetState) {
    $deadline = (Get-Date).AddSeconds(9)
    while ($script:State -ne $targetState -and (Get-Date) -lt $deadline) {
        [Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 30
    }
    if ($script:State -ne $targetState) {
        throw "Expected $targetState, received $script:State. $($script:Logs -join '|')"
    }
}
try {
    Start-Server
    Wait-ManagerState 'running'
    $connection = New-Object Net.Sockets.TcpClient('127.0.0.1', [int]$port.Text)
    $writer = New-Object IO.StreamWriter($connection.GetStream())
    $writer.AutoFlush = $true
    $writer.WriteLine('CMD|test|AUTH_SIGN_IN|{"op":"AUTH_SIGN_IN","email":"missing@example.com","password":"SECRET_MARKER_123"}')
    $deadline = (Get-Date).AddSeconds(5)
    while ($commands.Text -notmatch '1$' -and (Get-Date) -lt $deadline) {
        [Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 30
    }
    if ($commands.Text -notmatch '1$') { throw 'Command count was not updated' }
    if (($script:Logs -join '|').Contains('SECRET_MARKER_123')) { throw 'Password leaked into logs' }
    $writer.Dispose()
    $connection.Dispose()
    Stop-Server
    Wait-ManagerState 'stopped'
    if ($Runner.IsRunning) { throw 'Server remained alive after stopping' }
    Start-Server
    Wait-ManagerState 'running'
    $script:RestartRequested = $true
    Stop-Server
    Wait-ManagerState 'running'
    Stop-Server
    Wait-ManagerState 'stopped'
    $port.Text = '0'
    Start-Server
    Wait-ManagerState 'error'
    Write-Output 'PASS: ready, statistics, secret omission, stop after disconnect, restart, invalid port'
} finally {
    $timer.Stop()
    $Runner.Stop()
    $form.Close()
    if (Test-Path $env:DB_PATH) { Remove-Item -LiteralPath $env:DB_PATH }
}
'@
$managerSource = $managerSource.Replace('[void]$form.ShowDialog()', $testBody)
$temporaryScript = Join-Path $env:TEMP ('manager-smoke-' + [Guid]::NewGuid() + '.ps1')
try {
    [IO.File]::WriteAllText($temporaryScript, $managerSource, (New-Object Text.UTF8Encoding($true)))
    & powershell.exe -NoProfile -STA -File $temporaryScript
    if ($LASTEXITCODE -ne 0) { throw "Manager smoke test failed with exit code $LASTEXITCODE" }
} finally {
    Remove-Item -LiteralPath $temporaryScript -ErrorAction SilentlyContinue
}
