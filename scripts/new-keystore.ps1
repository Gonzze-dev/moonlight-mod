<#
.SYNOPSIS
  Crea la clave de firma de la release (PLAN.md, sección 9), fuera del repo.

.DESCRIPTION
  - Genera una contraseña aleatoria y la guarda cifrada con DPAPI (solo la puede descifrar
    tu usuario de Windows en este equipo) en <clave>.pass.dpapi, junto a la clave.
  - Crea la clave con keytool. La contraseña se pasa por variable de entorno (:env), nunca
    por línea de comandos.
  - No sobrescribe nada: si la clave o el archivo de contraseña existen, se detiene.
  build.ps1 -Release lee la contraseña de ese archivo si no están MLMOD_STORE_PASS/MLMOD_KEY_PASS.
  Para verla (y copiarla a un gestor de contraseñas): .\scripts\new-keystore.ps1 -ShowPassword
#>
[CmdletBinding()]
param(
    [string]$Keystore = (Join-Path $env:USERPROFILE '.keystores\moonlight-mod.jks'),
    [string]$Alias    = 'moonlight-mod',
    [string]$JdkDir   = (Join-Path $env:USERPROFILE 'tools\jdk-17'),
    [switch]$ShowPassword
)

$ErrorActionPreference = 'Stop'
$passFile = "$Keystore.pass.dpapi"
$keytool  = Join-Path $JdkDir 'bin\keytool.exe'
if (-not (Test-Path $keytool)) { throw "No se encontró keytool en $keytool" }

if ($ShowPassword) {
    if (-not (Test-Path $passFile)) { throw "No existe $passFile" }
    $secure = Get-Content $passFile | ConvertTo-SecureString
    Write-Host ([System.Net.NetworkCredential]::new('', $secure).Password)
    return
}

if (Test-Path $Keystore) { throw "Ya existe $Keystore. No se sobrescribe." }
if (Test-Path $passFile) { throw "Ya existe $passFile. No se sobrescribe." }
New-Item -ItemType Directory -Path (Split-Path $Keystore) -Force | Out-Null

# Contraseña aleatoria: 24 bytes -> 32 caracteres base64url
$bytes = [byte[]]::new(24)
[Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
$pass = [Convert]::ToBase64String($bytes).Replace('+', '-').Replace('/', '_').TrimEnd('=')

# Guardar primero la contraseña cifrada: si keytool falla, no queda una clave sin contraseña conocida
ConvertTo-SecureString $pass -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -Path $passFile -Encoding ascii

$env:MLMOD_KS_PASS = $pass
try {
    & $keytool -genkeypair -noprompt -keystore $Keystore -storetype PKCS12 -alias $Alias `
        -keyalg RSA -keysize 4096 -validity 36500 -dname 'CN=moonlight-mod' `
        -storepass:env MLMOD_KS_PASS -keypass:env MLMOD_KS_PASS
    if ($LASTEXITCODE -ne 0) { throw "keytool terminó con código $LASTEXITCODE" }

    Write-Host "Clave creada: $Keystore" -ForegroundColor Green
    Write-Host "Contraseña cifrada (DPAPI): $passFile"
    & $keytool -list -v -keystore $Keystore -storepass:env MLMOD_KS_PASS |
        Select-String -Pattern 'Alias|Valid|SHA256:' | ForEach-Object { "    $($_.Line.Trim())" }
} catch {
    Remove-Item $passFile -ErrorAction SilentlyContinue
    throw
} finally {
    Remove-Item Env:\MLMOD_KS_PASS -ErrorAction SilentlyContinue
}
