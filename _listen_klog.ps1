<#
.SYNOPSIS
    _listen_klog.ps1 - listener do klog do PS4 (GoldHEN klog server, porta 3232).

.DESCRIPTION
    Conecta no klog server do GoldHEN e grava o stream em arquivos dentro do
    projeto, para que o build/agentes leiam os logs do console diretamente.

    - Um arquivo por sessao de conexao: logs\klog\klog_yyyyMMdd_HHmmss.log
    - Reconecta sozinho (boot do console, HEN recarregado) criando novo arquivo
    - Grava com flush imediato: o arquivo pode ser lido EM TEMPO REAL enquanto
      o teste roda no console
    - Decodificacao Latin-1 (byte-fiel ao que o console emite)

    Uso:
        powershell -ExecutionPolicy Bypass -File _listen_klog.ps1 -Ps4Ip 192.168.0.17
        powershell -ExecutionPolicy Bypass -File _listen_klog.ps1 -Ps4Ip 192.168.0.17 -RunSec 600 -Quiet

    Notas:
    - O klog server do GoldHEN aceita UM cliente por vez. Se um PuTTY estiver
      aberto na 3232, feche-o antes (ou use este script no lugar dele).
    - Ctrl+C para encerrar (ou -RunSec N para sessao com duracao limitada).
#>
param(
    # IP do PS4 na rede local
    [string]$Ps4Ip = "192.168.1.10",

    # Porta do klog server do GoldHEN
    [int]$KlogPort = 3232,

    # Onde gravar os arquivos de sessao
    [string]$OutDir = (Join-Path $PSScriptRoot "logs\klog"),

    # Segundos de execucao (0 = ate Ctrl+C)
    [int]$RunSec = 0,

    # Segundos entre tentativas de reconexao
    [int]$ReconnectSec = 3,

    # Nao espelha as linhas no console (so grava)
    [switch]$Quiet,

    # Prefixa cada linha com o instante de captura (padrao: stream puro)
    [switch]$Timestamps
)

$ErrorActionPreference = "Continue"
$enc = [Text.Encoding]::GetEncoding(28591)  # Latin-1: byte-fiel

if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

Write-Host "klog listener: ${Ps4Ip}:${KlogPort} -> $OutDir (Ctrl+C para parar)" -ForegroundColor Cyan

$runSw = [Diagnostics.Stopwatch]::StartNew()
$sessionCount = 0

while ($true) {
    $client = New-Object Net.Sockets.TcpClient
    $swConn = [Diagnostics.Stopwatch]::StartNew()
    try {
        $iar = $client.BeginConnect($Ps4Ip, $KlogPort, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne(5000) -or -not $client.Connected) {
            throw "timeout conectando"
        }
        $sessionCount++
        $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
        $file  = Join-Path $OutDir "klog_$stamp.log"
        $writer = New-Object IO.StreamWriter($file, $false, $enc)
        $writer.AutoFlush = $true

        $hdr = "=== klog session #$sessionCount start $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') from ${Ps4Ip}:${KlogPort} -> $file ==="
        $writer.WriteLine($hdr)
        if (-not $Quiet) { Write-Host $hdr -ForegroundColor Green }

        $stream = $client.GetStream()
        $buf = New-Object byte[] 4096
        $carry = ""

        while ($true) {
            if ($RunSec -gt 0 -and $runSw.Elapsed.TotalSeconds -ge $RunSec) { break }
            if (-not $stream.DataAvailable) {
                # sem dado agora: mantem a sessao, mas respeita o RunSec
                Start-Sleep -Milliseconds 100
                if ($client.Client.Poll(1000, [Net.Sockets.SelectMode]::SelectRead) -and -not $stream.DataAvailable) {
                    # socket fechado pelo servidor
                    throw "klog server fechou a conexao"
                }
                continue
            }
            $n = $stream.Read($buf, 0, $buf.Length)
            if ($n -le 0) { throw "stream encerrado" }
            $chunk = $carry + $enc.GetString($buf, 0, $n)
            $lines = $chunk -split "`n", -1
            $carry = $lines[$lines.Count - 1]
            $out = $lines[0..($lines.Count - 2)]
            foreach ($line in $out) {
                $line = $line.TrimEnd("`r")
                if ($Timestamps) { $line = "[$(Get-Date -Format 'HH:mm:ss.fff')] $line" }
                $writer.WriteLine($line)
                if (-not $Quiet) { Write-Host $line }
            }
        }
        break  # RunSec esgotado
    } catch {
        $why = $_.Exception.Message
        Write-Host "klog desconectado ($why); reconectando em ${ReconnectSec}s..." -ForegroundColor Yellow
        Write-Host "  causas provaveis: console desligado/em repouso, GoldHEN nao recarregado, outro cliente na porta ${KlogPort}, IP errado" -ForegroundColor DarkYellow
    } finally {
        try { $client.Close() } catch {}
        if ($writer) { $writer.WriteLine("=== klog session #$sessionCount end $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ==="); $writer.Close(); $writer = $null }
    }

    if ($RunSec -gt 0 -and $runSw.Elapsed.TotalSeconds -ge $RunSec) { break }
    Start-Sleep -Seconds $ReconnectSec
}

$last = Get-ChildItem -Path $OutDir -Filter "klog_*.log" | Sort-Object Name | Select-Object -Last 1
if ($last) { Write-Host "Ultimo log: $($last.FullName)" -ForegroundColor Cyan }
