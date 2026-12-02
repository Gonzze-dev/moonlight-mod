<#
.SYNOPSIS
  Aplica los parches de patches\ sobre upstream\, compila Moonlight y copia el APK a out\ (PLAN.md, secciones 5 y 9).

.DESCRIPTION
  - Sin parámetros: build debug (nonRoot), paquete com.limelight.debug.
  - Con -Release: build release firmada (nonRoot), paquete com.limelight.unofficial.
    Necesita la clave en -Keystore y las contraseñas en las variables de entorno
    MLMOD_STORE_PASS y MLMOD_KEY_PASS. Las contraseñas nunca se escriben en disco.
  -ExtraPatches agrega parches opcionales después de los de patches\ (p. ej. patches\diagnostics\*.patch).
  Al terminar (bien o mal) revierte los parches para dejar el submódulo limpio.
#>
[CmdletBinding()]
param(
    [switch]$Release,
    [string[]]$ExtraPatches = @(),
    [string]$JdkDir   = (Join-Path $env:USERPROFILE 'tools\jdk-17'),
    [string]$SdkDir   = (Join-Path $env:LOCALAPPDATA 'Android\Sdk'),
    [string]$Keystore = (Join-Path $env:USERPROFILE '.keystores\moonlight-mod.jks'),
    [string]$KeyAlias = 'moonlight-mod'
)

$ErrorActionPreference = 'Stop'
function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Invoke-Git { & git -C $Upstream @args; if ($LASTEXITCODE -ne 0) { throw "git $args terminó con código $LASTEXITCODE" } }

$Root     = Split-Path $PSScriptRoot -Parent
$Upstream = Join-Path $Root 'upstream'
$OutDir   = Join-Path $Root 'out'
$variant  = if ($Release) { 'Release' } else { 'Debug' }

# ---------------------------------------------------------------- Entorno
if (-not (Test-Path (Join-Path $JdkDir 'bin\java.exe'))) { throw "No hay JDK en $JdkDir. Ejecuta scripts\setup-toolchain.ps1" }
if (-not (Test-Path $SdkDir)) { throw "No existe el SDK de Android en $SdkDir" }
$env:JAVA_HOME        = $JdkDir
$env:ANDROID_HOME     = $SdkDir
$env:ANDROID_SDK_ROOT = $SdkDir
$env:Path             = "$JdkDir\bin;$env:Path"

if ($Release) {
    if (-not (Test-Path $Keystore)) { throw "No existe la clave $Keystore. Ejecuta scripts\new-keystore.ps1 (PLAN.md, sección 9)" }
    $storePass = $env:MLMOD_STORE_PASS
    $keyPass   = $env:MLMOD_KEY_PASS
    $passFile  = "$Keystore.pass.dpapi"
    if ((-not $storePass -or -not $keyPass) -and (Test-Path $passFile)) {
        # Contraseña guardada por new-keystore.ps1, cifrada con DPAPI (PKCS12: la misma para almacén y clave)
        $plain = [System.Net.NetworkCredential]::new('', (Get-Content $passFile | ConvertTo-SecureString)).Password
        if (-not $storePass) { $storePass = $plain }
        if (-not $keyPass)   { $keyPass   = $plain }
    }
    if (-not $storePass -or -not $keyPass) { throw "Faltan MLMOD_STORE_PASS/MLMOD_KEY_PASS y no existe $passFile" }
}

# ---------------------------------------------------------------- Submódulo
Write-Step 'Actualizando submódulos de upstream'
Invoke-Git submodule update --init --recursive

$dirty = & git -C $Upstream status --porcelain
if ($dirty) { throw "upstream\ tiene cambios sin confirmar; no se compila para no pisarlos:`n$($dirty -join "`n")" }

# local.properties (ignorado por upstream): sdk.dir con las barras escapadas
$localProps = Join-Path $Upstream 'local.properties'
if (-not (Test-Path $localProps)) {
    $escaped = $SdkDir.Replace('\', '\\').Replace(':', '\:')
    Set-Content -Path $localProps -Value "sdk.dir=$escaped" -Encoding ascii
    Write-Host "    creado local.properties (sdk.dir=$escaped)"
}

# ---------------------------------------------------------------- Parches
$patches = @(Get-ChildItem (Join-Path $Root 'patches') -Filter *.patch | Sort-Object Name)
if (-not $patches) { throw 'No hay parches en patches\' }
foreach ($extra in $ExtraPatches) {
    $patches += @(Get-Item (Resolve-Path $extra))
}
Write-Step "Comprobando $($patches.Count) parche(s)"
Invoke-Git apply --check @($patches.FullName)

try {
    Write-Step 'Aplicando parches'
    Invoke-Git apply @($patches.FullName)
    $patches | ForEach-Object { Write-Host "    $($_.Name)" }

    # ------------------------------------------------------------ Compilación
    $task = "assembleNonRoot$variant"
    # Firma: propiedades android.injected.* como variables ORG_GRADLE_PROJECT_* (equivalen a -P),
    # así las contraseñas no quedan en la línea de comandos. Se borran al terminar.
    $signingVars = @{}
    if ($Release) {
        $signingVars = @{
            'ORG_GRADLE_PROJECT_android.injected.signing.store.file'     = $Keystore
            'ORG_GRADLE_PROJECT_android.injected.signing.store.password' = $storePass
            'ORG_GRADLE_PROJECT_android.injected.signing.key.alias'      = $KeyAlias
            'ORG_GRADLE_PROJECT_android.injected.signing.key.password'   = $keyPass
        }
    }
    Write-Step "gradlew $task"
    Push-Location $Upstream
    try {
        foreach ($k in $signingVars.Keys) { [Environment]::SetEnvironmentVariable($k, $signingVars[$k], 'Process') }
        & .\gradlew.bat $task
        if ($LASTEXITCODE -ne 0) { throw "Gradle terminó con código $LASTEXITCODE" }
    } finally {
        foreach ($k in $signingVars.Keys) { [Environment]::SetEnvironmentVariable($k, $null, 'Process') }
        Pop-Location
    }

    # ------------------------------------------------------------ APK a out\
    $apkDir = Join-Path $Upstream "app\build\outputs\apk\nonRoot\$($variant.ToLower())"
    $apk = Get-ChildItem $apkDir -Filter *.apk -ErrorAction SilentlyContinue |
           Where-Object Name -notmatch 'unsigned' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $apk) { throw "No se encontró el APK en $apkDir" }

    $upVersion = (& git -C $Upstream describe --tags --always).Trim()
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
    $suffix = if ($ExtraPatches) { '-extra' } else { '' }   # no pisar el APK normal con uno de diagnóstico
    $dest = Join-Path $OutDir ("moonlight-mod-{0}-{1}{2}.apk" -f $upVersion, $variant.ToLower(), $suffix)
    Copy-Item $apk.FullName $dest -Force
    Write-Step "APK: $dest  (origen: $($apk.FullName))"

    if ($Release) {
        $apksigner = Get-ChildItem (Join-Path $SdkDir 'build-tools') -Directory | Sort-Object { [version]$_.Name } -Descending |
                     ForEach-Object { Join-Path $_.FullName 'apksigner.bat' } | Where-Object { Test-Path $_ } | Select-Object -First 1
        if ($apksigner) {
            Write-Step 'Verificando firma'
            & $apksigner verify --print-certs $dest | Select-String 'Signer.*certificate (DN|SHA-256)' | ForEach-Object { "    $($_.Line)" }
            if ($LASTEXITCODE -ne 0) { throw 'apksigner: la firma del APK no es válida' }
        }
    }
}
finally {
    Write-Step 'Revirtiendo parches en upstream\'
    & git -C $Upstream checkout -- .
    & git -C $Upstream clean -fdq     # archivos nuevos que hubiera creado un parche (respeta los ignorados: build\, local.properties)
}
