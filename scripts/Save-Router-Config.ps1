# !Powershell
# Скрипт сохраняет текущую конфигурацию роутера и маскирует секреты

param(
	[Parameter( Position = 0 )][string] $deviceName
)

[string] $ThisScriptPath = $MyInvocation.MyCommand.Path
. $( Join-Path -Path "$( $MyInvocation.MyCommand.Path |Split-Path -parent )" -ChildPath "common.ps1" )

$config = getConfig $deviceName
$deviceName = $config.projectName
$projectPath = getProject $deviceName
$scriptDir = $MyInvocation.MyCommand.Path |Split-Path -parent

Write-Output "=== 1. Сохранение конфигурации UCI ==="
& ( Join-Path $scriptDir "Get-uci-Config.ps1" ) $deviceName

Write-Output "=== 2. Сохранение конфигурации /etc и статуса пакетов ==="
& ( Join-Path $scriptDir "Get-etc-Config.ps1" ) $deviceName

Write-Output "=== 3. Сохранение списка установленных пакетов opkg ==="
& ( Join-Path $scriptDir "Get-opkg-list-installed.ps1" ) $deviceName

Write-Output "=== 4. Исключение секретов ==="
& ( Join-Path $scriptDir "Mask-Secrets.ps1" ) $deviceName

Write-Output "=== Готово: конфигурация роутера $deviceName сохранена без секретов ==="
