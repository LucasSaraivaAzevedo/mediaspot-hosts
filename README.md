# Mediaspot - hosts blocklist

Lista central de domínios a bloquear nos PCs da gráfica **Mediaspot** (posto do Zé e da Rita), aplicada ao ficheiro `hosts` do Windows.

## Como usar

1. **Edita a lista** em [`blocklist.hosts`](blocklist.hosts) — um domínio por linha (podes escrever só `exemplo.com`). Grava aqui no GitHub.
2. **Aplica em cada PC**: abre uma PowerShell **como Administrador** e corre:
   ```powershell
   powershell -ExecutionPolicy Bypass -File C:\ProgramData\Mediaspot\Update-MediaspotHosts.ps1
   ```
   O script descarrega esta lista e reescreve só o bloco `MEDIASPOT` do `hosts` (não mexe no resto). Correr várias vezes não duplica nada.

## Desativar

Para remover o bloqueio (limpa o bloco Mediaspot do `hosts`):
```powershell
powershell -ExecutionPolicy Bypass -File C:\ProgramData\Mediaspot\Update-MediaspotHosts.ps1 -Remove
```

## Notas

- Bloquear um domínio bloqueia-o para **todo o PC** (todos os browsers e apps).
- O script faz backup do `hosts` antes de escrever (`hosts.mediaspot.bak`) e regista tudo em `C:\ProgramData\Mediaspot\hosts-sync.log`.
- Repositório **público** para que os PCs consigam descarregar a lista sem token.
