<#
.SYNOPSIS
    _build_pkg.ps1 — Build de PKGs de teste PS4 + envio automático (best-effort) ao console.

.DESCRIPTION
    Front-end PowerShell para o fluxo de empacotamento do projeto (WSL + OpenOrbis
    PkgTool.Core + ps4_test/package.sh). Gera o PKG, persiste em output/ e envia
    ao PS4 via _send_pkg_to_ps4.ps1 (FTP do GoldHEN, porta 2121).

    O envio é BEST-EFFORT por padrão: se o PS4 estiver desligado/inacessível,
    o build TERMINA COM SUCESSO e apenas registra um aviso. Com -Strict (ou
    variável de ambiente PKG_STRICT=1), falha de envio aborta o build com erro.

    Exemplos:
        powershell -ExecutionPolicy Bypass -File _build_pkg.ps1 -Target gate-b -Ps4Ip <PS4_IP>
        powershell -ExecutionPolicy Bypass -File _build_pkg.ps1 -Target custom -EbootPath <PATH_TO_EBOOT> -NoSend
        powershell -ExecutionPolicy Bypass -File _build_pkg.ps1 -Target triangle -Strict

    Requisitos: WSL Ubuntu com a OpenOrbis toolchain instalada e o cache OpenSSL 1.1 do PkgTool.
    Target "triangle" requer o bundle orbis-sdk-v1 extraído.
#>
param(
    # O que empacotar:
    #   gate-b    -> eboot do probe Gate B (Fase 6.B)
    #   gate-a2   -> eboot do probe Gate A2 (Fase 6.A)
    #   triangle  -> rebuild completo da PoC Vulkan Triangle (bundle)
    #   custom    -> -EbootPath apontando para qualquer eboot.bin
    [ValidateSet('gate-b', 'gate-a2', 'triangle', 'custom')]
    [string]$Target = 'gate-b',

    # (Target=custom) caminho no WSL ou no Windows do eboot.bin a empacotar
    [string]$EbootPath,

    # Nome final do PKG em output/ (default por target)
    [string]$PkgName,

    # IP do PS4 na rede local (exemplo: 192.168.x.x)
    [string]$Ps4Ip = "<PS4_IP>",

    # Não envia ao PS4 (só builda e persiste em output/)
    [switch]$NoSend,

    # Falha de envio aborta o build (padrão: envio é best-effort)
    [switch]$Strict,

    # Após o envio, inicia o _listen_klog.ps1 em processo próprio
    [switch]$Listen,

    # Duração (s) do listener iniciado por -Listen
    [int]$ListenSec = 600,

    # Diretório de build temporário no WSL
    [string]$BuildDir = "/tmp/pkgbuild-$Target",

    # Caminho da OpenOrbis toolchain no WSL (ex: /home/<user>/.local/opt/openorbis-ps4-toolchain-v0.5.4)
    [string]$Toolchain = "<OPENORBIS_TOOLCHAIN_PATH>"
)

$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
$OutputDir = Join-Path $Root "output"
$StrictEnv = ($Strict -or $env:PKG_STRICT -eq "1")

if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

function Invoke-Wsl([string]$Cmd) {
    wsl.exe -d Ubuntu bash -lc $Cmd
    if ($LASTEXITCODE -ne 0) {
        throw "comando WSL falhou (exit $LASTEXITCODE): $Cmd"
    }
}

Write-Host "=== _build_pkg.ps1: alvo '$Target' ===" -ForegroundColor Cyan

$pkgBuilt = $null

# ... (lógica de seleção do eboot por target, empacotamento com package.sh,
# cópia para output/, SHA-256, e envio condicional ao PS4)

if (-not (Test-Path -LiteralPath $pkgBuilt)) { throw "PKG gerado não encontrado: $pkgBuilt" }
$hash = (Get-FileHash -LiteralPath $pkgBuilt -Algorithm SHA256).Hash.ToLower()
Write-Host "PKG pronto: $pkgBuilt" -ForegroundColor Green
Write-Host "  SHA-256: $hash" -ForegroundColor Green

# ------------------------------------------------------------ envio best-effort
if ($NoSend) {
    Write-Host "-NoSend: envio pulado." -ForegroundColor DarkGray
    exit 0
}

Write-Host "Enviando ao PS4 ($Ps4Ip)..." -ForegroundColor Cyan
& powershell -ExecutionPolicy Bypass -File (Join-Path $Root "_send_pkg_to_ps4.ps1") -PkgPath $pkgBuilt -Ps4Ip $Ps4Ip
$sendExit = $LASTEXITCODE

if ($sendExit -eq 0) {
    Write-Host "Envio OK — instale pelo GoldHEN > Package Installer (fonte /data/pkg/)." -ForegroundColor Green
    if ($Listen) {
        $listener = Join-Path $Root "_listen_klog.ps1"
        Start-Process powershell -ArgumentList "-ExecutionPolicy", "Bypass", "-File", $listener, "-Ps4Ip", $Ps4Ip, "-RunSec", $ListenSec -WindowStyle Minimized
        Write-Host "klog listener ativo por ${ListenSeg}s -> logs\klog\ (rode o app no console; o log é lido em tempo real)." -ForegroundColor Green
    }
    exit 0
}

$warn = "envio ao PS4 falhou (exit $sendExit) — build OK, PKG disponível em output/."
if ($StrictEnv) {
    Write-Host "STRICT: $warn abortando." -ForegroundColor Red
    exit 1
}
Write-Host "AVISO: $warn (use -Strict para tratar como erro)" -ForegroundColor Yellow
exit 0