<#
.SYNOPSIS
    _listen_klog.ps1 - reliable listener for the PS4 klog stream (GoldHEN klog
    server, TCP 3232).

.DESCRIPTION
    Connects to the GoldHEN klog server and writes the stream to session files
    inside the project, so builds and agents can read console logs directly.

    - One file per connection session: logs\klog\klog_yyyyMMdd_HHmmss.log
    - Reconnects on its own (console reboot, HEN reloaded, Wi-Fi blip). The next
      session header records WHY the previous connection was lost, which is what
      correlation with Wi-Fi drops needs.
    - Immediate flush: the file can be read in real time while the test runs.
    - Latin-1 decoding (byte faithful to what the console emits).
    - Single instance per machine: a named mutex (Global\_ps4klog_listener)
      stops a second copy from stealing the connection, because the GoldHEN klog
      server serves ONE client at a time. A manual run and the scheduled task
      cannot collide.
    - -Install registers a Scheduled Task (_ps4klog) that starts the listener at
      logon, minimized, quiet, so it captures everything without a window open.

    Usage:
        powershell -ExecutionPolicy Bypass -File _listen_klog.ps1 -Ps4Ip 192.168.0.17
        powershell -ExecutionPolicy Bypass -File _listen_klog.ps1 -Ps4Ip 192.168.0.17 -RunSec 600 -Quiet
        powershell -ExecutionPolicy Bypass -File _listen_klog.ps1 -Ps4Ip 192.168.0.17 -Install
        powershell -ExecutionPolicy Bypass -File _listen_klog.ps1 -Uninstall

    Notes:
    - The GoldHEN klog server accepts ONE client at a time. Close PuTTY or any
      other tool holding port 3232 before using this script.
    - Ctrl+C stops it, or use -RunSec N for a bounded session.
    - -Raw turns the per-line timestamp prefix off (timestamps are ON by default).
    - If -Install is used while the script lives on a UNC path (\\wsl... or a
      network share), the task only works while that share is reachable.
#>
param(
    # PS4 IP on the local network
    [string]$Ps4Ip = "192.168.1.10",

    # GoldHEN klog server port
    [int]$KlogPort = 3232,

    # Where session files are written
    [string]$OutDir = (Join-Path $PSScriptRoot "logs\klog"),

    # Seconds to run (0 = until Ctrl+C)
    [int]$RunSec = 0,

    # Seconds between reconnect attempts (1 = fast recovery after a Wi-Fi blip)
    [int]$ReconnectSec = 1,

    # Do not mirror lines to the console (only write the files)
    [switch]$Quiet,

    # Disable the per-line timestamp prefix (timestamps are ON by default)
    [switch]$Raw,

    # Kept for compatibility; timestamps are ON by default
    [switch]$Timestamps,

    # Register the logon Scheduled Task
    [switch]$Install,

    # Remove the Scheduled Task
    [switch]$Uninstall,

    # Scheduled Task name
    [string]$TaskName = "_ps4klog"
)

$ErrorActionPreference = "Continue"
$enc = [Text.Encoding]::GetEncoding(28591)  # Latin-1: byte faithful
$useTimestamps = (-not $Raw)

# Half-open detection: the klog emits ambient lines every ~30 s. No data for
# this long means the connection is dead (Wi-Fi drop without FIN/RST) and the
# listener must reconnect - otherwise it waits forever on a half-open socket.
$InactivitySec = 90

function Get-ScriptPath {
    if ($PSCommandPath) { return [IO.Path]::GetFullPath($PSCommandPath) }
    if ($MyInvocation.MyCommand.Path) { return [IO.Path]::GetFullPath($MyInvocation.MyCommand.Path) }
    return $null
}

# --------------------------------------------------------------- task install
if ($Install) {
    $scriptPath = Get-ScriptPath
    if (-not $scriptPath) {
        Write-Host "ERRO: nao foi possivel descobrir o caminho deste script para registrar a task." -ForegroundColor Red
        exit 1
    }

    if (-not (Get-Command Register-ScheduledTask -ErrorAction SilentlyContinue)) {
        Write-Host "ERRO: modulo ScheduledTasks indisponivel (Windows 8+/Server 2012+)." -ForegroundColor Red
        exit 1
    }

    if ($scriptPath.StartsWith("\\")) {
        Write-Host "AVISO: o script esta em um caminho UNC ($scriptPath)." -ForegroundColor Yellow
        Write-Host "       A task so funcionara enquanto esse compartilhamento estiver acessivel." -ForegroundColor Yellow
    }

    # -WindowStyle comes before -File: it configures powershell.exe itself.
    $arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Minimized -File "{0}" -Ps4Ip {1} -Quiet -Timestamps' -f $scriptPath, $Ps4Ip
    $userId = "{0}\{1}" -f $env:USERDOMAIN, $env:USERNAME

    try {
        $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $arguments
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $userId
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
        $principal = New-ScheduledTaskPrincipal -UserId $userId -LogonType Interactive -RunLevel Limited
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description "PS4 klog listener (GoldHEN 3232) -> $OutDir" -Force | Out-Null
    } catch {
        Write-Host ("ERRO ao registrar a task: {0}" -f $_.Exception.Message) -ForegroundColor Red
        exit 1
    }

    Write-Host ("Task '{0}' registrada (AtLogOn, minimizada, -Quiet -Timestamps)." -f $TaskName) -ForegroundColor Green
    Write-Host "  PS4 alvo: $Ps4Ip`:$KlogPort -> $OutDir"
    Write-Host "  Iniciar agora:  Start-ScheduledTask -TaskName $TaskName"
    Write-Host "  Status:         Get-ScheduledTask -TaskName $TaskName | Format-List"
    Write-Host "  Remover:        _listen_klog.ps1 -Uninstall"
    exit 0
}

if ($Uninstall) {
    if (-not (Get-Command Unregister-ScheduledTask -ErrorAction SilentlyContinue)) {
        Write-Host "ERRO: modulo ScheduledTasks indisponivel." -ForegroundColor Red
        exit 1
    }
    try {
        $existing = Get-ScheduledTask -TaskName $TaskName -ErrorAction Stop
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Host ("Task '{0}' removida (estado anterior: {1})." -f $TaskName, $existing.State) -ForegroundColor Green
    } catch {
        Write-Host ("Task '{0}' nao existe ou nao pode ser removida: {1}" -f $TaskName, $_.Exception.Message) -ForegroundColor Yellow
        exit 0
    }
    exit 0
}

# --------------------------------------------------------------- single instance
# The GoldHEN klog server serves one client at a time. This mutex is what stops a
# scheduled task and a manual run (or two tasks) from fighting over the socket.
$mutexName = "Global\_ps4klog_listener"
$createdNew = $false
$instanceMutex = $null
try {
    $instanceMutex = [System.Threading.Mutex]::new($true, $mutexName, [ref]$createdNew)
} catch {
    $mutexName = "Local\_ps4klog_listener"
    try {
        $instanceMutex = [System.Threading.Mutex]::new($true, $mutexName, [ref]$createdNew)
    } catch {
        $instanceMutex = $null
        $createdNew = $true
    }
}

if (-not $createdNew) {
    $msg = "[{0}] outra instancia do listener ja esta rodando (mutex {1}); saindo para nao disputar a porta {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $mutexName, $KlogPort
    Write-Host $msg -ForegroundColor Yellow
    exit 2
}

if (-not [IO.Path]::IsPathRooted($OutDir)) {
    $OutDir = Join-Path $PSScriptRoot $OutDir
}

if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

$statusFile = Join-Path $OutDir "listener_status.log"
function Write-Status {
    param([string]$Text)
    # Console (unless quiet) + a bounded status file, so an unattended task can be
    # diagnosed without a window.
    if (-not $Quiet) { Write-Host $Text -ForegroundColor Yellow }
    try { Add-Content -LiteralPath $statusFile -Value $Text -Encoding ASCII } catch {}
}

Write-Host "klog listener: ${Ps4Ip}:${KlogPort} -> $OutDir (Ctrl+C para parar)" -ForegroundColor Cyan
Write-Host "mutex: $mutexName | reconexao: ${ReconnectSec}s | timestamps: $useTimestamps" -ForegroundColor DarkGray

$runSw = [Diagnostics.Stopwatch]::StartNew()
$sessionCount = 0
$lastReason = "none (first session of this listener)"
$lastStatusStamp = [datetime]::MinValue
$lastStatusReason = ""

while ($true) {
    if ($RunSec -gt 0 -and $runSw.Elapsed.TotalSeconds -ge $RunSec) { break }

    $client = New-Object Net.Sockets.TcpClient
    $writer = $null
    $failure = $null

    try {
        $iar = $client.BeginConnect($Ps4Ip, $KlogPort, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne(5000) -or -not $client.Connected) {
            throw "timeout conectando"
        }

        $sessionCount++
        $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
        $file = Join-Path $OutDir "klog_$stamp.log"
        $writer = New-Object IO.StreamWriter($file, $false, $enc)
        $writer.AutoFlush = $true

        $hdr = "=== klog session #$sessionCount start $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') from ${Ps4Ip}:${KlogPort} -> $file ==="
        $writer.WriteLine($hdr)
        $writer.WriteLine("=== previous disconnect: $lastReason ===")
        if (-not $Quiet) {
            Write-Host $hdr -ForegroundColor Green
            Write-Host "=== previous disconnect: $lastReason ===" -ForegroundColor DarkGray
        }

        $stream = $client.GetStream()
        $buf = New-Object byte[] 16384
        $carry = ""
        $lastData = [Diagnostics.Stopwatch]::StartNew()

        while ($true) {
            if ($RunSec -gt 0 -and $runSw.Elapsed.TotalSeconds -ge $RunSec) { break }

            if (-not $stream.DataAvailable) {
                if ($lastData.Elapsed.TotalSeconds -ge $InactivitySec) {
                    throw "inatividade de ${InactivitySec}s sem dados (conexao half-open)"
                }
                Start-Sleep -Milliseconds 50
                if ($client.Client.Poll(500, [Net.Sockets.SelectMode]::SelectRead) -and -not $stream.DataAvailable) {
                    throw "klog server fechou a conexao"
                }
                continue
            }

            $n = $stream.Read($buf, 0, $buf.Length)
            if ($n -le 0) { throw "stream encerrado" }
            $lastData.Restart()

            $chunk = $carry + $enc.GetString($buf, 0, $n)
            $lines = $chunk -split "`n", -1
            $carry = $lines[$lines.Count - 1]
            if ($lines.Count -gt 1) {
                foreach ($line in $lines[0..($lines.Count - 2)]) {
                    $line = $line.TrimEnd("`r")
                    if ($useTimestamps) { $line = "[$(Get-Date -Format 'HH:mm:ss.fff')] $line" }
                    $writer.WriteLine($line)
                    if (-not $Quiet) { Write-Host $line }
                }
            }
        }
    } catch {
        $failure = $_.Exception.Message
    } finally {
        try { $client.Close() } catch {}
        if ($writer) {
            try {
                $writer.WriteLine("=== klog session #$sessionCount end $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===")
                if ($failure) { $writer.WriteLine("=== session ended by: $failure ===") }
                $writer.Close()
            } catch {}
            $writer = $null
        }
    }

    if ($RunSec -gt 0 -and $runSw.Elapsed.TotalSeconds -ge $RunSec) { break }

    if ($failure) {
        $lastReason = "$failure at $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
        $now = Get-Date
        $line = "[{0}] connect failed ({1}); retry in {2}s" -f $now.ToString("yyyy-MM-dd HH:mm:ss"), $failure, $ReconnectSec
        if ($lastReason -ne $lastStatusReason -or ($now - $lastStatusStamp).TotalSeconds -ge 30) {
            Write-Status $line
            $lastStatusStamp = $now
            $lastStatusReason = $lastReason
        } else {
            if (-not $Quiet) { Write-Host $line -ForegroundColor DarkYellow }
        }
    } else {
        $lastReason = "connection closed by the server at $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    }

    Start-Sleep -Seconds $ReconnectSec
}

if ($instanceMutex) {
    try { $instanceMutex.ReleaseMutex() } catch {}
    try { $instanceMutex.Close() } catch {}
}

$last = Get-ChildItem -Path $OutDir -Filter "klog_*.log" | Sort-Object Name | Select-Object -Last 1
if ($last) { Write-Host "Ultimo log: $($last.FullName)" -ForegroundColor Cyan }
