<#
.SYNOPSIS
    _build_pkg.ps1 - build de PKGs de teste PS4 do projeto + envio automatico (best-effort) ao console.

.DESCRIPTION
    Front-end PowerShell para o fluxo de empacotamento do projeto (WSL + OpenOrbis
    PkgTool.Core + ps4_test/package.sh). Gera o PKG, persiste em output/ e envia
    ao PS4 via _send_pkg_to_ps4.ps1 (FTP do GoldHEN, porta 2121).

    O envio e BEST-EFFORT por padrao: se o PS4 estiver desligado/inacessivel,
    o build TERMINA COM SUCESSO e apenas registra um aviso. Com -Strict (ou
    variavel de ambiente PKG_STRICT=1), falha de envio aborta o build com erro.

    Exemplos:
        powershell -ExecutionPolicy Bypass -File _build_pkg.ps1 -Target gate-b -Ps4Ip 192.168.0.17
        powershell -ExecutionPolicy Bypass -File _build_pkg.ps1 -Target custom -EbootPath C:\tmp\eboot.bin -NoSend
        powershell -ExecutionPolicy Bypass -File _build_pkg.ps1 -Target triangle -Strict

    Requisitos: WSL Ubuntu com a OpenOrbis toolchain v0.5.4
    (~/.local/opt/openorbis-ps4-toolchain-v0.5.4) e o cache OpenSSL 1.1 do
    PkgTool (~/.cache/orbis-ports/openssl11). Target "triangle" requer o bundle
    orbis-sdk-v1 extraido em ~/stadiumPS4/orbis-sdk-v1.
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

    # IP do PS4 (repassado ao _send_pkg_to_ps4.ps1)
    [string]$Ps4Ip = "192.168.1.10",

    # Nao envia ao PS4 (so builda e persiste em output/)
    [switch]$NoSend,

    # Falha de envio aborta o build (padrao: envio e best-effort)
    [switch]$Strict,

    # Apos o envio, inicia o _listen_klog.ps1 em processo proprio (captura o
    # klog do console em logs\klog\ enquanto voce instala e roda o app)
    [switch]$Listen,

    # Duracao (s) do listener iniciado por -Listen
    [int]$ListenSec = 600,

    # Diretorio de build temporario no WSL
    [string]$BuildDir = "/tmp/pkgbuild-$Target"
)

$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
$Toolchain = "/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4"
$OutputDir = Join-Path $Root "output"
$StrictEnv = ($Strict -or $env:PKG_STRICT -eq "1")

if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

function Invoke-Wsl([string]$Cmd) {
    # Roda no WSL e propaga o exit code (o build em si NAO e best-effort).
    wsl.exe -d Ubuntu bash -lc $Cmd
    if ($LASTEXITCODE -ne 0) {
        throw "comando WSL falhou (exit $LASTEXITCODE): $Cmd"
    }
}

Write-Host "=== _build_pkg.ps1: alvo '$Target' ===" -ForegroundColor Cyan

$pkgBuilt = $null

switch ($Target) {

    # ------------------------------------------------------------ triangle: rebuild completo no bundle
    'triangle' {
        Invoke-Wsl "bash /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/ps4_vulkan_triangle/scripts/build.sh"
        # build.sh (corrigido) persiste o PKG em output/ e imprime os hashes.
        $candidate = Join-Path $OutputDir "IV0000-BREW00083_00-BREW000830000000.pkg"
        if (-not (Test-Path -LiteralPath $candidate)) { throw "triangle: PKG nao encontrado apos build: $candidate" }
        $pkgBuilt = $candidate
    }

    # ------------------------------------------------------------ eboot-based: package.sh
    default {
        $ebootWsl = switch ($Target) {
            'gate-b'  { "/home/helio_coelho/stadiumPS4/rt64-ps4-artifacts/gate_b/eboot.bin" }  # Fase 6.B (SHA 712e3823...)
            'gate-a2' { "/home/helio_coelho/stadiumPS4/rt64-ps4-artifacts/eboot.bin" }         # Fase 6.A (SHA f3750a88...)
            'custom'  { $null }
        }
        if ($Target -eq 'custom') {
            if ([string]::IsNullOrWhiteSpace($EbootPath)) { throw "Target 'custom' exige -EbootPath" }
            # converte caminho Windows -> WSL quando necessario
            if ($EbootPath -match '^[A-Za-z]:') {
                $ebootWsl = ("/mnt/" + $EbootPath.Substring(0, 1).ToLower() + $EbootPath.Substring(2)).Replace('\', '/')
            } else {
                $ebootWsl = $EbootPath
            }
        }
        if (-not $ebootWsl) { throw "eboot nao resolvido para o alvo '$Target'" }

        # Empacota com a receita comprovada (inclui sce_module/libc.prx + libSceFios2.prx).
        Invoke-Wsl ("export LD_LIBRARY_PATH=/home/helio_coelho/.cache/orbis-ports/openssl11/lib DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 DOTNET_ROLL_FORWARD=Major; " +
                   "cd /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test && " +
                   "bash package.sh $Toolchain $BuildDir $ebootWsl")

        $built = "$BuildDir/pkg-output/IV0000-BREW00083_00-HELLOWORLD000000.pkg"
        Invoke-Wsl "test -f $built"

        # Persiste em output/ com nome canonico
        if ([string]::IsNullOrWhiteSpace($PkgName)) {
            $PkgName = switch ($Target) {
                'gate-b'  { "RT64GateB_BREW00083.pkg" }
                'gate-a2' { "RT64GateA2_BREW00083.pkg" }
                default   { [IO.Path]::GetFileName($ebootWsl) + ".pkg" }
            }
        }
        $dest = Join-Path $OutputDir $PkgName
        # Copia via WSL (/tmp do WSL nao e visivel como UNC)
        Invoke-Wsl "cp $built /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/output/$PkgName"
        $pkgBuilt = $dest
    }
}

if (-not (Test-Path -LiteralPath $pkgBuilt)) { throw "PKG gerado nao encontrado: $pkgBuilt" }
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
    Write-Host "Envio OK - instale pelo GoldHEN > Package Installer (fonte /data/pkg/)." -ForegroundColor Green
    if ($Listen) {
        $listener = Join-Path $Root "_listen_klog.ps1"
        Start-Process powershell -ArgumentList "-ExecutionPolicy", "Bypass", "-File", $listener, "-Ps4Ip", $Ps4Ip, "-RunSec", $ListenSec -WindowStyle Minimized
        Write-Host "klog listener ativo por ${ListenSec}s -> logs\klog\ (rode o app no console; o log e lido em tempo real)." -ForegroundColor Green
    }
    exit 0
}

$warn = "envio ao PS4 falhou (exit $sendExit) - build OK, PKG disponivel em output/."
if ($StrictEnv) {
    Write-Host "STRICT: $warn abortando." -ForegroundColor Red
    exit 1
}
Write-Host "AVISO: $warn (use -Strict para tratar como erro)" -ForegroundColor Yellow
exit 0
