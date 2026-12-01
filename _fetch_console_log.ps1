<#
.SYNOPSIS
    _fetch_console_log.ps1 — Baixa o arquivo de log de probe do PS4 via FTP.

.DESCRIPTION
    O servidor klog do GoldHEN (TCP 3232) não tem replay e derruba o stream
    quando o Wi-Fi do console blipa, então um listener ao vivo pode perder a
    janela interessante. A partir do Gate E, cada probe também escreve sua
    saída em /data/gate_log.txt no console (best effort). Este script busca
    esse arquivo após a execução, então o log chega mesmo que toda captura ao
    vivo tenha sido perdida.

    Destino do download: logs\console\gate_log_yyyyMMdd_HHmmss.txt
    Imprime a contagem de linhas, as últimas 30 linhas e o SHA-256 do arquivo.

    Uso:
        powershell -ExecutionPolicy Bypass -File _fetch_console_log.ps1 -Ps4Ip <PS4_IP>
        powershell -ExecutionPolicy Bypass -File _fetch_console_log.ps1 -Ps4Ip <PS4_IP> -RemotePath /data/gate_log.txt -OutDir logs\console

    Códigos de saída:
        0  arquivo baixado
        1  falha de transporte/credencial (console desligado, sem FTP, IP errado, firewall)
        3  o arquivo remoto não existe ainda (probe não rodou ou não escreveu)

    PS4: precisa do GoldHEN rodando com seu servidor FTP (porta padrão 2121, anônimo,
    sem senha). O caminho do lado do PS4 é /data (partição do usuário gravável).
#>
param(
    # IP do PS4 na rede local (exemplo: 192.168.x.x)
    [string]$Ps4Ip = "<PS4_IP>",

    # Porta do FTP do GoldHEN
    [int]$FtpPort = 2121,

    # Arquivo a ser buscado do console
    [string]$RemotePath = "/data/gate_log.txt",

    # Pasta local para as cópias baixadas
    [string]$OutDir = (Join-Path $PSScriptRoot "logs\console"),

    # Quantas linhas finais imprimir
    [int]$TailLines = 30
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

# ... (lógica de conexão FTP, download do arquivo remoto, verificação de SHA-256,
# impressão das últimas linhas)

Write-Host "=== _fetch_console_log.ps1: PS4 $Ps4Ip ===" -ForegroundColor Cyan
Write-Host "Arquivo remoto: $RemotePath" -ForegroundColor Gray
Write-Host "Destino local: $OutDir" -ForegroundColor Gray

# (implementação omitida neste exemplo sanitizado)