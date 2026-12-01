<#
.SYNOPSIS
    _race_coredump.ps1 - corre contra o Crash Reporter do PS4 para salvar o coredump.

.DESCRIPTION
    Quando o app BREW00083 crasha, o sistema cria /user/data/sce_coredumps/BREW00083_<ts>/
    e o Crash Reporter APAGA o conteudo apos a tentativa de upload falhar (janela ~15-40s).
    Este script faz polling do diretorio via FTP e baixa TUDO do coredump assim que aparece.

    Uso: powershell -ExecutionPolicy Bypass -File _race_coredump.ps1 -Ps4Ip 192.168.137.10 [-WatchSec 180]
#>
param(
    [string]$Ps4Ip = "192.168.137.10",
    [int]$FtpPort = 2121,
    [int]$WatchSec = 180,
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
        $sr.Close(); $resp.Close()
        return $items
    } catch { return @() }
}

function Get-FtpFile([string]$remote, [string]$local) {
    try {
        $req = New-FtpReq "ftp://${Ps4Ip}:${FtpPort}${remote}" ([Net.WebRequestMethods+Ftp]::DownloadFile)
        $client = New-Object Net.WebClient
        $client.Proxy = $null
        $client.DownloadFile("ftp://${Ps4Ip}:${FtpPort}${remote}", $local)
        return $true
    } catch {
        Write-Host "  download falhou ($($_.Exception.Message))" -ForegroundColor Red
        return $false
    }
}

Write-Host "cacador de coredump ativo: ${Ps4Ip} -> $OutRoot (por ${WatchSec}s; rode o jogo agora!)" -ForegroundColor Cyan

$sw = [Diagnostics.Stopwatch]::StartNew()
$seen = @{}
$saved = 0

while ($sw.Elapsed.TotalSeconds -lt $WatchSec) {
    $entries = Get-FtpListing "/user/data/sce_coredumps/"
    foreach ($entry in $entries) {
        $name = ($entry -split '\s+')[-1]
        if (-not $name -or $name -in @(".", "..") -or $seen.ContainsKey($name)) { continue }
        if ($name -notmatch "BREW00083") { continue }
        $seen[$name] = $true
        Write-Host "COREDUMP DETECTADO: $name - correndo para baixa-lo!" -ForegroundColor Green

        $coreDir = "/user/data/sce_coredumps/$name/"
        $files = Get-FtpListing $coreDir
        $destDir = Join-Path $OutRoot $name
        New-Item -ItemType Directory -Force -Path $destDir | Out-Null
        foreach ($f in $files) {
            $fname = ($f -split '\s+')[-1]
            if (-not $fname -or $fname -in @(".", "..")) { continue }
            $local = Join-Path $destDir $fname
            if (Get-FtpFile "$coreDir$fname" $local) {
                $saved++
                $sz = (Get-Item -LiteralPath $local).Length
                Write-Host ("  salvo: {0} ({1} bytes)" -f $fname, $sz) -ForegroundColor Green
            }
        }
    }
    Start-Sleep -Milliseconds 1500
}

Write-Host "fim da corrida: $saved arquivo(s) salvos em $OutRoot" -ForegroundColor Cyan
