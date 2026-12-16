# Validación del módulo de Villa

## Entrega y alcance

Las siete herramientas del lector utilizan UIKit y escenas reales en cinco
Storyboards. No se ha sustituido UIKit por SwiftUI. Se mantienen los contratos
del lector, los inicializadores XIB de compatibilidad y los componentes
compartidos. Rama `codex/villa-storyboards`, [PR25 en borrador](https://github.com/margen-app/margen/pull/25), sin fusionar.

La base reconciliada es `a43f00787cae5212677a1f40e8d34feaff942a8d`: incluye las
entregas publicadas de Cristopher y Sebas. `20ebcfd` contiene el código de
aplicación validado; `f991987` y `7ab0916` añaden o ajustan solamente pruebas
y configuración de CI. No se atribuye a una revisión nueva el resultado de
una ejecución antigua.

## Ejecuciones comprobadas

| Código y ejecución | Entorno | Resultado real |
| --- | --- | --- |
| Base main `a43f007`, [49763662129](https://github.com/margen-app/margen/actions/runs/49763662129) | Xcode16.4, iOS18.5 | 223/223 iOS; backend aprobado. Referencia de regresión después de incorporar el trabajo del equipo. |
| Villa `20ebcfd`, [49765217290](https://github.com/margen-app/margen/actions/runs/49765217290) | Xcode16.4, iPhone16Pro, iOS18.5 | Compilación y 44/44 pruebas aprobadas: 17 Villa, 20 ReaderNavigation, 4 ReadingTools y 3 ReaderFolio. Backend aprobado. |
| Villa `f991987`, [49767424086](https://github.com/margen-app/margen/actions/runs/49767424086) | Xcode16.4, iPhone16Pro, iOS18.5 | 17/17 Villa aprobadas, 40 comparativas reales. Batería completa 239/240: falló la espera de presentación de Contenidos en IntegratedOfflineCaptureTests. No se presenta como una ejecución completa aprobada. |
| Villa `7ab0916`, [49770300226](https://github.com/margen-app/margen/actions/runs/49770300226) | Xcode16.4, iPhone16Pro, iOS18.5 | **Compilación y 240/240 iOS aprobadas**, incluidas 17/17 Villa. Backend Node/PostgreSQL: **72/72**, cero fallos. 40 comparativas exportadas, artefacto 16987095566; xcresult 16986127640. |
| Villa `7ab0916`, [49773234297](https://github.com/margen-app/margen/actions/runs/49773234297) | Xcode26.6, iPhone17Pro, iOS26.5 | **Compilación y 44/44 pruebas enfocadas aprobadas**, incluidas 17/17 Villa. 40 comparativas exportadas, artefacto 16987372046; xcresult 16987870306. El job backend se omite por diseño en este modo; su validación es la del full anterior. |

La última incidencia ocurrió durante una pausa del host de más de diez
segundos al cargar recursos de voz del simulador. Se amplió de 8 a 20 segundos
la espera específica de presentación de Contenidos. Se conserva la condición
real de montaje y finalización de transición; no se elimina la comprobación
ni se modifica el comportamiento de la aplicación para ocultar el fallo.
La repetición completa de `7ab0916` aprobó esa comprobación y las otras 239.

## Qué comprueban las 17 pruebas de Villa

- Carga real de las escenas, outlets, acciones y dependencias tipadas.
- Nota inicial extensa; guardar una sola vez; cancelar sin sobrescribir.
- Edición mediante callback; confirmación antes de eliminar; cita no localizable.
- Imagen vertical y horizontal, delegado de zoom, ajuste completo y cierre por toque.
- PDF real de dos páginas: selección y renderizado de la segunda página azul,
  sin sustituirla por la primera roja; proporciones y zoom.
- Búsqueda real en Core Data, consulta inicial, UUID, rango UTF-16 y ausencia de resultados.
- Contenidos vacío, secciones, marcadores, notas, fila actual y actualización
  después de eliminar la última nota; conservación de la posición guardada.
- Narración: seguimiento y cierre mediante callbacks, sin cambiar la posición.
- Detalle extenso con tamaño de texto de accesibilidad a 320 puntos:
  desplazamiento vertical, ausencia de desbordamiento horizontal y botones de 44 puntos.
- Comparación con las siete clases UIKit originales y los estados adicionales
  de Contenidos, con marcos equivalentes de controles.

Las pruebas de confirmación verifican que abrir y cancelar el diálogo no
elimina; no se afirma que se haya pulsado físicamente su acción destructiva.
Los callbacks y las pruebas del lector complementan esa comprobación.

## Revisión visual realizada

La referencia procede de `d3a3aba`; los tres archivos originales relevantes
son iguales en `1ee8795`. Las clases de referencia están únicamente en el
target de pruebas. La comparación monta las vistas en una UIWindowScene
real, con los mismos documentos, imagen y PDF.

En `20ebcfd` se descargaron y examinaron las siete hojas de comparación de
iOS18.5. Después se amplió la captura a diez estados, a 320 y 402 puntos,
claro y oscuro. En `f991987` se obtuvieron 40 parejas: **36 presentan
diferencia media de canales de color cero**. Las cuatro restantes son el
visor de imagen, cuyo recorte heredado se corrigió expresamente. Se abrieron
también las hojas con Contenidos poblado, marcadores, notas y editor en reposo.

Se examinaron las diez hojas de la repetición final `7ab0916`: 40 parejas de
iOS18.5. En esta ejecución, 30 tienen diferencia cero; dos de búsqueda tienen
un error normalizado inferior a 0.000003, y cuatro del editor muestran distintas
alturas en el borde inferior durante la captura del teclado. Las restricciones
originales de keyboardLayoutGuide se conservan y la prueba de marcos, tomada
antes de drawHierarchy, aprueba para ambos editores. Esa variación entre
capturas no se oculta ni se presenta como igualdad píxel a píxel del editor.
Las otras cuatro diferencias son el recorte de imagen corregido.
La revisión de fuentes y controles no encontró un rediseño introducido por
la migración. La galería se entrega junto con las mediciones y BUILD-INFO.

Se repitió la inspección de las diez hojas finales en **iOS26.5**: 40 parejas,
32 con diferencia cero; las cuatro del editor coinciden también en píxeles.
Otras cuatro, de PDF, detalle y búsqueda, tienen diferencias normalizadas
inferiores a 0.00034. Las cuatro restantes son la corrección explícita de
imagen. Se revisaron tipografía, márgenes, jerarquías, selección, celdas,
contenidos vacíos, acciones, portada de Narración y ambas apariencias. Los
controles nativos de iOS26 se comparan con la referencia en el mismo sistema,
sin atribuir a la migración los cambios propios del sistema operativo.

Las dos galerías finales contienen **80 parejas reales**. Son fixtures de
simulador, no fotogramas extraídos del vídeo del equipo.

La referencia aparece a la izquierda y el Storyboard a la derecha. La métrica
no acredita todos los estados posibles ni una identidad absoluta. Las capturas
de reposo desactivan temporalmente UIView animations dentro del helper de
XCTest, y restauran su valor: no constituyen una prueba de animación.
Las capturas vacías de una tentativa inicial fueron rechazadas como evidencia.

### Diferencia intencional

El UIScrollView original no definía el tamaño de contentLayoutGuide y
recortaba la imagen en la esquina. Se relacionó su tamaño con frameLayoutGuide
en la escena y el XIB. Se conserva imagen, fondo negro, aspectFit, zoom hasta
5 y cierre por toque. No se alteró la referencia para simular igualdad.
Los detalles de los demás ajustes están en [villa-fidelidad.md](villa-fidelidad.md).

## Comprobaciones locales y reproducción

`python scripts/check-villa-storyboards.py` y `git diff --check` aprobados.
El script verifica XML, identificadores, conexiones, factories, rutas y
registros del proyecto; no reemplaza la compilación nativa.

En Actions, ejecutar Margen CI sobre esta rama, modo `villa` y toolchain
`default` o `ios26`. Para la regresión de toda la aplicación, elegir `full`.
Descargar `Margen-Villa-Comparacion-<SHA>` y consultar BUILD-INFO.json,
manifest.json y adjuntos villa. El SHA de una ejecución pull_request es el
merge de prueba de GitHub; el head de la rama se registra por separado.

## Historial de incidencias y límites

- Las primeras revisiones compilaron con Xcode26.6/iOS26.5. La validación
  enfocada de `1eb65e7` aprobó 36/36, con 9 pruebas Villa de aquel momento.
  Es evidencia histórica; no se presenta como la validación del código final.
- `8135986` aprobó 230/232 de la batería iOS26. La espera fija de cancelación
  y una captura de la galería fallaron. La cancelación ahora espera al cierre
  real y pasa en iOS18; la ejecución histórica no se declara aprobada.
- Varias ejecuciones no obtuvieron runner de macOS por falta de capacidad.
  Otra agotó simctl durante el arranque en frío. Son fallos de infraestructura,
  no pruebas omitidas presentadas como aprobadas. Se añadieron reintentos de
  descubrimiento del simulador; no reintentos automáticos de XCTest fallidas.
- No se abrió la interfaz gráfica de Interface Builder desde Windows; ibtool
  compila los recursos y XCTest carga sus escenas y conexiones en el Mac de CI.
- No se realizó validación física de VoiceOver, teclado de un iPhone real ni
  aceptación visual de todos los documentos. La geometría de texto grande sí
  tiene una comprobación nativa automatizada identificada arriba.
- No se conectaron ni probaron proveedores reales, ni se alteraron Core Data,
  REST, OCR, AppTheme o los módulos de los otros integrantes respecto a main
  integrado. Las pruebas backend son las existentes del equipo.
- El full final no registra conflictos de restricciones. Sí aparecen avisos
  de modelos Core Data repetidos en los fixtures y cinco símbolos de XIB del
  equipo no encontrados (arrow.down.circle, exclamationmark.circle,
  text.book.closed, arrow.uturn.left.circle y text.quote). Se comprobaron
  también en el log del full de main `a43f007`; no se cambiaron recursos de
  otros módulos ni se declara un registro global libre de avisos.
- La primera integración quedó en un commit conjunto; no se reescribió la
  historia compartida para aparentar commits originales separados por pantalla.

La guía [villa-estudio.md](villa-estudio.md) permite explicar el módulo al
profesor. Las limitaciones anteriores deben mantenerse al presentar la entrega.
