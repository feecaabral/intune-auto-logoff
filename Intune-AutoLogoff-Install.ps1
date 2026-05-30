# Intune-AutoLogoff-Install.ps1
# Instala tarefas agendadas locais para fazer logoff automatico de usuarios
# apos 10 minutos de inatividade, a partir dos horarios definidos.
#
# Uso recomendado no Intune:
# - Executar este script usando a conta do sistema: Sim
# - Executar script no contexto do usuario conectado: Nao
# - Executar PowerShell em 64 bits: Sim

[CmdletBinding()]
param(
    [string[]]$StartTimes = @('12:30', '18:40'),
    [int]$IdleMinutes = 10,
    [int]$CheckIntervalSeconds = 30,
    [string]$InstallPath = "$env:ProgramData\IntuneAutoLogoff"
)

$ErrorActionPreference = 'Stop'

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)

    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Execute este script como Administrador ou como SYSTEM pelo Intune.'
    }
}

function Convert-TimeToTaskName {
    param([Parameter(Mandatory)][string]$Time)
    return $Time.Replace(':', '')
}

Assert-Administrator

New-Item -Path $InstallPath -ItemType Directory -Force | Out-Null

$workerPath = Join-Path $InstallPath 'AutoLogoffWorker.ps1'
$logPath = Join-Path $InstallPath 'AutoLogoff.log'

$workerScript = @'
[CmdletBinding()]
param(
    [int]$IdleMinutes = 10,
    [int]$CheckIntervalSeconds = 30,
    [string]$LogPath = "$env:ProgramData\IntuneAutoLogoff\AutoLogoff.log"
)

$ErrorActionPreference = 'SilentlyContinue'

$source = @"
using System;
using System.Runtime.InteropServices;

public static class IdleTimeReader {
    [StructLayout(LayoutKind.Sequential)]
    public struct LASTINPUTINFO {
        public uint cbSize;
        public uint dwTime;
    }

    [DllImport("user32.dll")]
    private static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);

    public static uint GetIdleMilliseconds() {
        LASTINPUTINFO lastInputInfo = new LASTINPUTINFO();
        lastInputInfo.cbSize = (uint)System.Runtime.InteropServices.Marshal.SizeOf(typeof(LASTINPUTINFO));

        if (!GetLastInputInfo(ref lastInputInfo)) {
            return 0;
        }

        return ((uint)Environment.TickCount - lastInputInfo.dwTime);
    }
}
"@

if (-not ('IdleTimeReader' -as [type])) {
    Add-Type -TypeDefinition $source
}

function Write-Log {
    param([Parameter(Mandatory)][string]$Message)

    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    Add-Content -Path $LogPath -Value "$timestamp $Message"
}

function Get-UserSessions {
    $sessions = @()
    $queryOutput = & quser.exe 2>$null

    if (-not $queryOutput) {
        return $sessions
    }

    foreach ($line in ($queryOutput | Select-Object -Skip 1)) {
        $cleanLine = ($line -replace '^\s*>', '').Trim()
        if ([string]::IsNullOrWhiteSpace($cleanLine)) {
            continue
        }

        $match = [regex]::Match($cleanLine, '^(?<user>\S+)\s+(?:(?<session>\S+)\s+)?(?<id>\d+)\s+(?<state>\S+)')
        if ($match.Success) {
            $sessions += [pscustomobject]@{
                UserName = $match.Groups['user'].Value
                SessionId = [int]$match.Groups['id'].Value
                State = $match.Groups['state'].Value
            }
        }
    }

    return $sessions
}

function Invoke-LogoffAllUserSessions {
    $sessions = Get-UserSessions

    if (-not $sessions -or $sessions.Count -eq 0) {
        Write-Log 'Nenhuma sessao de usuario encontrada para logoff.'
        return
    }

    foreach ($session in $sessions) {
        Write-Log "Executando logoff da sessao $($session.SessionId) do usuario $($session.UserName), estado $($session.State)."
        & logoff.exe $session.SessionId /server:localhost 2>$null
    }
}

$idleThresholdMilliseconds = [uint64]($IdleMinutes * 60 * 1000)
Write-Log "Monitor iniciado. Logoff sera executado quando a maquina atingir $IdleMinutes minuto(s) de inatividade."

while ($true) {
    $idleMilliseconds = [uint64][IdleTimeReader]::GetIdleMilliseconds()

    if ($idleMilliseconds -ge $idleThresholdMilliseconds) {
        $idleRoundedMinutes = [math]::Round(($idleMilliseconds / 60000), 1)
        Write-Log "Inatividade detectada: $idleRoundedMinutes minuto(s). Iniciando logoff sem confirmacao."
        Invoke-LogoffAllUserSessions
        break
    }

    Start-Sleep -Seconds $CheckIntervalSeconds
}

Write-Log 'Monitor encerrado.'
'@

Set-Content -Path $workerPath -Value $workerScript -Encoding UTF8 -Force

foreach ($time in $StartTimes) {
    if ($time -notmatch '^\d{1,2}:\d{2}$') {
        throw "Horario invalido: $time. Use o formato HH:mm, por exemplo 12:30."
    }

    $taskName = "IntuneAutoLogoff-$(Convert-TimeToTaskName -Time $time)"
    $taskPath = '\IntuneAutoLogoff\'
    $argument = "-NoProfile -ExecutionPolicy Bypass -File `"$workerPath`" -IdleMinutes $IdleMinutes -CheckIntervalSeconds $CheckIntervalSeconds -LogPath `"$logPath`""

    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argument
    $trigger = New-ScheduledTaskTrigger -Daily -At $time
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet `
        -AllowStartIfOnBatteries `
        -DontStopIfGoingOnBatteries `
        -StartWhenAvailable `
        -MultipleInstances IgnoreNew `
        -ExecutionTimeLimit (New-TimeSpan -Hours 12)

    Register-ScheduledTask `
        -TaskName $taskName `
        -TaskPath $taskPath `
        -Action $action `
        -Trigger $trigger `
        -Principal $principal `
        -Settings $settings `
        -Description "Logoff automatico de todos os usuarios apos $IdleMinutes minuto(s) de inatividade, a partir de $time." `
        -Force | Out-Null
}

"Instalacao concluida. Tarefas criadas para: $($StartTimes -join ', '). Arquivo de log: $logPath"
