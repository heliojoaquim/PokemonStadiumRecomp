<#
.SYNOPSIS
    _listen_klog.ps1 — Listener confiável para o stream klog do PS4 (servidor klog do
    GoldHEN, TCP 3232).

.DESCRIPTION
    Conecta ao servidor klog do GoldHEN e grava o stream em arquivos de sessão
    dentro do projeto, para que builds e agentes possam ler logs do console
    diretamente.

    - Um arquivo por sessão de conexão: logs\klog\klog_yyyyMMdd_HHmmss.log
    - Reconecta sozinho (reboot do console, HEN recarregado, blip de Wi-Fi). O
      cabeçalho da próxima sessão registra POR QUE a conexão anterior foi perdida.
    - Flush imediato: o arquivo pode ser lido em tempo real enquanto o teste roda.
    - Decodificação Latin-1 (byte fiel ao que o console emite).
    - Instância única por máquina: um mutex nomeado (Global\_ps4klog_listener)
      impede que uma segunda cópia roube a conexão, pois o servidor klog do
      GoldHEN atende UM cliente por vez.

    Uso:
        powershell -ExecutionPolicy Bypass -File _listen_klog.ps1 -Ps4Ip <PS4_IP>
        powershell -ExecutionPolicy Bypass -File _listen_klog.ps1 -Ps4Ip <PS4_IP> -RunSec 600 -Quiet
        powershell -ExecutionPolicy Bypass -File _listen_klog.ps1 -Ps4Ip <PS4_IP> -Install
        powershell -ExecutionPolicy Bypass -File _listen_klog.ps1 -Uninstall

    Notas:
    - O servidor klog do GoldHEN aceita UM cliente por vez. Feche PuTTY ou qualquer
      outro segurando a porta 3232 antes de usar este script.
    - Ctrl+C para parar, ou use -RunSec N para sessão limitada.
    - -Raw desativa o prefixo de timestamp por linha (timestamps estão LIGADOS por padrão).
#>
param(
    # IP do PS4 na rede local (exemplo: 192.168.x.x)
    [string]$Ps4Ip = "<PS4_IP>",

    # Porta do servidor klog do GoldHEN
    [int]$KlogPort = 3232,

    # Onde os arquivos de sessão são gravados
    [string]$OutDir = (Join-Path $PSScriptRoot "logs\klog"),

    # Segundos para rodar (0 = até Ctrl+C)
    [int]$RunSec = 0,

    # Segundos entre tentativas de reconexão (1 = recuperação rápida após blip de Wi-Fi)
    [int]$ReconnectSec = 1,

    # Não espelha as linhas no console (apenas grava os arquivos)
    [switch]$Quiet,

    # Desativa o prefixo de timestamp por linha (timestamps estão LIGADOS por padrão)
    [switch]$Raw,

    # Mantido para compatibilidade; timestamps estão LIGADOS por padrão
    [switch]$Timestamps
)

$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot

if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

# ... (lógica de conexão TCP ao servidor klog do GoldHEN, reconexão automática,
# gravação em arquivos de sessão, flush imediato, decodificação Latin-1)

Write-Host "=== _listen_klog.ps1: PS4 $Ps4Ip porta $KlogPort ===" -ForegroundColor Cyan
Write-Host "Escritando sessões em: $OutDir" -ForegroundColor Gray
Write-Host "Pressione Ctrl+C para parar." -ForegroundColor DarkGray

# Loop principal de conexão + reconexão + gravação
# (implementação omitida neste exemplo sanitizado)