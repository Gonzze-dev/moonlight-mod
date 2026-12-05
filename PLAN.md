# Plan de trabajo: moonlight-mod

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
3. **Ruta de trabajo sin espacios.** El repo vive en `%USERPROFILE%\dev\moonlight-mod`, porque `ndk-build` en Windows falla con espacios en la ruta.
4. **Plataforma de compilación: Windows**, en el mismo PC que corre Sunshine. Ahí ya están el SDK de Android y ADB.

---

## 2. Preparar el entorno de compilación (Windows)

Estado actual del PC:
- **Ya instalado:** Git, GitHub CLI (`gh`) y el SDK de Android en `%LOCALAPPDATA%\Android\Sdk`, con `cmdline-tools`, `licenses`, `platform-tools`, `build-tools` 34/36/37 y `platforms` android-34 y android-37.0.
- **No instalado:** JDK, NDK, CMake. `java` no está en el PATH.

Pasos:
- [x] **JDK 17**: descargar Temurin 17 en ZIP desde adoptium.net y descomprimirlo en `%USERPROFILE%\tools\jdk-17`. No hace falta instalarlo en el sistema: los scripts fijan `JAVA_HOME` solo para la compilación. Instalado: Temurin `17.0.21.1+2`.
- [x] Ubicar `sdkmanager.bat` dentro de `%LOCALAPPDATA%\Android\Sdk\cmdline-tools\` (normalmente en `latest\bin\`).
- [x] Instalar los paquetes del SDK:
  ```powershell
  $env:JAVA_HOME = "$env:USERPROFILE\tools\jdk-17"
  & "$env:LOCALAPPDATA\Android\Sdk\cmdline-tools\latest\bin\sdkmanager.bat" --licenses
  & "$env:LOCALAPPDATA\Android\Sdk\cmdline-tools\latest\bin\sdkmanager.bat" "ndk;29.0.14206865" "platforms;android-37"
  ```
  Comprueba si `platforms;android-37.0`, que ya está instalado, cumple con `compileSdk 37`. Si Gradle pide otra cosa, instala lo que indique.
  **Comprobado:** `android-37.0` alcanza; solo hubo que instalar el NDK.
- [x] Crear `scripts/setup-toolchain.ps1`, que haga todo lo anterior de forma idempotente y verifique versiones.

Descarga aproximada: JDK unos 190 MB y NDK alrededor de 1 GB.

---

## 3. Estructura del repo y obtención de upstream

```
moonlight-mod/
├── README.md               motivo del proyecto
├── PLAN.md                 este archivo
├── LOCAL.md                datos de este equipo (en .gitignore)
├── .gitignore
├── .gitattributes          los .patch se guardan siempre con fin de línea LF
├── upstream/               submódulo: moonlight-android @ v12.2
├── patches/
│   ├── 0001-xbox360-add-vendor-413d.patch
│   ├── 0002-release-label-moonlight-mod.patch   nombre visible de la release: "Moonlight Mod"
│   ├── 0003-dragonrise-0079-0006-button-mapping.patch   botones del mando con cable 0079:0006 (vía Android; respaldo)
│   ├── 0004-usb-driver-dragonrise-0079-0006.patch       driver USB propio para ese mando (vía principal)
│   └── diagnostics/        parches temporales; build.ps1 no los aplica salvo con -ExtraPatches
│       └── raw-usb-reports.patch   vuelca a logcat los descriptores y los informes USB en crudo
├── scripts/
│   ├── setup-toolchain.ps1
│   ├── build.ps1           -Release para la firmada; -ExtraPatches para parches de diagnóstico
│   ├── install.ps1         busca el Chromecast por su nombre interno (sabrina)
│   ├── new-keystore.ps1    crea la clave de firma y guarda la contraseña cifrada (sección 9)
│   └── xinput-monitor.ps1  estado en vivo de los mandos XInput del PC, con Guide (sección 8)
└── out/                    APKs generados (en .gitignore)
```

- [x] Añadir el submódulo y fijarlo en el tag:
  ```powershell
  git submodule add https://github.com/moonlight-stream/moonlight-android.git upstream
  git -C upstream checkout v12.2
  git -C upstream submodule update --init --recursive
  git add .gitmodules upstream
  ```
- [x] Crear `upstream/local.properties` con `sdk.dir=` apuntando al SDK. Escapa las barras invertidas: `C\:\\Users\\...`. Ya está ignorado por el `.gitignore` de upstream; confírmalo. **Confirmado**, y `build.ps1` lo crea si falta.

---

## 4. El cambio

- [x] Crear `patches/0001-xbox360-add-vendor-413d.patch` con:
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
- [x] Opcional: cambiar la etiqueta visible de la app a "Moonlight Mod" mediante `resValue` en un segundo parche, para distinguirla del oficial en la TV.
  - **Hecho:** `patches/0002-release-label-moonlight-mod.patch` cambia solo el `app_label` de la release. La debug sigue llamándose "Moonlight (Debug)".
  - En el launcher de la TV, el nombre "Moonlight Mod" aparece debajo del banner al seleccionarlo.
  - El banner (`drawable-xhdpi/atv_banner.png`) es una imagen con el texto "Moonlight Game Streaming" y no cambia, así que los dos banners siguen viéndose iguales.
- [x] `patches/0003-dragonrise-0079-0006-button-mapping.patch`: mando con cable genérico estilo PS2 (marca Nippongame), que se presenta como "Microntek USB Joystick" `0079:0006` (chip DragonRise).
  - **Problema:** Android no tiene mapa propio para ese ID y usa `Generic.kl`, que deja los 12 botones como `BUTTON_1`…`BUTTON_12`. `Generic.kcm` convierte todos en `DPAD_CENTER`, así que en Google TV cualquier botón es "OK". En Moonlight, `BUTTON_1` se toma como el touchpad de PlayStation y del 2 al 12 caen en el mismo `DPAD_CENTER`, o sea, A.
  - **Cambio:** en `ControllerHandler.handleRemapping()` se traducen los códigos evdev `0x120`–`0x12b` por posición: 1 (arriba) = Y, 2 (derecha) = B, 3 (abajo) = A, 4 (izquierda) = X, 5 = LB, 6 = RB, 7 = LT, 8 = RT, 9 = Back, 10 = Start, 11 = L3, 12 = R3. Además se marca `hasSelect = true` y `hasMode = false`, así **9 + 10 juntos = Guide**.
  - Los números impresos en el mando coinciden con el orden HID. En este mando 5/6 son los gatillos **de arriba** y 7/8 los **de abajo** (al revés de la convención habitual de estos mandos; verificado el 2026-12-05).
  - **No alcanza solo:** en este Chromecast `BUTTON_3` y `BUTTON_4` son las **teclas globales** de YouTube y Netflix del control (`GlobalKeyListener`/`GlobalKeyReceiver`), y Android las atiende antes que cualquier app. Además, el servicio de accesibilidad del launcher (`com.gathin.tvhome/.HomeKeyService`, proyecto `cleanyourtv`) filtra teclas: las que deja pasar se reinyectan y Moonlight ya no las asocia al mando (sus `app_keys` 190/191 también abren YouTube/Netflix). Por eso existe el parche `0004`; este queda como respaldo si no se acepta el permiso USB.
- [x] `patches/0004-usb-driver-dragonrise-0079-0006.patch`: driver USB propio (`DragonRiseController`), registrado en `UsbDriverService` y tomado **siempre**, sin depender de "Override native Xbox gamepad support".
  - Durante la transmisión Moonlight toma el mando por USB (como al Blitz): Android deja de verlo, así que ni las teclas globales ni el filtro del launcher intervienen. Fuera de Moonlight, el control sigue abriendo YouTube/Netflix.
  - Formato, según el descriptor HID del propio mando (leído con el driver): reporte de 8 bytes = X, Y, byte fijo `00`, Z, Rz (stick derecho), hat (nibble bajo) + botones 1–4 (nibble alto), botones 5–12, byte del fabricante. Ejes 0–255 con 128 al centro. El endpoint (`0x81`, 8 bytes) manda un reporte en cada sondeo.
  - Se lee **de a un reporte** (búfer del tamaño del paquete): con 64 bytes la transferencia esperaba 8 reportes.
  - 9 + 10 juntos = Guide (Moonlight no hace ese atajo para los mandos USB, lo hace el driver). Gatillos digitales, sin vibración.
  - Al terminar la transmisión el driver libera la interfaz y Android vuelve a ver el mando (verificado). **Si Moonlight se cierra de golpe** (reinstalación, forzar detención) no llega a liberarla: el mando no aparece en Android hasta desenchufarlo y enchufarlo; la próxima transmisión lo toma igual.
  - Como el Blitz, pide el permiso USB al empezar cada transmisión.
  - `LOG_REPORTS` (apagado) vuelca el descriptor y los reportes crudos con la etiqueta `MLMOD-DR`, por si otro mando con el mismo ID tiene otro formato.
  - El stick izquierdo de este mando reposa descentrado en X (crudo 104 en vez de 128, ≈ −18 %). Es del hardware; la zona muerta habitual de XInput en los juegos (≈ 24 %) lo cubre.

---

## 5. Compilar

- [x] `scripts/build.ps1`, con un parámetro `-Release` opcional:
  1. Fijar `JAVA_HOME` y `ANDROID_HOME` para el proceso.
  2. `git -C upstream submodule update --init --recursive`
  3. `git -C upstream apply --check ..\patches\*.patch`, y si pasa, `git -C upstream apply ...`
  4. Debug: `.\gradlew.bat assembleNonRootDebug`. Release: ver la sección 9.
  5. Copiar el APK a `out\`. Ruta esperada para debug: `upstream\app\build\outputs\apk\nonRoot\debug\app-nonRoot-debug.apk`. **Confirmada.** Se copia como `out\moonlight-mod-v12.2-debug.apk` (o `-release.apk`).
  6. Revertir los parches (`git -C upstream checkout -- .`) para dejar el submódulo limpio, incluso si la compilación falla (`try/finally`).
- [x] La primera compilación puede tardar entre 10 y 20 minutos (descarga de dependencias de Gradle y compilación nativa). En este PC tardó 1 min 27 s.

---

## 6. Instalar en el Chromecast

- [x] Conectar ADB: ver `LOCAL.md` o la [sección 10](#10-datos-del-entorno-y-cómo-redescubrirlos). El **puerto cambia** cada vez que se reinicia el Chromecast o se reactiva la depuración inalámbrica.
- [x] Puede haber **otro dispositivo ADB conectado** (un teléfono vinculado antes). Usa siempre `adb -s <IP:puerto>`. `install.ps1` elige solo el dispositivo `sabrina`.
- [x] `scripts/install.ps1`: `adb -s <dispositivo> install -r out\<apk>`. Con `-Release` instala la release.
- [x] Comprobar: `adb -s <dispositivo> shell pm list packages | findstr limelight` debe mostrar `com.limelight` (oficial) y `com.limelight.debug` (el mod).
- **Ojo:** si el Chromecast entra en reposo (por ejemplo, al enviarle `KEYCODE_POWER` por ADB), se pierde la conexión ADB y hay que vincularlo otra vez.

---

## 7. Configurar y evitar conflictos

- [x] **Liberar el receptor de VirtualHere** antes de probar. Si no, VirtualHere y Moonlight se lo disputan:
  - En el PC: cerrar el cliente con `"%USERPROFILE%\VirtualHere\vhui64.exe" -t "EXIT"`. Ojo: está configurado para abrirse al iniciar sesión, con un acceso directo en la carpeta de Inicio, y tiene la reconexión automática activada para el receptor.
  - En el Chromecast: `adb -s <dispositivo> shell am force-stop com.virtualhere.androidserver`
- [x] Abrir **Moonlight (Debug)** en la TV, agregar o detectar el PC y **vincularlo**. El PIN se introduce en la interfaz web de Sunshine (`https://localhost:47990`, sección PIN).
- [x] En los ajustes del mod:
  - "Xbox 360/One USB gamepad driver": **activado**.
  - "Override native Xbox gamepad support": **activado**. Imprescindible; ver la sección 0.
  - Los nombres pueden aparecer traducidos al español. En español, la segunda opción se llama "Sobrescribir el soporte nativo del control de Xbox".
- [x] Con el receptor conectado, Android mostrará un **aviso de permiso USB** para Moonlight: aceptarlo, marcando "usar de forma predeterminada" si aparece.
  - **Comprobado:** el aviso sale **al empezar la transmisión**, no al abrir la app, porque el driver USB de Moonlight solo funciona durante el streaming.
  - El aviso de Google TV **no tiene** la opción "usar de forma predeterminada". Hay que aceptarlo cada vez que se reconecta el receptor o se reinicia el Chromecast.
  - Se decidió no evitarlo con un parche `device_filter` para no tocar más código de upstream.

---

## 8. Verificación

Diagnóstico en el Chromecast:
- [x] `adb -s <dispositivo> logcat | findstr /i "usbdriver xbox controller"` mientras se abre Moonlight y se conecta el receptor. Se espera que el driver tome el dispositivo `413d:2104`. Tras aceptar el permiso, el log muestra `Assigned as controller 0`.
- [x] `adb -s <dispositivo> shell dumpsys input`: durante el streaming, la interfaz de gamepad no aparecerá como dispositivo de Android (eso es normal; la lee Moonlight directamente).
- [x] Nota: `dumpsys usb` lanza una excepción en este Chromecast (`IllegalArgumentException` al analizar los descriptores). No es un problema nuestro; no depender de ese comando.

En el PC, durante una transmisión:
- [x] Sunshine debe crear un mando Xbox 360 virtual (ViGEm). Comprobarlo con `Get-PnpDevice -PresentOnly | Where-Object FriendlyName -match 'Xbox'`, con `joy.cpl` o leyendo XInput.
  - Para ver el estado en vivo, un script PowerShell con `XInputGetState` (`xinput1_4.dll`) que recorra los slots 0 a 3 y muestre los cambios. Para mapear los nombres de los botones, usa **un array de pares (máscara, nombre)**: con un `[ordered]` hashtable de claves enteras, PowerShell interpreta `$h[0x1000]` como índice posicional.
  - **Hecho:** `scripts/xinput-monitor.ps1`. Usa `XInputGetStateEx` (ordinal 100), que a diferencia de `XInputGetState` también informa Guide.
- [x] Lista funcional (probada con la debug y con la release):
  - [x] Sticks (4 direcciones cada uno), L3 y R3.
  - [x] Cruceta.
  - [x] A, B, X, Y.
  - [x] LB, RB, LT y RT (analógicos). **LT y RT son digitales en este mando** (solo 0 o 255); es así por hardware, no es un fallo del mod.
  - [x] Start, Back y Guide/HOME.
  - [ ] Que el mando se recupere tras entrar en reposo y al desconectar y reconectar el receptor durante una transmisión.
    - **Reposo:** sin probar.
    - **Reconexión:** si el receptor se desconecta y vuelve a conectarse durante la transmisión, el mando no vuelve solo. Hay que salir de la transmisión, reanudarla y aceptar otra vez el aviso de permiso. Si se acepta un aviso viejo, el log muestra `IllegalArgumentException` con una ruta `/dev/bus/usb/...` que ya no existe.
  - [ ] Latencia comparada con VirtualHere (subjetiva).
- [ ] **Dos receptores a la vez**, si hay un segundo mando igual: ambos deben aparecer como mandos distintos en el PC (Jugador 1 y 2).
  - **Segundo mando comprado (2026-12-02):** un Blitz won 2 en la versión **sin TMR**. TMR es el tipo de sensor de los sticks, así que no debería cambiar el protocolo USB del receptor.
  - [ ] **Comprobar el receptor nuevo**, antes de la prueba doble:
    - Enchufarlo solo al hub del Chromecast y buscarlo con `adb -s <dispositivo> shell dumpsys input`.
    - Si el fabricante es `0x413d`, el mod lo toma tal como está, aunque el modelo no sea `2104`: `canClaimDevice()` no mira el PID.
    - Si el fabricante es otro, hay que agregar ese ID a `SUPPORTED_VENDORS`, igual que en el parche `0001`, y verificar que la interfaz 0 sea `FF/5D/01`.
    - Si se presenta como mando HID genérico, Android lo reconoce solo y no necesita el mod.
  - [ ] Probarlo solo en una transmisión, con `scripts/xinput-monitor.ps1` en el PC.
  - [ ] **Prueba doble:**
    - Los dos receptores en el hub a la vez; hacen falta dos puertos libres.
    - Al empezar la transmisión aparece un aviso de permiso USB por cada receptor; hay que aceptar los dos.
    - En el PC tienen que aparecer dos "Xbox 360 Controller for Windows" en slots XInput distintos (Jugador 1 y 2). Cada mando tiene que mover solo su slot.

---

## 9. Versión release firmada (uso diario)

- [x] Crear una clave propia **fuera del repo**:
  ```powershell
  & "$env:USERPROFILE\tools\jdk-17\bin\keytool.exe" -genkeypair -v -keystore "$env:USERPROFILE\.keystores\moonlight-mod.jks" -alias moonlight-mod -keyalg RSA -keysize 4096 -validity 36500
  ```
  **Hecho con `scripts/new-keystore.ps1`:**
  - Genera una contraseña aleatoria y la guarda cifrada con DPAPI en `%USERPROFILE%\.keystores\moonlight-mod.jks.pass.dpapi`. Solo la puede descifrar este usuario de Windows en este PC.
  - Crea la clave PKCS12 (`CN=moonlight-mod`), con la misma contraseña para el almacén y para la clave.
  - La contraseña no pasa por la línea de comandos.
  - Huella SHA-256 del certificado: `a4c5576921212878f0d89a1d33afc366dba7af7e2a0d3c495ff5afa1059b0db8`.
- [x] Compilar con las propiedades de firma inyectadas, sin modificar `build.gradle`. Las contraseñas se toman de variables de entorno y nunca se escriben en el repo:
  ```powershell
  .\gradlew.bat assembleNonRootRelease `
    "-Pandroid.injected.signing.store.file=$env:USERPROFILE\.keystores\moonlight-mod.jks" `
    "-Pandroid.injected.signing.store.password=$env:MLMOD_STORE_PASS" `
    "-Pandroid.injected.signing.key.alias=moonlight-mod" `
    "-Pandroid.injected.signing.key.password=$env:MLMOD_KEY_PASS"
  ```
  **Hecho con `.\scripts\build.ps1 -Release`:**
  - Pasa las mismas propiedades como variables `ORG_GRADLE_PROJECT_android.injected.signing.*`, que equivalen a `-P` pero no dejan las contraseñas en la línea de comandos. Las borra al terminar.
  - Toma las contraseñas de `MLMOD_STORE_PASS` y `MLMOD_KEY_PASS`; si no existen, del archivo `.pass.dpapi`.
  - Verifica la firma con `apksigner`.
- [x] Instalar (`com.limelight.unofficial`), vincular de nuevo con Sunshine y repetir la verificación de la sección 8.
- [x] Cuando funcione: desinstalar la build debug y, **si el usuario lo decide**, quitar VirtualHere. Eso implica borrar el acceso directo de Inicio y desinstalar el servidor del Chromecast.
  - Build debug desinstalada.
  - **Decisión del usuario sobre VirtualHere:** solo se desactivó el arranque automático. El acceso directo se movió de la carpeta de Inicio a `%USERPROFILE%\VirtualHere\startup-backup\`; no se borró nada.
  - Siguen instalados el cliente del PC y el servidor del Chromecast.
- [ ] **Guardar la clave y su contraseña en un lugar seguro.** Sin ellas no se puede actualizar la app sin desinstalarla.
  - Ver la contraseña: `.\scripts\new-keystore.ps1 -ShowPassword`.
  - Copiar la contraseña y el `.jks` a un gestor de contraseñas o a un respaldo. El archivo `.pass.dpapi` no sirve en otro PC ni con otro usuario.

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
| El receptor no responde a la secuencia de inicio de Moonlight (paquete de LED) o envía informes que no son estándar | `logcat` muestra el dispositivo tomado, pero el PC no recibe nada o recibe valores raros | Añadir logging temporal en `Xbox360Controller` para volcar los informes en crudo y ajustar la lectura. Referencia: con VirtualHere, Windows lee el receptor con el driver estándar `xusb22`, así que el formato debería ser el normal de 20 bytes. **Ya existe:** `build.ps1 -ExtraPatches patches\diagnostics\raw-usb-reports.patch`. Los informes resultaron ser los estándar |
| Moonlight no toma el receptor | No aparece nada en `logcat` | Revisar que "Override native Xbox gamepad support" esté activado, que VirtualHere no lo tenga tomado y que se haya aceptado el permiso USB. Recuerda que el driver solo actúa **durante una transmisión** |
| El aviso de permiso USB aparece cada vez | Al conectar el receptor | El aviso de Google TV no tiene "usar de forma predeterminada": hay que aceptarlo cada vez. La única forma de evitarlo sería un parche `device_filter` en upstream; por ahora se descartó |
| Aparece un mando "fantasma" en el PC (dos "Xbox 360 Controller for Windows") | `Get-PnpDevice` o `xinput-monitor.ps1` muestran un slot que no responde | Sunshine conserva los mandos virtuales mientras la app sigue abierta, y un cliente distinto (por ejemplo, el oficial frente al mod) recibe uno nuevo. En Moonlight, menú de la app > "Cerrar sesión" (o "Cerrar juego actual") para liberar todos |
| La build debug va lenta | Tirones en la transmisión | Usar la release (sección 9) |
| Una nueva versión de upstream cambia el archivo | `git apply --check` falla | Regenerar el parche sobre el tag nuevo |

**Plan B** si el mod no funciona:
1. **Puente propio**: una app pequeña en Android lee la interfaz 0 con la API USB Host y envía el estado por UDP a un programa en el PC, que crea un mando virtual con ViGEm (ya instalado; en Python sirve el paquete `vgamepad`).
2. **Seguir con VirtualHere**. Para jugar de a 2 y usarlo como servicio hay que comprar la licencia del servidor Android.

---

## 12. Mantenimiento y siguiente paso opcional

- [ ] Actualizar upstream: `git -C upstream fetch --tags && git -C upstream checkout vX.Y`, volver a compilar (sección 5 o 9) y reinstalar con `install -r`. Si la firma es la misma, se conservan los datos.
- [ ] **PR upstream (opcional; decide el usuario):** proponer añadir `0x413d` a `SUPPORTED_VENDORS` en `moonlight-stream/moonlight-android`. **Decisión del 2026-12-02: todavía no.** Datos para el PR:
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
- 2026-12-02. **El mod funciona sin VirtualHere** (secciones 2 a 9):
  - Entorno: Temurin 17.0.21.1+2 y NDK 29.0.14206865. `platforms;android-37.0` alcanza para `compileSdk 37`. La primera compilación debug tardó 1 min 27 s.
  - Con el parche `0001` y "Override native Xbox gamepad support" activado, el driver toma el receptor al empezar la transmisión (`Assigned as controller 0`). En el PC aparece un "Xbox 360 Controller for Windows" que responde.
  - Verificados, con la debug y con la release, los 15 botones (incluidos L3, R3 y Guide) y los dos sticks.
  - El diagnóstico `patches/diagnostics/raw-usb-reports.patch` confirmó lo siguiente:
    - La interfaz 0 envía el informe estándar de 20 bytes.
    - Byte 2: cruceta, Start `0x10`, Back `0x20`, L3 `0x40`, R3 `0x80`.
    - Byte 3: LB `0x01`, RB `0x02`, Guide `0x04`, A `0x10`, B `0x20`, X `0x40`, Y `0x80`.
    - LT y RT solo valen 0 o 255.
    - La interfaz 1 (teclado HID) solo envió una ráfaga corta al iniciar (`01 80 46 …`) y la 2 no envió nada. Moonlight lee solo la interfaz 0, y con eso alcanza.
  - Comportamiento del permiso USB:
    - El aviso de Google TV no ofrece "usar de forma predeterminada", así que hay que aceptarlo en cada reconexión o reinicio.
    - Si el receptor rebota, puede quedar aceptado el dispositivo viejo; se arregla reanudando la transmisión.
    - El usuario decidió no agregar un parche `device_filter`.
  - Mando fantasma en Sunshine:
    - Al pasar del Moonlight oficial al mod, Sunshine dejó el mando del cliente anterior en el slot 0, sin responder.
    - Se liberó con "Cerrar sesión" en la app Steam desde Moonlight. Después, el servidor quedó libre (`currentgame=0`) y no quedó ningún mando virtual.
  - Release firmada con una clave propia (`CN=moonlight-mod`, SHA-256 `a4c55769…059b0db8`), instalada como `com.limelight.unofficial`. Build debug desinstalada.
  - VirtualHere: se desactivó el arranque automático, con el acceso directo movido a `%USERPROFILE%\VirtualHere\startup-backup\`. No se desinstaló nada.
  - Pendiente: recuperación tras el reposo del mando, latencia frente a VirtualHere, dos receptores a la vez y respaldo de la clave.
- 2026-12-02. La release se renombró a "Moonlight Mod" con el parche `0002`. Se instaló encima de la anterior con `install -r`, que conserva la vinculación y los ajustes. El PR upstream queda para más adelante.
- 2026-12-05. Mando con cable genérico (Nippongame, `0079:0006`) conectado al hub: en Google TV todos los botones hacían "OK". Diagnóstico por ADB (`dumpsys input`, `getevent -lp`, `Generic.kl`/`Generic.kcm`) y captura de los 12 botones con `getevent -lt`. Se agregó el parche `0003`.
  - En la transmisión, los botones no llegaban al PC y el 3/4 abrían YouTube: lo hacía el `HomeKeyService` del launcher (`app_keys` 190/191 y reinyección de teclas). Con el servicio apagado un rato por ADB (y restaurado después), 1, 2, 9, 10 y la cruceta llegaron bien, pero el 3/4 siguieron abriendo YouTube/Netflix: son teclas globales del sistema.
  - Se escribió el driver USB (`0004`). Primera versión con dos errores, corregidos con el descriptor real: el stick derecho X leía el byte fijo `00` (quedaba trabado a la izquierda) y cada lectura juntaba 8 reportes. Verificados en el PC con `xinput-monitor.ps1`: Y/B/A/X, Back, Start, L3, R3, Guide (9 + 10), cruceta con diagonales, ambos sticks, y el Blitz como mando 0 y este como mando 1 a la vez. Sin teclas globales durante la transmisión. Los gatillos 5–8 salieron al revés de lo supuesto y se corrigieron en `0003` y `0004`.
  - Gatillos verificados tras la corrección: de arriba = LB/RB, de abajo = LT/RT.
