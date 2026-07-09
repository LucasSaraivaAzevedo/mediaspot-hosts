<#
    Update-MediaspotHosts.ps1
    -------------------------------------------------------------------
    Aplica a blocklist da Mediaspot (mantida no GitHub) ao ficheiro
    hosts do Windows, de forma idempotente.

      Lista (edita aqui):
      https://github.com/LucasSaraivaAzevedo/mediaspot-hosts/blob/main/blocklist.hosts

    O que faz:
      1. Descarrega a lista do GitHub (sem cache).
      2. Normaliza cada dominio para "0.0.0.0 <dominio>".
      3. Substitui SO o bloco entre os marcadores MEDIASPOT no hosts,
         preservando tudo o resto. Correr varias vezes nao duplica.
      4. Faz backup do hosts antes de escrever e limpa a cache de DNS.

    Uso (numa consola PowerShell COMO ADMINISTRADOR):
      powershell -ExecutionPolicy Bypass -File C:\ProgramData\Mediaspot\Update-MediaspotHosts.ps1

    Para desactivar tudo (remover o bloco Mediaspot do hosts):
      ... Update-MediaspotHosts.ps1 -Remove
#>
[CmdletBinding()]
param(
    # Repositorio da lista (publico). Por defeito resolve sempre o ultimo
    # commit de 'main' e descarrega a versao imutavel desse commit, para
    # nunca apanhar a cache antiga do raw.githubusercontent.
    [string]$Owner  = 'LucasSaraivaAzevedo',
    [string]$Repo   = 'mediaspot-hosts',
    [string]$Branch = 'main',
    [string]$File   = 'blocklist.hosts',
    # Override directo do URL da lista (usado para testes com commit fixo).
    # Se indicado, ignora a resolucao de SHA acima.
    [string]$ListUrl,
    [switch]$Remove
)

$ErrorActionPreference = 'Stop'
$MarkerStart = '# >>> MEDIASPOT BLOCKLIST (auto - edita em github.com/LucasSaraivaAzevedo/mediaspot-hosts) >>>'
$MarkerEnd   = '# <<< MEDIASPOT BLOCKLIST <<<'
$HostsPath   = "$env:WinDir\System32\drivers\etc\hosts"
$LogDir      = 'C:\ProgramData\Mediaspot'
$LogPath     = Join-Path $LogDir 'hosts-sync.log'

function Clear-ReadOnly([string]$path) {
    if (Test-Path $path) {
        $it = Get-Item $path -Force
        if ($it.Attributes -band [IO.FileAttributes]::ReadOnly) {
            Set-ItemProperty -Path $path -Name IsReadOnly -Value $false
        }
    }
}

function Write-Log([string]$msg) {
    $line = "{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    Write-Host $line
    try {
        if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
        Add-Content -Path $LogPath -Value $line -Encoding UTF8
    } catch { }
}

# --- 1. Verificar privilegios de administrador -----------------------------
$isAdmin = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()
    ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Log 'ERRO: e preciso correr como Administrador (o hosts so se edita com privilegios elevados).'
    throw 'Corre este script numa PowerShell "Executar como administrador".'
}

# --- 2. Ler o hosts actual e remover qualquer bloco Mediaspot anterior -----
if (-not (Test-Path $HostsPath)) { Set-Content -Path $HostsPath -Value '' -Encoding ASCII }
Clear-ReadOnly $HostsPath   # o hosts costuma vir com atributo ReadOnly (proteccao anti-tamper)
$original = Get-Content -Path $HostsPath -Encoding UTF8
$kept = New-Object System.Collections.Generic.List[string]
$inBlock = $false
foreach ($l in $original) {
    if ($l -eq $MarkerStart) { $inBlock = $true;  continue }
    if ($l -eq $MarkerEnd)   { $inBlock = $false; continue }
    if (-not $inBlock)       { $kept.Add($l) }
}
# tirar linhas em branco a mais no fim
while ($kept.Count -gt 0 -and [string]::IsNullOrWhiteSpace($kept[$kept.Count-1])) {
    $kept.RemoveAt($kept.Count-1)
}

# --- Modo -Remove: escreve so o hosts sem o bloco e termina ----------------
if ($Remove) {
    Copy-Item $HostsPath "$HostsPath.mediaspot.bak" -Force
    Set-Content -Path $HostsPath -Value $kept -Encoding ASCII
    ipconfig /flushdns | Out-Null
    Write-Log 'Bloco MEDIASPOT removido do hosts (modo -Remove).'
    return
}

# --- 3. Descarregar a lista do GitHub (versao imutavel, sem cache) ---------
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ua = @{ 'User-Agent' = 'mediaspot-hosts-sync'; 'Cache-Control' = 'no-cache'; 'Pragma' = 'no-cache' }
try {
    if ($ListUrl) {
        $url = $ListUrl
    } else {
        # Resolve o SHA do ultimo commit de $Branch e usa o raw fixado a esse
        # commit -> nunca apanha a cache do CDN (o raw de 'main' fica ate ~5min preso).
        $api = "https://api.github.com/repos/$Owner/$Repo/commits/$Branch"
        $sha = (Invoke-RestMethod -Uri $api -Headers $ua -TimeoutSec 30).sha
        $url = "https://raw.githubusercontent.com/$Owner/$Repo/$sha/$File"
    }
    Write-Log "A descarregar lista: $url"
    $raw = (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 30 -Headers $ua).Content
} catch {
    Write-Log "ERRO ao descarregar a lista: $($_.Exception.Message). hosts NAO alterado."
    throw
}

# --- 4. Normalizar dominios -> "0.0.0.0 <dominio>" -------------------------
$entries = New-Object System.Collections.Generic.List[string]
foreach ($line in ($raw -split "`r?`n")) {
    $t = $line.Trim()
    if ($t -eq '' -or $t.StartsWith('#')) { continue }
    if ($t -match '^\s*(0\.0\.0\.0|127\.0\.0\.1)\s+\S') {
        $entries.Add($t)                          # ja e uma linha hosts completa
    } else {
        $dom = ($t -split '\s+')[0]
        $entries.Add("0.0.0.0 $dom")
    }
}
Write-Log ("Dominios a bloquear: {0}" -f $entries.Count)

# --- 5. Reconstruir e escrever o hosts -------------------------------------
$out = New-Object System.Collections.Generic.List[string]
$kept | ForEach-Object { $out.Add($_) }
$out.Add('')
$out.Add($MarkerStart)
$out.Add(("# Actualizado: {0}  ({1} dominios)" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $entries.Count))
$entries | ForEach-Object { $out.Add($_) }
$out.Add($MarkerEnd)

Copy-Item $HostsPath "$HostsPath.mediaspot.bak" -Force
Set-Content -Path $HostsPath -Value $out -Encoding ASCII
ipconfig /flushdns | Out-Null
Write-Log ("OK: hosts actualizado com {0} dominios. Backup em {1}.mediaspot.bak" -f $entries.Count, $HostsPath)
