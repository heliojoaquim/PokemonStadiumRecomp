<#
.SYNOPSIS
    Envia PKGs para o PS4 via FTP (GoldHEN FTP, porta 2121).

.DESCRIPTION
    Dois modos:

    1. Build mode (usar no final do script que gera o PKG):
        powershell -ExecutionPolicy Bypass -File _send_pkg_to_ps4.ps1 -PkgPath "output\App.pkg" -Ps4Ip 192.168.0.17

    2. Watch mode (fica monitorando a pasta output e envia todo PKG novo;
       reenvia automaticamente se o arquivo mudar de tamanho):
        powershell -ExecutionPolicy Bypass -File _send_pkg_to_ps4.ps1 -Watch -Ps4Ip 192.168.0.17

    PS4: precisa do GoldHEN rodando com o servidor FTP ativo (padrao: porta 2121).
    Destino padrao no PS4: /data/pkg/ (pasta que o Instalador de PKGs enxerga).

    Descobrir o IP do console: PS4 > Configuracoes > Rede > Exibir estado da
    conexao (endereco IP). O FTP do GoldHEN sobe junto com o GoldHEN (carregue
    o exploit no browser apos cada boot completo); nao ha login/senha por padrao.

    Nunca envia arquivo parcial: so despacha apos tamanho + mtime estaveis
    durante -StableMs e abertura exclusiva bem-sucedida (tambem cobre o caso
    do gerador gravar em outro disco e copiar para ca depois).
#>
param(
    # Caminho de um .pkg especifico (build mode)
    [string]$PkgPath,

    # Pasta para monitorar (watch mode)
    [string]$WatchDir = (Join-Path $PSScriptRoot "output"),

    [switch]$Watch,

    # IP do PS4 na rede local
    [string]$Ps4Ip = "192.168.1.10",

    # Porta do GoldHEN FTP
    [int]$FtpPort = 2121,

    # Pasta de destino no PS4
    [string]$RemoteDir = "/data/pkg/",

    # Quanto tempo (ms) tamanho+mtime precisam ficar constantes antes de enviar
    [int]$StableMs = 3000,

    # Segundos entre varreduras no watch mode
    [int]$PollSec = 3,

    # Segundos totais de watch mode (0 = ate Ctrl+C); util para testes
    [int]$RunSec = 0,

    # Numero de tentativas de envio (1 = sem retry; util contra micro-queda de Wi-Fi)
    [int]$Retry = 1,

    # Segundos de cooldown entre tentativas
    [int]$RetryCooldownSec = 90
)

$ErrorActionPreference = "Stop"

function Wait-PkgStable {
    param([string]$Path, [int]$StableMs)
    # Estavel = tamanho e mtime constantes durante a janela inteira + abertura
    # exclusiva OK. A abertura exclusiva (share=None) falha enquanto qualquer
    # outro processo tem o arquivo aberto para escrita - incluindo copiadores
    # que pre-alocam tamanho final em outro disco e copiam por cima.
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $lastSize = -1L
    $lastMtime = [datetime]::MinValue
    while ($true) {
        try {
            $item  = Get-Item -LiteralPath $Path -ErrorAction Stop
            $size  = $item.Length
            $mtime = $item.LastWriteTimeUtc
        } catch {
            Start-Sleep -Milliseconds 300; $sw.Restart(); $lastSize = -1; continue
        }
        try {
            $fs = [IO.File]::Open($Path, 'Open', 'Read', 'None')
            $fs.Close()
        } catch {
            Start-Sleep -Milliseconds 300; $sw.Restart(); $lastSize = -1; continue
        }
        if ($size -ne $lastSize -or $mtime -ne $lastMtime) {
            $lastSize = $size; $lastMtime = $mtime
            Start-Sleep -Milliseconds 400
            $sw.Restart()
            continue
        }
        if ($sw.ElapsedMilliseconds -ge $StableMs) { return }
        Start-Sleep -Milliseconds 400
    }
}

function Send-PkgToFtp {
    param([string]$Path)
    $name  = [IO.Path]::GetFileName($Path)
    $size  = (Get-Item -LiteralPath $Path).Length
    $sizeMb = [math]::Round($size / 1MB, 1)
    $uri   = "ftp://$Ps4Ip`:$FtpPort$RemoteDir$name"

    Write-Host "Enviando $name ($sizeMb MB) -> $uri ..." -ForegroundColor Cyan
    $t = [Diagnostics.Stopwatch]::StartNew()

    try {
        # Confere se a pasta de destino existe; cria se nao existir
        $check = [Net.FtpWebRequest]::Create("ftp://$Ps4Ip`:$FtpPort$RemoteDir")
        $check.Method = [Net.WebRequestMethods+Ftp]::ListDirectory
        $check.UseBinary = $true
        $check.Timeout = 5000
        try { $check.GetResponse().Close() | Out-Null }
        catch {
            Write-Host "  /data/pkg/ nao existe no PS4, criando..." -ForegroundColor Yellow
            $mk = [Net.FtpWebRequest]::Create("ftp://$Ps4Ip`:$FtpPort$RemoteDir")
            $mk.Method = [Net.WebRequestMethods+Ftp]::MakeDirectory
            $mk.Timeout = 5000
            try { $mk.GetResponse().Close() | Out-Null }
            catch { throw "nao foi possivel criar /data/pkg/ no PS4" }
        }

        # Re-checagem final de tamanho (fecha a janela entre o wait e o upload)
        $sizeNow = (Get-Item -LiteralPath $Path).Length
        if ($sizeNow -ne $size) { throw "PKG mudou de tamanho durante o envio ($size -> $sizeNow); deixe o gerador terminar" }

        # Envia o arquivo
        $req = [Net.FtpWebRequest]::Create($uri)
        $req.Method = [Net.WebRequestMethods+Ftp]::UploadFile
        $req.UseBinary = $true
        $req.UsePassive = $true   # o canal de dados e uma conexao de ENTRADA no PC
        $req.Timeout = -1         # PKGs grandes podem demorar
        $req.ReadWriteTimeout = 15000
        $req.ContentLength = $sizeNow

        $rs = $req.GetRequestStream()
        $fs = [IO.File]::OpenRead($Path)
        $buf = New-Object byte[] (1MB)
        try {
            while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) { $rs.Write($buf, 0, $n) }
        } finally {
            $fs.Close(); $rs.Close()
        }

        $resp = $req.GetResponse()
        $resp.Close()
        $t.Stop()
        Write-Host ("  OK: {0} enviado em {1:mm\:ss}" -f $name, $t.Elapsed) -ForegroundColor Green
        return $true
    } catch {
        $ex = $_.Exception
        $msgs = @($ex.Message)
        while ($ex.InnerException) { $ex = $ex.InnerException; $msgs += $ex.Message }
        $all = ($msgs -join " | ")
        Write-Host "  FALHOU: $all" -ForegroundColor Red

        $cause = switch -Regex ($all) {
            '(?i)530|login|credentials'    { "credenciais FTP recusadas (GoldHEN padrao: anonymous - verifique plugins de FTP)" }
            '(?i)10061|refused|recusada'   { "nada escutando na porta ${FtpPort}: GoldHEN sem FTP ativo ou console reiniciado sem recarregar o HEN" }
            '(?i)10060|10065|timed? ?out|unreachable|esgotado' { "PS4 desligado, IP $Ps4Ip errado, ou firewall descartando pacotes" }
            '(?i)550'                      { "caminho remoto invalido: $RemoteDir no PS4" }
            'PKG mudou de tamanho'         { "o gerador ainda estava gravando o arquivo" }
            default                        { "PS4 desligado, GoldHEN sem FTP ativo, IP errado, ou firewall do PC bloqueando a porta ${FtpPort} (o canal passivo do FTP e uma conexao de ENTRADA no PC)" }
        }
        Write-Host "  Causa provavel: $cause" -ForegroundColor Yellow
        return $false
    }
}

# ---------------------------------------------------------------- build mode
if (-not $Watch) {
    if ([string]::IsNullOrWhiteSpace($PkgPath)) {
        Write-Host "Uso: -PkgPath <arquivo.pkg>   ou   -Watch (monitora $WatchDir)" -ForegroundColor Yellow
        exit 1
    }
    if (-not (Test-Path -LiteralPath $PkgPath)) { throw "PKG nao encontrado: $PkgPath" }
    Wait-PkgStable -Path $PkgPath -StableMs $StableMs
    $ok = $false
    for ($attempt = 1; $attempt -le $Retry; $attempt++) {
        if ($attempt -gt 1) {
            Write-Host "retry $attempt/$Retry apos ${RetryCooldownSec}s de cooldown..." -ForegroundColor Yellow
            Start-Sleep -Seconds $RetryCooldownSec
        }
        $ok = Send-PkgToFtp -Path $PkgPath
        if ($ok) { break }
    }
    if ($ok) { exit 0 } else { exit 1 }
}

# ---------------------------------------------------------------- watch mode
if (-not (Test-Path -LiteralPath $WatchDir)) {
    New-Item -ItemType Directory -Path $WatchDir -Force | Out-Null
    Write-Host "Pasta criada: $WatchDir" -ForegroundColor Yellow
}

$WatchDir = (Resolve-Path -LiteralPath $WatchDir).Path
$sent = @{}   # caminho -> tamanho da ultima tentativa bem-sucedida
Write-Host "Monitorando $WatchDir (poll ${PollSec}s) | destino ${Ps4Ip}:${FtpPort}${RemoteDir}" -ForegroundColor Cyan
Write-Host "Ctrl+C para parar." -ForegroundColor DarkGray

$runSw = [Diagnostics.Stopwatch]::StartNew()
while ($true) {
    foreach ($pkg in Get-ChildItem -Path $WatchDir -Recurse -Filter *.pkg -File -ErrorAction SilentlyContinue) {
        if (-not $sent.ContainsKey($pkg.FullName) -or $sent[$pkg.FullName] -ne $pkg.Length) {
            Wait-PkgStable -Path $pkg.FullName -StableMs $StableMs
            if (Send-PkgToFtp -Path $pkg.FullName) {
                $sent[$pkg.FullName] = (Get-Item -LiteralPath $pkg.FullName).Length
            }
        }
    }
    if ($RunSec -gt 0 -and $runSw.Elapsed.TotalSeconds -ge $RunSec) {
        Write-Host "Watch mode: tempo esgotado ($RunSec s), encerrando." -ForegroundColor DarkGray
        break
    }
    Start-Sleep -Seconds $PollSec
}
