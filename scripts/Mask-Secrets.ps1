# !Powershell
# Скрипт очищает секреты из сохраненных файлов конфигурации OpenWrt

param(
	[Parameter( Position = 0 )][string] $deviceName
)

[string] $ThisScriptPath = $MyInvocation.MyCommand.Path
. $( Join-Path -Path "$( $MyInvocation.MyCommand.Path |Split-Path -parent )" -ChildPath "common.ps1" )

$config = getConfig $deviceName
$deviceName = $config.projectName
$projectPath = getProject $deviceName

$scriptDir = $MyInvocation.MyCommand.Path |Split-Path -parent
$pyScript = Join-Path $scriptDir "mask-secrets.py"

python $pyScript "$projectPath" "$deviceName"
