# Intune Auto Logoff

Script PowerShell para Microsoft Intune que configura logoff automatico de usuarios conectados em computadores Windows apos um periodo de inatividade.

## Objetivo

Este projeto foi criado para um cenario corporativo em que computadores compartilhados precisam encerrar sessoes automaticamente em horarios definidos, reduzindo risco de sessoes abertas fora do expediente ou em periodos de troca de turno.

Por padrao, o script configura dois horarios:

- 12:30
- 18:40

A partir desses horarios, se o computador ficar 10 minutos sem atividade, todas as sessoes de usuario conectadas sao encerradas sem solicitacao de confirmacao.

## Como Funciona

O script principal instala uma estrutura local em:

```text
C:\ProgramData\IntuneAutoLogoff
```

Depois cria tarefas agendadas do Windows executadas como `SYSTEM`. Essas tarefas iniciam um monitor de inatividade nos horarios configurados. Quando o tempo de inatividade atinge o limite definido, o script executa logoff de todas as sessoes de usuario encontradas no computador.

## Arquivo Principal

```text
scripts/Intune-AutoLogoff-Install.ps1
```

## Configuracao Recomendada no Intune

Use como **script de plataforma** do Intune:

- Executar usando a conta do sistema: `Sim`
- Executar no contexto do usuario conectado: `Nao`
- Executar PowerShell em 64 bits: `Sim`

## Teste Local

Para testar em um computador antes de publicar no Intune, abra o PowerShell como Administrador e execute:

```powershell
.\scripts\Intune-AutoLogoff-Install.ps1 -StartTimes @('21:12') -IdleMinutes 1
```

Altere `21:12` para alguns minutos depois do horario atual. Nesse exemplo, apos o horario definido, se houver 1 minuto de inatividade, o logoff sera executado.

> Feche arquivos e aplicativos importantes antes de testar. O logoff encerra a sessao sem confirmacao.

## Verificar Tarefas Criadas

```powershell
Get-ScheduledTask -TaskPath "\IntuneAutoLogoff\"
```

## Remover Apos Teste

```powershell
Get-ScheduledTask -TaskPath "\IntuneAutoLogoff\" | Unregister-ScheduledTask -Confirm:$false
Remove-Item "C:\ProgramData\IntuneAutoLogoff" -Recurse -Force
```

## Personalizacao

Os parametros principais sao:

```powershell
-StartTimes @('12:30', '18:40')
-IdleMinutes 10
-CheckIntervalSeconds 30
```

Exemplo:

```powershell
.\scripts\Intune-AutoLogoff-Install.ps1 -StartTimes @('12:00', '18:00') -IdleMinutes 5
```

## Observacoes

- O script deve ser executado com privilegios administrativos ou como `SYSTEM`.
- O log fica em `C:\ProgramData\IntuneAutoLogoff\AutoLogoff.log`.
- O comportamento foi desenhado para ambientes Windows gerenciados pelo Microsoft Intune.

