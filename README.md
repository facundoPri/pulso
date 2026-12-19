<p align="center">
  <img src="docs/icon.png" width="88" alt="">
</p>
<h1 align="center">Pulso</h1>
<p align="center">Perfiles de pantalla, uso de GPU y estado térmico en la barra de menú de macOS.</p>
<p align="center">
  <strong><a href="https://github.com/facundoPri/pulso/releases/download/v0.2.0/Pulso-0.2.0-macOS.zip">Descargar Pulso 0.2.0 para Mac</a></strong>
  · <a href="https://github.com/facundoPri/pulso/releases/latest">Última versión y verificación</a>
</p>
<p align="center">macOS 13 o posterior · Apple Silicon e Intel · Interfaz en español</p>

Pulso elige entre los modos que macOS detecta para tu monitor. Podés conservar el texto nítido al trabajar, usar más Hz al abrir un juego y volver al escritorio al cerrarlo. Las reglas funcionan localmente. Si desconectás el monitor, seguís viendo las métricas de la Mac.

<p align="center">
  <img src="docs/perfiles.png" width="340" alt="Panel de perfiles con datos de ejemplo">
  <img src="docs/ajustes.png" width="340" alt="Reglas por aplicación y opciones de protección">
</p>
<p align="center"><em>Panel con un monitor y métricas simulados, junto a los ajustes reales sin pantalla externa.</em></p>

## Instalación

1. Descargá el ZIP, abrilo y arrastrá **Pulso.app** a **Aplicaciones**.
2. Abrí Pulso y buscá el icono de pantalla junto al porcentaje de GPU en la barra de menú. Funciona sin icono en el Dock.
3. Conectá el monitor en modo extendido. Si hay varios, elegí uno en el menú superior. Si ves **Control en pausa**, usá **Activar** para aplicar las reglas o elegí un perfil manual.

Esta versión tiene firma local (ad hoc) y carece de notarización de Apple. Si macOS bloquea la primera apertura, verificá el origen de la descarga. Si confiás en ella, seguí la [guía de Apple para abrir una app de un desarrollador desconocido](https://support.apple.com/es-es/guide/mac-help/mh40616/mac). También podés compilar el código de esta versión.

Para comprobar la descarga con el archivo de verificación de la misma versión, guardá ambos en la misma carpeta y ejecutá allí `shasum -a 256 -c Pulso-0.2.0-macOS.zip.sha256`.

## Perfiles

| Perfil | Cómo elige el modo |
| --- | --- |
| Diario | Conserva el tamaño lógico y la escala del escritorio con hasta 60 Hz. |
| Trabajo | Mantiene tamaño y escala. Prioriza 100 Hz y luego 120 Hz. Si hace falta, busca otra frecuencia compatible o vuelve a Diario. |
| Ahorro | Reduce la resolución lógica y conserva la proporción y la escala. La interfaz se ve más grande. |
| Fluido | Busca una frecuencia cercana a 75 Hz entre 72 y 100 Hz. Puede cambiar la densidad de píxeles. |
| Juego | Prioriza 120 Hz entre los modos de 100 a 240 Hz. Puede reducir resolución o nitidez. |

Cada fila indica el modo concreto de tu conexión. La resolución que muestra Pulso es la del escritorio lógico. Con HiDPI, la señal física puede ser distinta. La combinación de Mac, monitor, cable, adaptador y escala determina qué modos están disponibles. Cambiar de modo puede causar un parpadeo breve.

### Automatización

- En **Reglas y ajustes → Añadir**, elegí una app abierta y asignale un perfil. Las reglas se aplican al instante si Automático está activo y la pantalla está habilitada. Podés prepararlas antes de conectar el monitor.
- Las reglas habituales siguen a la app en primer plano. Juego tiene prioridad mientras el programa siga abierto, aunque cambies de ventana. Los ejecutables de Wine detectados también mantienen su regla hasta que se cierran. Algunos nombres pueden aparecer truncados.
- Elegir un perfil manual pausa la automatización. Activá **Automático** para volver a las reglas y al perfil base.
- En batería, bajo consumo, alimentación desconocida o presión térmica seria o crítica, Pulso limita los perfiles activos a 60 Hz. Espera 30 segundos estables antes de volver a permitir frecuencias altas.
- Pulso controla un monitor externo por vez. Ante cambios externos, pausa el control. Al salir o elegir otro monitor, intenta restaurar el modo inicial si sigue controlándolo. La pantalla integrada queda en modo de lectura.

### Compatibilidad y privacidad

Los perfiles necesitan un modo seguro de hasta 60 Hz a la escala de referencia. Las frecuencias que macOS informa como desconocidas, algunas escalas y los modos duplicados o virtuales pueden quedar fuera del catálogo. Pulso no crea modos personalizados ni cambia los FPS del juego.

La GPU se consulta con IOKit cada cinco segundos con el panel cerrado y cada segundo y medio al abrirlo. El gráfico conserva un minuto en memoria. El porcentaje representa actividad de GPU, no vatios. Si la métrica no está disponible aparece un guion. El estado térmico refleja la presión que informa macOS. No mide grados ni la temperatura del adaptador.

La app guarda preferencias y reglas en la Mac. Para aplicar las reglas consulta las apps en ejecución y, para Wine, los nombres de los procesos pertinentes del usuario. Funciona sin cuenta, telemetría ni servicios de red.

### Hardware probado

El prototipo se probó con una **MacBook Air M5 y un LG UltraGear 27GP950-B**. Con el adaptador HDMI de prueba se verificaron las señales de 3840 × 2160 a 60 Hz con escritorio HiDPI, 2560 × 1440 a 74,97 Hz y 1920 × 1080 a 120 Hz. También se comprobó el cambio de respuesta a Normal y la lectura posterior por USB.

La versión 0.2.0 se probó en la Mac con la pantalla externa desconectada. Las pruebas automatizadas reproducen los modos anteriores y otros catálogos, incluidos formatos verticales y ultrapanorámicos. Queda pendiente repetir las pruebas físicas con esta versión y verificarla en una Mac Intel.

El ajuste **Respuesta del panel** requiere una única pantalla externa reconocida y su cable USB de datos. Solo aparece para modelos con protocolo conocido. El cambio es manual, se verifica por lectura y puede persistir al cerrar la app. El transporte se basa en la [documentación del protocolo USB de Exo](https://github.com/hexawyz/Exo/blob/ceafb5dfe7ec668728230f9a9c574b7468520bcc/Docs/LG%2027GP950.md).

## Desarrollo

Con las herramientas de desarrollo de macOS y Swift Package Manager, ejecutá desde la raíz del repositorio los comandos que necesites.

| Comando | Resultado |
| --- | --- |
| `swift test` | Pruebas de perfiles, energía y reglas sin cambiar la pantalla. |
| `./script/build_and_run.sh` | Compila y abre la app local. |
| `./script/build_and_run.sh --build-only` | Genera `dist/Pulso.app` para la arquitectura local. |
| `./script/build_and_run.sh --release` | Genera la app universal con firma local, el ZIP y su SHA-256 en `dist/`. |
| `swift run pulso-cli estado` | Consulta una única pantalla externa desde la terminal. |

La app está en `Sources/Bar`, la selección de modos en `Sources/Perfil` y el enlace USB en `Sources/Panel`. Para usar el seguimiento de terminal en lugar de la barra, cerrá Pulso y ejecutá `swift run pulso-cli seguir trabajo`. Terminá con Ctrl+C.
