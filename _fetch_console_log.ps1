<#
.SYNOPSIS
    _fetch_console_log.ps1 - pulls the probe log FILE from the PS4 over FTP.

.DESCRIPTION
    The GoldHEN klog server (TCP 3232) has no replay and drops the stream when
    the console Wi-Fi blips, so a live listener can miss the interesting window.
    From Gate E on, every probe also writes its output to /data/gate_log.txt on
    the console (best effort). This script fetches that file after the run, so
    the log arrives even if every live capture was lost.

    Download destination: logs\console\gate_log_yyyyMMdd_HHmmss.txt
    It prints the line count, the last 30 lines and the SHA-256 of the file.

    Usage:
        powershell -ExecutionPolicy Bypass -File _fetch_console_log.ps1 -Ps4Ip 192.168.0.17
        powershell -ExecutionPolicy Bypass -File _fetch_console_log.ps1 -Ps4Ip 192.168.0.17 -RemotePath /data/gate_log.txt -OutDir logs\console

    Exit codes:
        0  file fetched
        1  transport/credential failure (console off, no FTP, wrong IP, firewall)
        3  the remote file does not exist yet (probe did not run or did not write)

    PS4: needs GoldHEN running with its FTP server (default port 2121, anonymous,
    no password). The PS4 side path is /data (writeable user partition).
#>
param(
    # PS4 IP on the local network
    [string]$Ps4Ip = "192.168.0.17",

    # GoldHEN FTP port
    [int]$FtpPort = 2121,

    # File to fetch from the console
    [string]$RemotePath = "/data/gate_log.txt",

    # Local folder for the downloaded copies
    [string]$OutDir = (Join-Path $PSScriptRoot "logs\console"),

    # How many trailing lines to print
    [int]$TailLines = 30
)

$ErrorActionPreference = "Stop"

function Show-Cause {
    param([string]$All)
    $cause = switch -Regex ($All) {
        '(?i)550|not found|no such file|nao encontrado|n.o encontrado'  { "o arquivo remoto ainda nao existe: o probe nao rodou ou nao gravou em $remote (aviso normal logo apos instalar)" }
        '(?i)530|login|credentials|credenciais'  { "credenciais FTP recusadas (GoldHEN padrao: anonymous - verifique plugins de FTP)" }
        '(?i)10061|refused|recusada|conectar-se ao servidor remoto|actively refused' { "nada escutando na porta ${FtpPort}: GoldHEN sem FTP ativo ou console reiniciado sem recarregar o HEN" }
        '(?i)10060|10065|timed? ?out|esgotado|tempo limite|unreachable' { "PS4 desligado, IP $Ps4Ip errado, ou firewall descartando pacotes" }
        default                           { "PS4 desligado, GoldHEN sem FTP ativo, IP errado, ou firewall do PC bloqueando a porta ${FtpPort} (o canal passivo do FTP e uma conexao de ENTRADA no PC)" }
    }
    Write-Host "  Causa provavel: $cause" -ForegroundColor Yellow
}

$remote = $RemotePath
if (-not $remote.StartsWith("/")) { $remote = "/" + $remote }
$uri = "ftp://$Ps4Ip`:$FtpPort$remote"

if (-not [IO.Path]::IsPathRooted($OutDir)) {
    $OutDir = Join-Path $PSScriptRoot $OutDir
}

if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$localPath = Join-Path $OutDir "gate_log_$stamp.txt"

Write-Host "Baixando $uri ..." -ForegroundColor Cyan
$t = [Diagnostics.Stopwatch]::StartNew()

try {
    $req = [Net.FtpWebRequest]::Create($uri)
    $req.Method = [Net.WebRequestMethods+Ftp]::DownloadFile
    $req.UseBinary = $true
    $req.UsePassive = $true   # the FTP data channel is an INBOUND connection on the PC
    $req.Timeout = 15000
    $req.ReadWriteTimeout = 15000

    $resp = $req.GetResponse()
    try {
        $rs = $resp.GetResponseStream()
        $fs = [IO.File]::Create($localPath)
        try {
            $buf = New-Object byte[] 65536
            $total = 0L
            while (($n = $rs.Read($buf, 0, $buf.Length)) -gt 0) {
                $fs.Write($buf, 0, $n)
                $total += $n
            }
        } finally {
            $fs.Close()
            $rs.Close()
        }
    } finally {
        $resp.Close()
    }
    $t.Stop()

    $item = Get-Item -LiteralPath $localPath
    $hash = (Get-FileHash -LiteralPath $localPath -Algorithm SHA256).Hash

    Write-Host ("OK: {0} bytes em {1:mm\:ss} -> {2}" -f $item.Length, $t.Elapsed, $localPath) -ForegroundColor Green
    Write-Host "SHA-256: $hash" -ForegroundColor Cyan

    if ($item.Length -eq 0) {
        Write-Host "AVISO: o arquivo remoto esta vazio (o probe criou mas nao escreveu nada)." -ForegroundColor Yellow
    }

    $lines = @([IO.File]::ReadAllLines($localPath))
    Write-Host ("Linhas: {0}" -f $lines.Count) -ForegroundColor Cyan
    $from = 0
    if ($TailLines -gt 0 -and $lines.Count -gt $TailLines) { $from = $lines.Count - $TailLines }
    if ($lines.Count -gt 0) {
        Write-Host ("--- ultimas {0} linhas ---" -f ($lines.Count - $from)) -ForegroundColor DarkGray
        for ($i = $from; $i -lt $lines.Count; $i++) { Write-Host $lines[$i] }
        Write-Host "--- fim ---" -ForegroundColor DarkGray
    }

    exit 0
} catch {
    $ex = $_.Exception
    $msgs = @($ex.Message)
    while ($ex.InnerException) { $ex = $ex.InnerException; $msgs += $ex.Message }
    $all = ($msgs -join " | ")

    Write-Host "FALHOU: $all" -ForegroundColor Red
    Show-Cause $all

    if (Test-Path -LiteralPath $localPath) {
        Remove-Item -LiteralPath $localPath -Force -ErrorAction SilentlyContinue
    }

    if ($all -match '(?i)550|not found|no such file') { exit 3 }
    exit 1
}
