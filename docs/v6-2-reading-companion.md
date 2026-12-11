# Margen V6.2 · Cierre de Reading Companion, fase 1

La fase parte de `bb3a73ef8d591b9ef5143d2b52ab1a90bb3ca403` en `feat/sebastian-margen-v6-companion`. El [build 57.1](https://github.com/margen-app/margen/actions/runs/48700891357) compiló UIKit, ejecutó 177 XCTest y registró 16 aserciones fallidas en dos métodos. El backend aprobó 71 de 71. El manifiesto incluyó 65 PNG, de los cuales 64 son diferentes. El ZIP ARM64 para Appetize se exportó. Las observaciones de la interfaz corresponden a esos PNG nativos.

## Regresiones y criterios de cierre

| Caso | Hallazgo del build 57.1 | Cambio y comprobación pendiente |
| --- | --- | --- |
| Audio del fragmento | Auto Layout reportó ancho ambiguo en ambos relojes y posición horizontal ambigua en el tiempo restante. El reloj restante recibió 104 pt y requería 131,252 pt. La fila incluía un espaciador con separación propia fuera del cálculo del presupuesto. Los controles medían como mínimo 44 pt y podían ocupar más del ancho contabilizado. La alternativa dividía los relojes en dos filas aún cuando podían entrar juntos al cambiar de lugar la velocidad. La barra alcanzó 262 pt. | Medir cada reloj con su fuente aplicada, fijar ambos anchos y anclar la fila compacta a su borde de lectura. Los botones de icono tienen tamaños explícitos de 44 y 48 pt. Con texto accesible el estado recibe una fila completa y el transporte puede distribuirse junto a la velocidad. El umbral se mantiene en 250 pt. El XCTest cubre tamaño normal, accesibilidad mediana y máxima, tres estados del reproductor y el estado de error. |
| Guía de línea | Para el primer caso el viewport medía 393 × 600 pt. La referencia TextKit puso la fila en y = 335,17 y la banda la cubrió. Al consultar el caret después del layout, la propia traza registró el marco del bloque en (0, 0, 113,33, 76,67) y el caret en y = 65,67. Los bloques de prueba tenían la traducción de máscara deshabilitada y se colocaban por frame dentro de un scroll sin restricciones. El test calculó el desplazamiento con la geometría previa al cambio de marco. Tras el desplazamiento la banda fue nil, pero la prueba no comprobaba que la segunda fila siguiera en el viewport. | Anclar el scroll y ambos bloques a sus guías, resolver el layout antes de medir y verificar que el marco se mantenga estable. Después del scroll, exigir que la segunda fila real esté centrada antes de evaluar la banda. La referencia de TextKit sigue siendo independiente del hit test del controlador. Se conservan las comprobaciones del caret, la altura, las dos filas vecinas, la zona táctil y el viewport vacío. Volver a ejecutar en macOS para determinar si persiste algún defecto de producción. La máscara, el color del papel y los gestos se conservan. |

Los 131,252 pt del reloj restante concuerdan con el avance tipográfico de Plus Jakarta Sans Regular a 38 pt. El reloj transcurrido del mismo caso requiere 103,28 pt. Con sus anchos redondeados, 8 pt entre relojes y un objetivo de 44 pt para detener, la fila estrecha necesita 296 pt al alojar también esa acción. En el viewport de 320 pt con márgenes accesibles de 6 + 4 pt por lado quedan 300 pt. Esta comprobación de ancho no sustituye la medición de altura nativa.

## Pulido de las pantallas aprobadas

- **Inicio.** La obra, el estado y la sección tienen niveles distintos. La sección admite una línea con truncamiento en tamaños normales y todas las líneas en tamaños de accesibilidad. VoiceOver recibe el título guardado completo. El índice del libro sigue dando acceso al título de la sección original. «Elegir otro texto» se conserva como alternativa contextual a continuar y se muestra solo si hay una obra. En el estado vacío, la acción principal sigue llevando a Biblioteca.
- **Biblioteca.** La cubierta tipográfica usa el título real, una regla fina, las superficies propias de cada formato y el sello Margen. Su tipografía forma parte de la miniatura. El título contiguo completo sigue usando Dynamic Type y es el nombre accesible. La entidad `ReadingDocument` carece de un campo de autor fiable, así que la cubierta no incorpora autor. EPUB y PDF conservan sus vistas previas locales.
- **Mi repaso.** La obra encabeza la ficha de avance y cada intento guardado. La sección, fecha y puntuación siguen disponibles con una jerarquía secundaria. El scroll conserva la reserva de la cápsula.

La paleta, la tipografía de producto, el archivo oficial de Margi, el ancho de la cápsula y las dos variantes del estante permanecen como en V6.1. Véase la [comparación anterior](v6-1-art-direction.md).

## Inventario para aprobar la fase 2

La migración propuesta separa el marco de producto del papel del lector. Las hojas generales podrán adoptar `Companion.canvas/text/muted`, lila para selecciones, ámbar para acciones principales, oliva para registro y `Companion.rule` para divisores. Los estados de advertencia, éxito y destrucción conservarán su significado y su texto. `Interface.card`, `action`, `styleNavigation`, `emptyState` y los configuradores de botones se deben auditar por consumidor antes de cambiar sus valores por defecto. Deben seguir compartiendo la tipografía y la geometría aprobadas.

| Pantalla y evidencia del 57.1 | Código y tokens por revisar | Elementos que permanecen independientes |
| --- | --- | --- |
| Lector, controles y selección · lector en scroll, páginas, sepia y guía | `ReaderViewController`, `ReaderBlockViews`, `SelectionActionsBar`, `ReaderPageIndicatorView` y `LineGuideController`. Marco, SF Symbols, `TabContent.accentText` e `Interface.styleNavigation`. | `ReaderSettings.Theme`, color de papel y tinta, fondo sepia `#F6EFDA`, tipografía elegida, offsets, selección, resaltados y opacidad de la guía. |
| Audio del fragmento · preparación, reproducción, pausa, error | `ReaderBottomBarView`, `ReaderPlayerBarView` y `ReaderSpeechErrorRow`. Fondo `Interface.player #1C1A20`, texto `playerSecondary #D1CAD5`, `TabContent.orange #FF771C`, `peach`, `accentText` y `Interface.warning`. | Fondo del documento, jerarquía de control en cualquier tema, tiempos, audio y caché. |
| Audio del libro · sin descarga, oscuro | `BookAudioSheetViewController` en `ReaderSheets.swift`. `TabContent.canvas/peach/orange`, `Interface.player` e ilustración local `ListeningBook`. Alinear CTA, progreso y grupos de error o recuperación. | Consentimiento Deepgram, estados de preparación, caché, cancelación y reproducción. |
| Ayuda del fragmento · hoja y editor oscuro | `ParagraphHelpViewController`, `HelpSectionView`, `Interface.card`, `TabContent.canvas`, selección y `tertiarySystemFill`. Unificar cabecera, cita original, panel de resultados y errores. | Fragmento, scroll con teclado, selección, resultados existentes y consentimiento. |
| Pista y Claro · herramientas visibles en la hoja | Selector y paneles de `ParagraphHelpViewController`. Pista usa `peach` y Claro usa `lavender`. Evaluar ámbar y lila conservando iconos y etiquetas diferenciadas. | Semántica de cada modo, resultados, reintentos y citas. Las respuestas conectadas requieren un ensayo autorizado. |
| Explícalo tú · borrador local en la captura oscura | Mismo controlador. Botón `rose`, cursor `accentText`, editor y comparación sobre superficies de sistema. Revisar foco, contraste y relación con la cita. | Borrador, consentimiento, comparación con Claro y comentarios sin puntuación. |
| Cuestionario y resultados de Repaso · resultado guardado de prueba | `RepasoViewController`, `ConsentScreen`, `QuizScreen`, `ResultsScreen` y `RepasoScrollScreen`. Usan `TabContent.canvas/surface/accentText/lavender`, `Interface.selection/warning` y separadores de UIKit. El resultado ya reconoce a Margi con `Companion.lilac`. | Elegibilidad, generación de tres preguntas, citas, puntuación, intentos y retorno al texto. |
| Índice, marcadores y notas · tres estados del selector | `ReaderContentsViewController` y `NoteEditorViewController`. `lavender` para selección, `raisedSurface` para selector, `surface` para filas y `accentText` para glifos y edición. | Sección actual, marcadores, contenido de notas, anclas y acciones de edición. |
| Búsqueda · resultados para Quijote | `BookSearchViewController`. `raisedSurface` en la entrada, `surface` en resultados, `accentText` en el tinte y énfasis de coincidencias. | Texto original, coincidencia, navegación al resultado y teclado. |
| Temas y ajustes · muestra y movimiento | `ReaderSettingsViewController`. `canvas/surface/raisedSurface`, `Interface.selection`, contorno de acento y acción destructiva de caché. Migrar la hoja, paneles y selección. | Las cuatro muestras deben representar Sistema, Claro, Oscuro y Sepia reales. Se conservan preferencias, fuentes de lectura, paginación, márgenes y Reduce Motion. |
| Cuenta · modo invitado y oscuro sin configurar | `AccountViewController`. `palette.canvas/accentText`, `Interface.card`, etiquetas y campos semánticos. Alinear el acceso opcional y sus estados con Inicio. | Sesión, estadísticas y consentimiento. La captura offline corresponde a la cuenta sin configurar. |
| PDF · original claro y oscuro | `PDFPageImageViewController` en `PDFSupportControllers.swift`. Revisar fondo de la pantalla y cabecera de la hoja. | Matriz, proporción, zoom y píxeles del PDF original. |
| OCR · página pendiente antes de reconocer | `ScannedPagesViewController` y estados OCR del lector. `TabContent.canvas/accentText/orange` y `Interface.selection/warning`. Migrar privacidad, reconocimiento, error y guardar como estados distintos. | Vision local, revisión del resultado, orden de montaje de restricciones y persistencia. |
| Apertura · variante clara y oscura | `LaunchOverlayView`. Fondo `TabContent.canvas`, marca y Margi transparente local. Armonizar con el lienzo de Inicio. | Archivo oficial, tiempo de apertura, AppIcon y animaciones a cargo de Villa. |

El orden propuesto tras aprobación es marco del lector y hojas compartidas, luego audio y ayuda, después Repaso y el resto de superficies. Evaluar cada bloque en el mismo estado y viewport del 57.1, con Claro, Oscuro y Sepia del lector, texto extremo, VoiceOver y Reduce Motion. Las rutas con proveedores requieren ensayos autorizados. Esta fase queda como inventario.

## Evidencias y ejecución

Se conservan los 65 nombres del 57.1. Los PNG `MargenOffline-navegacion-repaso-oscuro` y `MargenOffline-repaso-oscuro` tienen el mismo SHA-256 en ese build. Es intencional que ambos muestren Mi repaso sin posición guardada en oscuro. El primero comprueba la selección nativa de la pestaña y su pila de navegación. El segundo registra el estado de la pantalla antes de preparar una posición y un intento.

| Evidencia nueva | Estado |
| --- | --- |
| `MargenOffline-v62-inicio-final-texto-grande.png` | Inicio en Dynamic Type máximo, al final del scroll. Repasar e Importar quedan íntegros sobre la cápsula. |
| `MargenOffline-v62-escuchar-texto-grande-fixture.png` | Reproductor en Dynamic Type máximo, con reloj de 60:01 y tiempo restante de −63:00. Es un fixture de geometría. |

El exportador prevé **67 PNG en `full`**, **58 en `visual`**, **1 en `ocr`** y **27 mínimos en `inspect`**. El modo `reader-regressions` ejecuta dos XCTest, omite el backend, la galería y Appetize, y exporta `Margen-XCTest-<SHA>` junto a `Margen-Reader-Regressions`. Este último registra el resultado y los diagnósticos de ambos métodos.

Una vez autorizada y publicada la rama:

```bash
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v6-companion -f mode=reader-regressions
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v6-companion -f mode=full
```

Usar el ID de la ejecución selectiva y verificar el SHA de `BUILD-INFO.json` al descargar:

```bash
gh run download ID_DE_EJECUCION --repo margen-app/margen --name Margen-Reader-Regressions
```

En Linux pasaron 71 de 71 pruebas de backend con PostgreSQL 17 local. También pasaron la revisión del diff, Tree-sitter, XML de Storyboards y actionlint. Se comprobó la lista de argumentos del modo selectivo y se simuló la extracción de diagnósticos con `xcresulttool` sustituido en la prueba. Compilación UIKit, XCTest y aprobación de las nuevas capturas requieren macOS.
