# moonlight-mod

Versión modificada de [Moonlight para Android](https://github.com/moonlight-stream/moonlight-android). Sirve para que Moonlight reconozca, en un **Chromecast con Google TV**, el receptor USB de 2.4 GHz del mando **"Blitz won 2"** (ID USB `413d:2104`). Así se puede jugar por streaming desde el PC (Sunshine) con ese mando, sin depender de VirtualHere.

> Estado: **funciona**. La release ("Moonlight Mod", `com.limelight.unofficial`) está instalada en el Chromecast y reemplaza a VirtualHere. También soporta un mando USB con cable genérico estilo PS2 (`0079:0006`). Detalles, pruebas y pendientes en [PLAN.md](PLAN.md).

---

## Por qué existe este proyecto

### Configuración
- **Cliente:** Chromecast con Google TV 4K (nombre interno `sabrina`, Android 14) con Moonlight 12.2 de Play Store.
- **Anfitrión:** PC con Windows 11 y [Sunshine](https://github.com/LizardByte/Sunshine). Tiene ViGEmBus instalado.
- **Mando:** "Blitz won 2", inalámbrico de 2.4 GHz con receptor USB. El receptor está conectado al Chromecast mediante un hub USB-C (UGREEN).
- **Red:** todo en la red local.

### El problema
Con el receptor conectado al Chromecast, **el mando no responde**: ni los sticks ni los botones hacen nada.

### Diagnóstico (hecho por ADB con depuración inalámbrica)
1. El receptor se presenta como **"Microsoft Xbox 360 Controller"**, ID `413d:2104` (fabricante genérico). Tiene 3 interfaces USB:
   - **Interfaz 0: el gamepad, con clase `0xFF`, subclase `0x5D` y protocolo `0x01`.** Es el formato estándar de un mando Xbox 360 con cable (XInput). En Windows aparece con los IDs compatibles `USB\MS_COMP_XUSB10` y `USB\Class_ff&SubClass_5d&Prot_01`.
   - Interfaces 1 y 2: HID (un "teclado" o mando multimedia y un dispositivo del fabricante).
2. **El kernel del Chromecast no asigna ningún driver a la interfaz 0.** El driver `xpad` de Linux solo acepta mandos Xbox de fabricantes que tiene en su lista, y `0x413d` no está. Android solo ve la parte de teclado ("Microsoft Xbox 360 Controller Keyboard"), sin ejes ni botones de gamepad.
3. **El driver USB que trae Moonlight también lo rechaza.** `Xbox360Controller.canClaimDevice()` exige que el ID de fabricante esté en una lista fija (`SUPPORTED_VENDORS`), y `0x413d` no aparece. La opción "Override native Xbox gamepad support" no se salta esa comprobación.
4. Las combinaciones de botones habituales para cambiar el mando a modo D-Input o Android no funcionaron, y el fabricante no publica documentación.

### La solución provisional actual (VirtualHere) y por qué no alcanza
Ahora el mando funciona así: el servidor **VirtualHere** del Chromecast envía el receptor USB por la red al PC, y Windows lo reconoce como mando Xbox 360. Funciona, pero tiene límites:
- **Versión gratuita del servidor: un solo dispositivo a la vez.** No sirve para jugar de a 2 con un segundo receptor.
- **Sin licencia, el cliente de Windows no puede correr como servicio.** Hay que tenerlo abierto en la sesión del usuario.
- Añade un salto más por la red (USB sobre Wi-Fi) y dos programas extra que mantener.

### La idea
Como la interfaz 0 del receptor **ya cumple exactamente** lo que busca el driver Xbox 360 de Moonlight (`0xFF/0x5D/0x01`), alcanza con **añadir `0x413d` a `SUPPORTED_VENDORS`**. Con ese cambio, Moonlight debería:
- tomar el receptor directamente en el Chromecast, a través de la API USB Host de Android y sin root;
- enviar el mando al PC dentro de su propia transmisión, donde Sunshine lo convierte en un mando virtual;
- admitir **varios receptores** a la vez, para jugar de a 2 o más sin licencias;
- prescindir de VirtualHere.

## Cómo funcionaría

```
Mando ──2.4 GHz──▶ Receptor 413d:2104 ─▶ Hub USB-C ─▶ Chromecast
                                                        │  Moonlight (mod): su driver USB Xbox 360 lee la interfaz 0
                                                        │  y envía el mando en la transmisión
                                                        ▼  (red local)
                                              PC con Sunshine ─▶ mando Xbox virtual (ViGEm) ─▶ juego
```

## Qué se modifica

Los cambios son parches sobre upstream (`patches/`), que `scripts/build.ps1` aplica al compilar:

| Parche | Qué hace |
|---|---|
| `0001` | Añade `0x413d` a `SUPPORTED_VENDORS` en `Xbox360Controller.java`: el receptor del Blitz. Es el único imprescindible para ese mando. |
| `0002` | Nombre visible de la release: "Moonlight Mod". |
| `0003` | Traduce los botones del mando con cable `0079:0006` cuando llega por la entrada normal de Android (respaldo). |
| `0004` | Driver USB propio para ese mando, para que Android (sus teclas globales de YouTube/Netflix) no se quede con dos de sus botones. |

La app se compila con el `applicationId` de las versiones no oficiales (`com.limelight.debug` o `com.limelight.unofficial`), así que **convive con el Moonlight oficial** y no usa su identificador.

Detalles, pasos, verificación y riesgos: **[PLAN.md](PLAN.md)**.

## Licencia y créditos

Moonlight es © de sus autores ([moonlight-stream](https://github.com/moonlight-stream)) y se distribuye bajo **GPL-3.0**. Los cambios de este repositorio se derivan de ese código y se publican bajo la misma licencia. Este proyecto no está afiliado al proyecto Moonlight. Si el cambio funciona, la idea es proponerlo al proyecto oficial para que cualquiera con este receptor pueda usarlo.
