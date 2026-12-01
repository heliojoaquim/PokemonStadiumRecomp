<#
.SYNOPSIS
    _race_coredump.ps1 — Corrida contra o Crash Reporter do PS4 para salvar o coredump.

.DESCRIPTION
    Quando o app crasha, o sistema cria um diretório de coredump e o Crash Reporter
    do PS4 apaga o conteúdo após a tentativa de upload falhar (janela ~15-40s).
    Este script faz polling do diretório via FTP e baixa TUDO do coredump assim que
    aparece.

    Uso: powershell -ExecutionPolicy Bypass -File _race_coredump.ps1 -Ps4Ip <PS4_IP> [-WatchSec 180]
#>
param(
    # IP do PS4 na rede local (exemplo: 192.168.x.x)
    [string]$Ps4Ip = "<PS4_IP>",

    # Porta do FTP do GoldHEN
    [int]$FtpPort = 2121,

    # Segundos de observação (0 = até Ctrl+C)
    [int]$WatchSec = 180,

    # Raiz local para salvar coredumps baixados
    [string]$OutRoot = (Join-Path $PSScriptRoot "logs\coredumps")
)

$ErrorActionPreference = "Continue"

if (-not (Test-Path -LiteralPath $OutRoot)) {
    New-Item -ItemType Directory -Path $OutRoot -Force | Out-Null
}

function New-FtpReq([string]$uri, [string]$method) {
    $req = [Net.FtpWebRequest]::Create($uri)
    $req.Method = $method
    $req.UseBinary = $true
    $req.UsePassive = $true
    $req.Timeout = 8000
    return $req
}

function Get-FtpListing([string]$dir) {
    try {
        $req = New-FtpReq "ftp://${Ps4Ip}:${FtpPort}${dir}" ([Net.WebRequestMethods+Ftp]::ListDirectory)
        $resp = $req.GetResponse()
        $sr = New-Object IO.StreamReader($resp.GetResponseStream())
        $items = @()
        while (-not $sr.EndOfStream) { $items += $sr.ReadLine() }
        $resp.Close()
        return $items
    } catch {
        return @()
    }
}

# ... (loop de polling do diretório de coredumps do PS4, download de arquivos
# assim que aparecem, salvamento local em logs\coredumps\)

Write-Host "=== _race_coredump.ps1: PS4 $Ps4Ip ===" -ForegroundColor Cyan
Write-Host "Observando coredumps por ${WatchSeg}s..." -ForegroundColor Gray

# (implementação omitida neste exemplo sanitizado)