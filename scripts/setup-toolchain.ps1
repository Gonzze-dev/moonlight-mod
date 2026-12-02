<#
.SYNOPSIS
  Prepara el entorno para compilar Moonlight Android en Windows (PLAN.md, sección 2).

.DESCRIPTION
  Idempotente: si algo ya está instalado y en la versión correcta, no lo vuelve a descargar.
  1. JDK 17 (Temurin, ZIP) en $JdkDir. Verifica el SHA-256 que publica Adoptium.
  2. Acepta las licencias del SDK de Android.
  3. Instala con sdkmanager los paquetes que falten (NDK y plataforma).
  4. Muestra las versiones finales.
  No modifica variables de entorno del sistema: JAVA_HOME se fija solo para este proceso.
#>
[CmdletBinding()]
param(
    [string]$JdkDir      = (Join-Path $env:USERPROFILE 'tools\jdk-17'),
    [string]$SdkDir      = (Join-Path $env:LOCALAPPDATA 'Android\Sdk'),
    [string]$NdkVersion  = '29.0.14206865',
    [string[]]$Platforms = @('android-37.0')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'   # Invoke-WebRequest es muy lento con la barra de progreso

function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }

# ---------------------------------------------------------------- 1. JDK 17
$javaExe = Join-Path $JdkDir 'bin\java.exe'
$haveJdk = $false
if (Test-Path $javaExe) {
    $ver = (& $javaExe -version 2>&1 | Select-Object -First 1) -as [string]
    if ($ver -match '"17\.') { $haveJdk = $true; Write-Step "JDK 17 ya instalado: $ver" }
    else { Write-Warning "Hay un JDK en $JdkDir pero no es 17 ($ver). Se reemplaza." }
}
if (-not $haveJdk) {
    Write-Step 'Buscando el último Temurin 17 (Windows x64, ZIP)'
    $api   = 'https://api.adoptium.net/v3/assets/latest/17/hotspot?os=windows&architecture=x64&image_type=jdk&vendor=eclipse'
    $asset = (Invoke-RestMethod $api) | Select-Object -First 1
    $pkg   = $asset.binary.package
    Write-Host "    $($asset.release_name)  $($pkg.name)  $([math]::Round($pkg.size/1MB)) MB"

    # Descarga y extracción en una carpeta temporal nueva y vacía.
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("jdk17-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        $zip = Join-Path $tmp $pkg.name
        Write-Step 'Descargando JDK'
        Invoke-WebRequest -Uri $pkg.link -OutFile $zip -UseBasicParsing
        $hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($hash -ne $pkg.checksum.ToLowerInvariant()) {
            throw "SHA-256 no coincide. Esperado $($pkg.checksum), obtenido $hash"
        }
        Write-Host '    SHA-256 verificado'

        Write-Step "Extrayendo en $JdkDir"
        $extract = Join-Path $tmp 'x'
        Expand-Archive -Path $zip -DestinationPath $extract
        $inner = Get-ChildItem $extract -Directory | Select-Object -First 1   # p. ej. jdk-17.0.21.1+2
        if (-not (Test-Path (Join-Path $inner.FullName 'bin\java.exe'))) { throw 'El ZIP no tiene la estructura esperada' }
        if (Test-Path $JdkDir) { Remove-Item $JdkDir -Recurse -Force }
        New-Item -ItemType Directory -Path (Split-Path $JdkDir) -Force | Out-Null
        Move-Item $inner.FullName $JdkDir
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
$env:JAVA_HOME = $JdkDir
$env:Path      = "$JdkDir\bin;$env:Path"

# ---------------------------------------------------------------- 2. sdkmanager
if (-not (Test-Path $SdkDir)) { throw "No existe el SDK de Android en $SdkDir" }
$sdkmanager = Join-Path $SdkDir 'cmdline-tools\latest\bin\sdkmanager.bat'
if (-not (Test-Path $sdkmanager)) {
    $sdkmanager = Get-ChildItem (Join-Path $SdkDir 'cmdline-tools') -Recurse -Filter sdkmanager.bat -ErrorAction SilentlyContinue |
                  Select-Object -First 1 -ExpandProperty FullName
    if (-not $sdkmanager) { throw "No se encontró sdkmanager.bat en $SdkDir\cmdline-tools" }
}
Write-Step "sdkmanager: $sdkmanager"

Write-Step 'Aceptando licencias del SDK'
(1..30 | ForEach-Object { 'y' }) | & $sdkmanager --sdk_root="$SdkDir" --licenses | Out-Null

# ---------------------------------------------------------------- 3. Paquetes
$wanted = @("ndk;$NdkVersion") + ($Platforms | ForEach-Object { "platforms;$_" })
# @(...) para que siga siendo un array aunque falte un solo paquete (si no, el splat pasa caracteres sueltos).
$missing = @(foreach ($p in $wanted) {
    $rel = ($p -replace ';', '\')
    if (Test-Path (Join-Path $SdkDir "$rel\source.properties")) { Write-Host "    ya está: $p" } else { $p }
})
if ($missing) {
    Write-Step "Instalando: $($missing -join ', ')"
    & $sdkmanager --sdk_root="$SdkDir" @missing
    if ($LASTEXITCODE -ne 0) { throw "sdkmanager terminó con código $LASTEXITCODE" }
}

# ---------------------------------------------------------------- 4. Verificación
Write-Step 'Versiones'
& $javaExe -version 2>&1 | ForEach-Object { "    $_" }
$ndkProps = Join-Path $SdkDir "ndk\$NdkVersion\source.properties"
if (-not (Test-Path $ndkProps)) { throw "Falta el NDK $NdkVersion" }
$ndkRev = (Select-String -Path $ndkProps -Pattern '^Pkg.Revision\s*=\s*(.+)$').Matches[0].Groups[1].Value
Write-Host "    NDK $ndkRev"
foreach ($pl in $Platforms) {
    $pp = Join-Path $SdkDir "platforms\$pl\source.properties"
    if (-not (Test-Path $pp)) { throw "Falta la plataforma $pl" }
    $api = (Select-String -Path $pp -Pattern '^AndroidVersion.ApiLevel\s*=\s*(.+)$').Matches[0].Groups[1].Value
    Write-Host "    platforms;$pl (API $api)"
}
Write-Host 'Entorno listo.' -ForegroundColor Green
