# Plan de trabajo: moonligth-mod

Objetivo: compilar Moonlight Android (tag `v12.2`) con el receptor `413d:2104` añadido al driver USB de Xbox 360, instalarlo en el Chromecast con Google TV y confirmar que el mando funciona en una transmisión con Sunshine, **sin VirtualHere**.

Contexto y motivo: ver [README.md](README.md). Los datos concretos de la red y de las rutas de este equipo están en `LOCAL.md`, que no se versiona. Si no lo tienes, mira la [sección 10](#10-datos-del-entorno-y-cómo-redescubrirlos).

---

## 0. Datos verificados antes de empezar

Comprobados el 2026-12-02. Vuelve a verificarlos si pasó tiempo.

| Dato | Valor |
|---|---|
| Moonlight instalado en el Chromecast | 12.2 (`versionCode` 315), Play Store, paquete `com.limelight` |
| Tag de upstream equivalente | `v12.2` en `https://github.com/moonlight-stream/moonlight-android` |
| Submódulo de upstream | `app/src/main/jni/moonlight-core/moonlight-common-c` (hay que clonar con `--recursive`) |
| Gradle / AGP | Wrapper Gradle 9.7.1, Android Gradle Plugin 9.4.0 |
| Java | `sourceCompatibility` 17, así que se necesita **JDK 17 o superior** |
| NDK | **`29.0.14206865`** (`ndkVersion` en `app/build.gradle`), compilado con `ndk-build` (`src/main/jni/Android.mk`) |
| SDK | `compileSdk 37`, `targetSdk 36`, `minSdk 21` |
| Flavors | `root` / `nonRoot`. **Usar `nonRoot`** |
| `applicationId` de debug | `com.limelight.debug`, etiqueta "Moonlight (Debug)" |
| `applicationId` de release | `com.limelight.unofficial`, etiqueta "Moonlight". **No tocar este sufijo**: lo pide el autor upstream |
| Archivo a modificar | `app/src/main/java/com/limelight/binding/input/driver/Xbox360Controller.java` |
| Lógica de aceptación | `canClaimDevice()`: ID de fabricante en `SUPPORTED_VENDORS` **y** interfaz 0 con clase `0xFF`, subclase `93` (`0x5D`) y protocolo `1` |
| Interfaz 0 del receptor | `Class_ff&SubClass_5d&Prot_01`, verificado en Windows: cumple la segunda condición |
| Preferencias relevantes | `checkbox_usb_driver` ("Xbox 360/One USB gamepad driver", activa por defecto) y `checkbox_usb_bind_all` ("Override native Xbox gamepad support", **desactivada** por defecto) |

**Por qué hay que activar "Override native Xbox gamepad support":** `UsbDriverService.shouldClaimDevice()` descarta los dispositivos que Android ya reconoce como entrada (`isRecognizedInputDevice`, que compara VID y PID). Android registra la interfaz de teclado del receptor con el mismo `413d:2104`, así que sin esa opción Moonlight no toma el receptor aunque el ID esté en la lista.

---

## 1. Decisiones (ya tomadas; cámbialas si hace falta)

1. **Estructura del repo: parches más submódulo**, no un fork completo.
   - `upstream/` es un submódulo de `moonlight-android` fijado en `v12.2`.
   - `patches/` guarda los cambios como archivos `.patch`.
   - `scripts/build.ps1` aplica los parches, compila y deja el submódulo limpio.
   - Motivo: el repo queda chico y se ve claro qué cambiamos, y actualizar upstream es solo cambiar el tag.
   - Alternativa descartada por ahora: hacer un fork en GitHub de `moonlight-android` con una rama propia. Sería más cómodo si algún día se hace un PR upstream.
2. **Primero debug, después release.** Debug no requiere firma y sirve para validar. Release (con minify) es la versión para el uso diario y se firma con una clave propia.
3. **Ruta de trabajo sin espacios.** El repo vive en `%USERPROFILE%\dev\moonligth-mod`, porque `ndk-build` en Windows falla con espacios en la ruta.
4. **Plataforma de compilación: Windows**, en el mismo PC que corre Sunshine. Ahí ya están el SDK de Android y ADB.

---

## 2. Preparar el entorno de compilación (Windows)

Estado actual del PC:
- **Ya instalado:** Git, GitHub CLI (`gh`) y el SDK de Android en `%LOCALAPPDATA%\Android\Sdk`, con `cmdline-tools`, `licenses`, `platform-tools`, `build-tools` 34/36/37 y `platforms` android-34 y android-37.0.
- **No instalado:** JDK, NDK, CMake. `java` no está en el PATH.

Pasos:
- [ ] **JDK 17**: descargar Temurin 17 en ZIP desde adoptium.net y descomprimirlo en `%USERPROFILE%\tools\jdk-17`. No hace falta instalarlo en el sistema: los scripts fijan `JAVA_HOME` solo para la compilación.
- [ ] Ubicar `sdkmanager.bat` dentro de `%LOCALAPPDATA%\Android\Sdk\cmdline-tools\` (normalmente en `latest\bin\`).
- [ ] Instalar los paquetes del SDK:
  ```powershell
  $env:JAVA_HOME = "$env:USERPROFILE\tools\jdk-17"
  & "$env:LOCALAPPDATA\Android\Sdk\cmdline-tools\latest\bin\sdkmanager.bat" --licenses
  & "$env:LOCALAPPDATA\Android\Sdk\cmdline-tools\latest\bin\sdkmanager.bat" "ndk;29.0.14206865" "platforms;android-37"
  ```
  Comprueba si `platforms;android-37.0`, que ya está instalado, cumple con `compileSdk 37`. Si Gradle pide otra cosa, instala lo que indique.
- [ ] Crear `scripts/setup-toolchain.ps1`, que haga todo lo anterior de forma idempotente y verifique versiones.

Descarga aproximada: JDK unos 190 MB y NDK alrededor de 1 GB.

---

## 3. Estructura del repo y obtención de upstream

```
moonligth-mod/
├── README.md               motivo del proyecto
├── PLAN.md                 este archivo
├── LOCAL.md                datos de este equipo (en .gitignore)
├── .gitignore
├── upstream/               submódulo: moonlight-android @ v12.2
├── patches/
│   └── 0001-xbox360-add-vendor-413d.patch
├── scripts/
│   ├── setup-toolchain.ps1
│   ├── build.ps1
│   └── install.ps1
└── out/                    APKs generados (en .gitignore)
```

- [ ] Añadir el submódulo y fijarlo en el tag:
  ```powershell
  git submodule add https://github.com/moonlight-stream/moonlight-android.git upstream
  git -C upstream checkout v12.2
  git -C upstream submodule update --init --recursive
  git add .gitmodules upstream
  ```
- [ ] Crear `upstream/local.properties` con `sdk.dir=` apuntando al SDK. Escapa las barras invertidas: `C\:\\Users\\...`. Ya está ignorado por el `.gitignore` de upstream; confírmalo.

---

## 4. El cambio

- [ ] Crear `patches/0001-xbox360-add-vendor-413d.patch` con:
  ```diff
  --- a/app/src/main/java/com/limelight/binding/input/driver/Xbox360Controller.java
  +++ b/app/src/main/java/com/limelight/binding/input/driver/Xbox360Controller.java
  @@
               0x2f24, // GameSir
               0x2dc8, // 8BitDo
  +            0x413d, // Generic 2.4 GHz receiver (e.g. "Blitz won 2", 413d:2104)
       };
  ```
  Genéralo con `git -C upstream diff` después de editar el archivo, para que el contexto sea exacto.
- [ ] Opcional: cambiar la etiqueta visible de la app a "Moonlight Mod" mediante `resValue` en un segundo parche, para distinguirla del oficial en la TV.

---

## 5. Compilar

- [ ] `scripts/build.ps1`, con un parámetro `-Release` opcional:
  1. Fijar `JAVA_HOME` y `ANDROID_HOME` para el proceso.
  2. `git -C upstream submodule update --init --recursive`
  3. `git -C upstream apply --check ..\patches\*.patch`, y si pasa, `git -C upstream apply ...`
  4. Debug: `.\gradlew.bat assembleNonRootDebug`. Release: ver la sección 9.
  5. Copiar el APK a `out\`. Ruta esperada para debug: `upstream\app\build\outputs\apk\nonRoot\debug\app-nonRoot-debug.apk`. **Confírmala tras la primera compilación.**
  6. Revertir los parches (`git -C upstream checkout -- .`) para dejar el submódulo limpio, incluso si la compilación falla (`try/finally`).
- [ ] La primera compilación puede tardar entre 10 y 20 minutos (descarga de dependencias de Gradle y compilación nativa).

---

## 6. Instalar en el Chromecast

- [ ] Conectar ADB: ver `LOCAL.md` o la [sección 10](#10-datos-del-entorno-y-cómo-redescubrirlos). El **puerto cambia** cada vez que se reinicia el Chromecast o se reactiva la depuración inalámbrica.
- [ ] Puede haber **otro dispositivo ADB conectado** (un teléfono vinculado antes). Usa siempre `adb -s <IP:puerto>`.
- [ ] `scripts/install.ps1`: `adb -s <dispositivo> install -r out\<apk>`
- [ ] Comprobar: `adb -s <dispositivo> shell pm list packages | findstr limelight` debe mostrar `com.limelight` (oficial) y `com.limelight.debug` (el mod).

---

## 7. Configurar y evitar conflictos

- [ ] **Liberar el receptor de VirtualHere** antes de probar. Si no, VirtualHere y Moonlight se lo disputan:
  - En el PC: cerrar el cliente con `"%USERPROFILE%\VirtualHere\vhui64.exe" -t "EXIT"`. Ojo: está configurado para abrirse al iniciar sesión, con un acceso directo en la carpeta de Inicio, y tiene la reconexión automática activada para el receptor.
  - En el Chromecast: `adb -s <dispositivo> shell am force-stop com.virtualhere.androidserver`
- [ ] Abrir **Moonlight (Debug)** en la TV, agregar o detectar el PC y **vincularlo**. El PIN se introduce en la interfaz web de Sunshine (`https://localhost:47990`, sección PIN).
- [ ] En los ajustes del mod:
  - "Xbox 360/One USB gamepad driver": **activado**.
  - "Override native Xbox gamepad support": **activado**. Imprescindible; ver la sección 0.
  - Los nombres pueden aparecer traducidos al español.
- [ ] Con el receptor conectado, Android mostrará un **aviso de permiso USB** para Moonlight: aceptarlo, marcando "usar de forma predeterminada" si aparece.

---

## 8. Verificación

Diagnóstico en el Chromecast:
- [ ] `adb -s <dispositivo> logcat | findstr /i "usbdriver xbox controller"` mientras se abre Moonlight y se conecta el receptor. Se espera que el driver tome el dispositivo `413d:2104`.
- [ ] `adb -s <dispositivo> shell dumpsys input`: durante el streaming, la interfaz de gamepad no aparecerá como dispositivo de Android (eso es normal; la lee Moonlight directamente).
- [ ] Nota: `dumpsys usb` lanza una excepción en este Chromecast (`IllegalArgumentException` al analizar los descriptores). No es un problema nuestro; no depender de ese comando.

En el PC, durante una transmisión:
- [ ] Sunshine debe crear un mando Xbox 360 virtual (ViGEm). Comprobarlo con `Get-PnpDevice -PresentOnly | Where-Object FriendlyName -match 'Xbox'`, con `joy.cpl` o leyendo XInput.
  - Para ver el estado en vivo, un script PowerShell con `XInputGetState` (`xinput1_4.dll`) que recorra los slots 0 a 3 y muestre los cambios. Para mapear los nombres de los botones, usa **un array de pares (máscara, nombre)**: con un `[ordered]` hashtable de claves enteras, PowerShell interpreta `$h[0x1000]` como índice posicional.
- [ ] Lista funcional:
  - [ ] Sticks (4 direcciones cada uno), L3 y R3.
  - [ ] Cruceta.
  - [ ] A, B, X, Y.
  - [ ] LB, RB, LT y RT (analógicos).
  - [ ] Start, Back y Guide/HOME.
  - [ ] Que el mando se recupere tras entrar en reposo y al desconectar y reconectar el receptor durante una transmisión.
  - [ ] Latencia comparada con VirtualHere (subjetiva).
- [ ] **Dos receptores a la vez**, si hay un segundo mando igual: ambos deben aparecer como mandos distintos en el PC (Jugador 1 y 2).

---

## 9. Versión release firmada (uso diario)

- [ ] Crear una clave propia **fuera del repo**:
  ```powershell
  & "$env:USERPROFILE\tools\jdk-17\bin\keytool.exe" -genkeypair -v -keystore "$env:USERPROFILE\.keystores\moonlight-mod.jks" -alias moonlight-mod -keyalg RSA -keysize 4096 -validity 36500
  ```
- [ ] Compilar con las propiedades de firma inyectadas, sin modificar `build.gradle`. Las contraseñas se toman de variables de entorno y nunca se escriben en el repo:
  ```powershell
  .\gradlew.bat assembleNonRootRelease `
    "-Pandroid.injected.signing.store.file=$env:USERPROFILE\.keystores\moonlight-mod.jks" `
    "-Pandroid.injected.signing.store.password=$env:MLMOD_STORE_PASS" `
    "-Pandroid.injected.signing.key.alias=moonlight-mod" `
    "-Pandroid.injected.signing.key.password=$env:MLMOD_KEY_PASS"
  ```
- [ ] Instalar (`com.limelight.unofficial`), vincular de nuevo con Sunshine y repetir la verificación de la sección 8.
- [ ] Cuando funcione: desinstalar la build debug y, **si el usuario lo decide**, quitar VirtualHere. Eso implica borrar el acceso directo de Inicio y desinstalar el servidor del Chromecast.
- [ ] **Guardar la clave y su contraseña en un lugar seguro.** Sin ellas no se puede actualizar la app sin desinstalarla.

---

## 10. Datos del entorno y cómo redescubrirlos

`LOCAL.md` (no versionado) tiene los valores concretos. Si falta:

- **ADB**: `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`. No está en el PATH.
- **Encontrar el Chromecast**:
  - Opción 1: `adb mdns services` muestra un servicio `_adb-tls-connect._tcp` con la IP y el puerto actual.
  - Opción 2: buscar en la red local los puertos 8008/8009 (Cast). `http://<ip>:8008/ssdp/device-desc.xml` devuelve `manufacturer: Google`. El otro dispositivo Cast de la casa es una TV TCL.
- **Vincular de nuevo** (solo si se perdió la vinculación): en la TV, Ajustes > Sistema > Opciones de desarrollador > Depuración inalámbrica > Vincular dispositivo con código. Después `adb pair <ip>:<puerto_de_vinculación> <código>` y `adb connect <ip>:<puerto_de_conexión>`. Son puertos distintos.
- **Identificar el receptor en Android**: `adb shell dumpsys input`, buscar `vendor=0x413d, product=0x2104` ("Microsoft Xbox 360 Controller Keyboard").
- **Sunshine**: servicio `SunshineService` en el PC anfitrión, con la interfaz web en `https://localhost:47990`.

---

## 11. Riesgos y plan B

| Riesgo | Cómo detectarlo | Qué hacer |
|---|---|---|
| El receptor no responde a la secuencia de inicio de Moonlight (paquete de LED) o envía informes que no son estándar | `logcat` muestra el dispositivo tomado, pero el PC no recibe nada o recibe valores raros | Añadir logging temporal en `Xbox360Controller` para volcar los informes en crudo y ajustar la lectura. Referencia: con VirtualHere, Windows lee el receptor con el driver estándar `xusb22`, así que el formato debería ser el normal de 20 bytes |
| Moonlight no toma el receptor | No aparece nada en `logcat` | Revisar que "Override native Xbox gamepad support" esté activado, que VirtualHere no lo tenga tomado y que se haya aceptado el permiso USB |
| El aviso de permiso USB aparece cada vez | Al conectar el receptor | Marcar "usar de forma predeterminada" en el aviso |
| La build debug va lenta | Tirones en la transmisión | Usar la release (sección 9) |
| Una nueva versión de upstream cambia el archivo | `git apply --check` falla | Regenerar el parche sobre el tag nuevo |

**Plan B** si el mod no funciona:
1. **Puente propio**: una app pequeña en Android lee la interfaz 0 con la API USB Host y envía el estado por UDP a un programa en el PC, que crea un mando virtual con ViGEm (ya instalado; en Python sirve el paquete `vgamepad`).
2. **Seguir con VirtualHere**. Para jugar de a 2 y usarlo como servicio hay que comprar la licencia del servidor Android.

---

## 12. Mantenimiento y siguiente paso opcional

- [ ] Actualizar upstream: `git -C upstream fetch --tags && git -C upstream checkout vX.Y`, volver a compilar (sección 5 o 9) y reinstalar con `install -r`. Si la firma es la misma, se conservan los datos.
- [ ] **PR upstream (opcional; decide el usuario):** proponer añadir `0x413d` a `SUPPORTED_VENDORS` en `moonlight-stream/moonlight-android`. Datos para el PR:
  - ID `413d:2104` y cadena de producto "Xbox 360 Controller".
  - Interfaz 0 con `0xFF/0x5D/0x01`.
  - Probado en un Chromecast con Google TV y Android 14.
  - Si se acepta, este mod deja de ser necesario.

---

## Historial (qué se hizo y en qué terminó)

- 2026-12-02. Diagnóstico por ADB inalámbrico:
  - El receptor se enumera bien a través del hub UGREEN, pero la interfaz 0 queda sin driver.
  - Se probaron varias combinaciones para cambiar de modo (HOME largo, Select+Start, conectar el receptor con un botón pulsado) y ninguna cambió el ID USB.
  - El driver USB de Moonlight rechaza el ID de fabricante (verificado en el código de upstream).
- 2026-12-02. Solución provisional con VirtualHere: servidor en el Chromecast y cliente 6.0.3 en `%USERPROFILE%\VirtualHere\vhui64.exe`, con el hub añadido a mano y la reconexión automática del receptor activada.
  - Windows lo ve como "Xbox 360 Controller for Windows".
  - Verificados: sticks, cruceta, A/B/X/Y, LT/RT y Start.
  - **Fallo:** como servicio de Windows no funciona sin licencia; se revirtió a un acceso directo minimizado en la carpeta de Inicio.
  - **Límite:** la versión gratuita comparte 1 dispositivo.
