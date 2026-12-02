<#
.SYNOPSIS
  Instala el APK del mod en el Chromecast con Google TV por ADB (PLAN.md, sección 6).

.DESCRIPTION
  - Si no se pasa -Device, busca entre los dispositivos ADB el que tenga el nombre interno -Codename
    (por defecto "sabrina", el Chromecast con Google TV). Si no está conectado, prueba a conectar los
    servicios mDNS _adb-tls-connect._tcp. Así se ignoran otros dispositivos (p. ej. un teléfono).
  - Si no se pasa -Apk, usa el APK más reciente de out\ (debug, o release con -Release).
  - Instala con "install -r" (conserva los datos si la firma coincide) y muestra los paquetes limelight.
#>
[CmdletBinding()]
param(
    [string]$Device,
    [string]$Apk,
    [switch]$Release,
    [string]$Codename = 'sabrina',
    [string]$SdkDir   = (Join-Path $env:LOCALAPPDATA 'Android\Sdk')
)

$ErrorActionPreference = 'Stop'
function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }

$Root = Split-Path $PSScriptRoot -Parent
$adb  = Join-Path $SdkDir 'platform-tools\adb.exe'
if (-not (Test-Path $adb)) { throw "No se encontró adb en $adb" }

function Get-AdbDevices {
    # Devuelve objetos { Serial; Codename } de "adb devices -l", solo los que están en estado "device".
    & $adb devices -l | Select-Object -Skip 1 | ForEach-Object {
        if ($_ -match '^(\S+)\s+device\b.*\bdevice:(\S+)') { [pscustomobject]@{ Serial = $Matches[1]; Codename = $Matches[2] } }
    }
}

# ---------------------------------------------------------------- Dispositivo
if (-not $Device) {
    $found = @(Get-AdbDevices | Where-Object Codename -eq $Codename)
    if (-not $found) {
        Write-Step "No hay ningún '$Codename' conectado; probando servicios mDNS"
        & $adb mdns services | ForEach-Object {
            if ($_ -match '_adb-tls-connect\._tcp\s+(\S+:\d+)') { & $adb connect $Matches[1] | Out-Host }
        }
        $found = @(Get-AdbDevices | Where-Object Codename -eq $Codename)
    }
    if (-not $found) { throw "No se encontró ningún dispositivo '$Codename'. Revisa la depuración inalámbrica (PLAN.md, sección 10)." }
    # El mismo Chromecast puede aparecer dos veces (IP:puerto y nombre mDNS): preferir IP:puerto.
    $Device = ($found | Sort-Object { $_.Serial -notmatch '^\d+\.\d+\.\d+\.\d+:\d+$' } | Select-Object -First 1).Serial
}
Write-Step "Dispositivo: $Device"

# ---------------------------------------------------------------- APK
if (-not $Apk) {
    $kind = if ($Release) { 'release' } else { 'debug' }
    $Apk = Get-ChildItem (Join-Path $Root 'out') -Filter "*-$kind.apk" -ErrorAction SilentlyContinue |
           Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
    if (-not $Apk) { throw "No hay ningún APK *-$kind.apk en out\. Ejecuta scripts\build.ps1" }
}
Write-Step "APK: $Apk"

# ---------------------------------------------------------------- Instalación
& $adb -s $Device install -r $Apk
if ($LASTEXITCODE -ne 0) { throw "adb install terminó con código $LASTEXITCODE" }

Write-Step 'Paquetes limelight en el dispositivo'
& $adb -s $Device shell pm list packages | Where-Object { $_ -match 'limelight' }
