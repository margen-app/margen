# Margen V8.1 — Auditoría de calidad

La auditoría parte del [build 65.1](https://github.com/margen-app/margen/actions/runs/48908231089), SHA `ecd468b5100635becabdb359d7989019964f861a`. El registro de Full confirma 192/192 XCTest y 71/71 pruebas backend, 263 en total. `BUILD-INFO.json` y `MANIFEST.json` confirman 76/76 PNG nativos, sin faltantes ni rechazados. CI compiló y empaquetó la aplicación ARM64 de simulador para Appetize. La revisión visual usó ese artefacto y se concentró en el lector, la narración, Repaso y las notas. Inicio, Biblioteca y Mi repaso conservan Reading Companion.

## Hallazgos y correcciones

| Hallazgo | Evidencia y causa | Corrección |
| --- | --- | --- |
| E14 · Título intermitente | «Don Quijote» se ve en Scroll, Páginas, oscuro y guía Sepia. Falta en Sepia sin guía, selección contextual, reproducción, pausa, reproductor con texto grande y resaltado. También falta en un lector presentado en un navegador independiente. El problema se manifiesta en la cabecera personalizada montada antes de cargar el título. Los PNG no identifican la restricción concreta de UIKit que la oculta. | Volver a `UINavigationItem.title` con apariencia propia del lector. UIKit dimensiona el título junto a Back y los controles. Las capturas afectadas ahora comprueban que el título esté montado y visible. |
| E08/E09 · Narración continua | Los PNG históricos de audio representan reproducción de un fragmento o preparación del libro. Ninguno acreditaba el avance de «Escuchar desde aquí». La acción ya estaba en Más opciones → Herramientas de lectura, junto al control de seguimiento. | Mantener el acceso existente y mencionar «Escuchar desde aquí» en la indicación de VoiceOver de Más opciones cuando hay una posición. Ejecutar la ruta de narración con señales controladas en una prueba del lector y exportar sus estados. |
| Repaso · Respuestas | En los PNG de cuestionario claro y oscuro con texto grande, los indicadores quedan al inicio y el texto corto aparece al extremo opuesto. El botón usaba alineación de contenido `.fill`. | Alinear al inicio el contenido del botón. Mantener área táctil, indicador, estado seleccionado y salto de línea. |
| E10 · Consentimiento | La prueba de geometría pasó en 65.1. El manifiesto no tenía una captura específica del consentimiento de Repaso. | Añadir un PNG desde una sección alcanzada de *Don Quijote*. Comprueba texto y switch visibles, consentimiento apagado y generación deshabilitada. La inspección visual de este nuevo PNG sigue pendiente. |
| E03 · Detalle de nota | El PNG `MargenOffline-v8-nota-detalle-fixture.png` muestra un chevrón azul junto a los controles ciruela. El navegador de Contenidos no aplicaba el tinte de Reading Companion. | Aplicar el tinte adaptativo a esa barra. La captura verifica tinte, Back nativo y posición guardada. |

## Pruebas y evidencias previstas

- `testNativeDocumentTitleStaysVisibleWithBackInBothReadingModes` monta una obra de nombre largo desde Biblioteca y comprueba la cabecera con Back durante selección, en Sepia, en Páginas y con Dynamic Type. La galería amplía las validaciones de los PNG históricos del lector.
- `testCaptureContinuousNarrationWithControlledSpeechEvents` comprueba que el menú ofrece la acción habilitada y que el seguimiento está inicialmente apagado. Ejecuta el manejador del lector con un sintetizador de prueba que emite eventos controlados de AVFoundation. Verifica preparación, reproducción, pausa/reanudación, selección manual, avance tras finalizar un bloque, seguimiento al comenzar el siguiente, conservación del avance guardado, recuperación tras cancelación y descarte de un callback antiguo después de Detener. Los botones del reproductor se accionan como controles UIKit. La acción del menú se inspecciona y su manejador se ejecuta directamente.
- La prueba existente del cuestionario mide la separación entre indicador y texto y el salto de línea de una respuesta larga a 320 y 402 pt, con tamaño normal y Accessibility Medium. E10 y E12 conservan sus aserciones anteriores.
- Las pruebas con eventos controlados no sintetizan ni reproducen sonido. El recorrido E09 del iPhone ejecuta `AVSpeechSynthesizer` por la ruta real de la app. Registrar por separado el callback de arranque, el texto destacado y el primer sonido audible. El modo local funciona sin conexión. Deepgram conserva su consentimiento y alcance actuales.

| PNG añadido | Qué debe verse en macOS |
| --- | --- |
| `MargenOffline-v8-1-narracion-activa-fixture.png` | Cabecera con la obra, texto en pantalla y estado «Narrando desde aquí». |
| `MargenOffline-v8-1-narracion-pausa-fixture.png` | Estado «Narración en pausa» y acceso a Reanudar. |
| `MargenOffline-v8-1-narracion-seleccion-fixture.png` | Selección manual con las acciones del texto mientras el reproductor sigue activo. |
| `MargenOffline-v8-1-narracion-seguimiento-fixture.png` | Tercer fragmento alcanzado por seguimiento y reproductor activo. |
| `MargenOffline-v8-1-repaso-consentimiento-fixture.png` | Aviso, switch completo y acción Generar desactivada. |

Se mantienen **192** métodos XCTest anteriores y se añaden **2**. Se conservan los **76** nombres del build 65.1 y se añaden **5**. El exportador espera **81** PNG en Full y **72** en Visual. Se conservan los seis modos de CI y las 71 pruebas backend. `reader-experience` incluye el nuevo método de narración como diagnóstico.

## SQLite y ciclo de vida

El log de 65.1 registra `vnode unlinked while in use` en `Margen.sqlite`, `Margen.sqlite-wal` y `Margen.sqlite-shm` bajo `AudioManifest-…`, durante `testPreparedAudioManifestPersistsStateAndSurvivesReopen`. Está presente también bajo `V2Migration-…` en la misma clase. Ambos fixtures retiraban el primer almacén, reabrían la base y borraban el directorio con el segundo almacén aún asociado al coordinador.

`ReadingToolsTests.swift` conserva el contenedor activo durante el fixture. Al salir, reinicia su contexto, retira los almacenes del coordinador y solo entonces borra el directorio. Si falla el cierre, la prueba informa el error y conserva los archivos. Se mantienen las aserciones de reapertura y migración.

En las rutas revisadas de producción, eliminar un documento confirma el guardado de Core Data y limpia por separado el archivo fuente, figuras y caché de audio. Quitar audio preparado o vaciar la caché opera sobre registros y archivos de caché, sin desvincular el SQLite activo. El registro de 65.1 no demuestra corrupción de producción. Aparecen avisos similares en otros directorios UUID temporales, cerca de tres pruebas de migración V1, progreso y Repaso persistido. Esos fixtures quedaron fuera de este cambio. Revisar el log del candidato por nombre de directorio para comprobar la desaparición de los avisos de `AudioManifest` y `V2Migration`.

## Protocolo de iPhone para Emanuel

**Preparación.** Anotar SHA, build, modelo, versión de iOS, tamaño de texto, tema, orientación, batería y ruta de audio. Usar la misma edición de cada archivo en los dos builds comparados. Preparar un TXT con al menos tres párrafos cortos que se distingan al oído, uno lo bastante largo para cruzar página y texto con tildes y emoji. Añadir *Don Quijote* incluido, un PDF digital y un documento grande desechable con notas y audio guardado. Usar *Ideas* solo si se dispone de la misma edición autorizada que originó el reporte. Reservar un entorno de ensayo autorizado para funciones conectadas.

**Medición.** En Instruments abrir Points of Interest junto con Time Profiler, Animation Hitches y Allocations. Seguir las condiciones y presupuestos de [rendimiento V8](v8-performance.md). Comparar base y candidato con el mismo dispositivo y material, separando arranque frío, caché fría y caché caliente. Registrar 20 muestras por combinación principal con p50, p95 y peor caso. Separar «estado de reproducción activo» de «primer sonido audible». Para lo segundo, grabar en una sola pista el toque visible y la salida de audio con el mismo altavoz o auricular y micrófono externo. Conservar trazas y tiempos brutos. Los umbrales del protocolo son objetivos, no mediciones de esta auditoría.

| ID | Recorrido y señal de aprobación |
| --- | --- |
| E01 | Abrir el TXT corto, el EPUB y el PDF ya importados con y sin avance guardado. Medir desde el toque hasta el primer texto legible. Medir la importación por separado. Consultar `Root to tabs ready`, `Reader setup` y `First reading content laid out`. |
| E02 | En Páginas con Curl, avanzar, retroceder, cancelar un arrastre y cruzar el límite de un capítulo. Repetir en paisaje y con Reducir movimiento. El avance queda en la página de destino solo al completar el paso. |
| E03 | Crear una nota, salir y volver a Contenidos → Notas. Abrirla, leer cita y cuerpo y regresar. La posición solo cambia al elegir «Ver en el texto». Editar y reabrir para verificar persistencia y comprobar Back con VoiceOver. |
| E04 | Tocar una palabra, seleccionarla con pulsación larga y seleccionar un párrafo desde Más opciones. Comparar Scroll y Páginas. El toque común conserva lectura y posición. Las herramientas aparecen con selección explícita. |
| E05 | Alternar Inicio, Biblioteca y Repaso y volver del lector. Con Reducir transparencia y en orientación horizontal, comprobar una sola barra y que cada pestaña conserve su regreso. Anotar las versiones de iOS ensayadas. |
| E06 | Guardar una nota, un resaltado y un marcador. Confirmar que la lectura sigue disponible y que VoiceOver anuncia el resultado. Revisar por separado que errores y consentimientos sigan siendo explícitos. |
| E07 | Borrar el documento desechable con archivos de audio, mientras otra importación continúa. Repetir con el mismo documento en curso si se puede recrear. Verificar que la lista responde, que solo desaparece la obra indicada y que sigue borrada tras reabrir. Medir `Document deletion commit` y `Document deletion cleanup` por separado. |
| E08 | Desde un pasaje conocido, reproducir con seguimiento apagado y dejar que avance dos bloques. Comprobar viewport y posición guardada, seleccionar texto durante reproducción y revisar el avance al reabrir. |
| E09 | Sin red, usar Más opciones → Escuchar desde aquí en mitad de una página. Grabar primer sonido, palabra destacada y movimiento del viewport. Probar pausa, reanudación, avance, seguimiento apagado/encendido, interrupción y recuperación, Detener y apertura de otro libro. Usar `Audio command to playback state` y `Reader audio playing state`. Probar Deepgram aparte solo con consentimiento y entorno de ensayo. |
| E10 | Abrir consentimiento de una sección alcanzada. Comprobar texto y switch en vertical, paisaje y Dynamic Type, incluida su etiqueta con VoiceOver. Generar solo debe habilitarse con el switch activado. Comprobar las respuestas cortas y largas junto a sus indicadores. |
| E11 | Alternar Scroll/Páginas tres veces desde mitad de un párrafo dividido y después de abrir una herramienta. Repetir en frío y caliente. Comprobar el mismo ancla y registrar `Compose visible reading window` y `Reading mode transition`. |
| E12 | Comparar estrecho, normal y amplio en ambos modos con texto, figura y título. Repetir tras girar y con texto grande. Confirmar márgenes consistentes dentro del área segura y que el PDF original conserva su encuadre. |
| E13 | Avanzar por un cambio de sección en Páginas con reproducción y texto grande. El indicador corresponde al tramo visible y queda íntegro y accesible con VoiceOver. |
| E14 | Abrir obra de título largo desde Inicio y Biblioteca. Mantener visible la cabecera al cambiar modo y tema, y durante audio y selección. Confirmar que Back devuelve a la pestaña de origen y VoiceOver anuncia el título completo. |
| E15 | Comparar la misma edición de *Ideas* en Apple Books y Margen, alineando capítulo y tamaño aproximado. Registrar portada, títulos, citas, orden, figuras y saltos. Si falta la edición, anotar pendiente y usar *Don Quijote* como control. |
| E16 | Leer un párrafo que cruza páginas, un encabezado al pie y una figura. Revisar continuidad y caracteres, repetir con otro tamaño de letra y paisaje, y distinguir huecos del paginador de saltos editoriales legítimos. |

Anotar **aprobado**, **falló** o **pendiente** para cada fila con SHA, archivo, modo, pasos y evidencia. Para cualquier salto, anotar párrafo anterior, esperado y observado. Medir el audio audible en hardware por separado de los PNG y de los callbacks.

## Validación pendiente y trazabilidad

En Arch Linux pasaron el análisis sintáctico de los siete Swift modificados, la validación XML, `actionlint`, `git diff --check` y la prueba del exportador con PNG válido y truncado. También se contrastaron los nombres previstos con el manifiesto descargado. El candidato necesita compilación con UIKit, XCTest en macOS, inspección de las cinco capturas y los recorridos de iPhone. Revisar especialmente la cabecera nativa con texto grande, la selección durante seguimiento y los avisos de los dos fixtures SQLite. Appetize y los PNG offline sirven para revisar interfaz. La salida audible, el rendimiento y las funciones conectadas requieren su propia ejecución.

| Commit | Alcance |
| --- | --- |
| `8cfaade5492e081ce7590b1fbfa101378458d3fe` | Cierre de almacenes de prueba SQLite. |
| `850395fde199a128f65b1ed1de7d6cdee69cf837` | Título nativo y comprobaciones del lector. |
| `3fd6dd894e21eaa7bf38d0313d166311f9d63910` | Alineación de Repaso, consentimiento y nota. |
| `a810b513805e02ed21da19d1f0f7392ec414c873` | Narración, cobertura y manifiesto. SHA final de implementación. |

La auditoría se guarda en un commit de documentación posterior. La única ejecución nativa citada en este informe corresponde al SHA base `ecd468b`.
