# Validación de Margen V8

## Base y procedencia de las evidencias

V8 parte de `f31f43e5cb154e04a7058099e11871bf8b0064a9` y quedó registrada en `d420b1d638e0e4ec94ea913735c0f1815766b061` en `feat/sebastian-margen-v8-experience`. La integración avanzó `main` local de `26a603004df258f534eb65f15eab40f0b6dcbd52` a `origin/main` en `e3deb128d6ef340c73b4aaa01026eeaada13172d` y luego a V8. Ambos pasos fueron fast-forward, sin conflictos. Se conservaron los commits de colaboradores y las ramas locales previas. GitHub seguía apuntando a `e3deb128` cuando se preparó la publicación.

Ya estaban incorporadas la biblioteca inicial (PR #10), las mejoras del lector, audio y Repaso (PR #11), las cuentas y estadísticas optativas (PR #12), la corrección de autenticación y migraciones (PR #13), la moderación y el bloqueo de versiones SwiftPM (PR #15), y la documentación de los PR #16 y #17. El fetch añadió la referencia remota `docs/complete-quality-pass`, cuyo commit `cb5aff1` ya formaba parte de `origin/main`.

| Evidencia | Qué se comprobó |
| --- | --- |
| V6.2, build 60.1 | El run `48712304459` terminó correctamente para `2fd906e15f03ac1c885ad917ef1679688d8e3032`. El archivo local `BUILD-INFO.json` confirma Debug, iOS Simulator, arm64 y configuración offline. El manifiesto tiene 67 PNG disponibles, cero faltantes y cero rechazados. |
| V7, build 61.1 | El [run `48832152403`](https://github.com/margen-app/margen/actions/runs/48832152403) corresponde a `f31f43e5cb154e04a7058099e11871bf8b0064a9`. Compiló UIKit, aprobó el job de backend y exportó Appetize ARM64. El `xcresult` registró 177 de 178 métodos aprobados y cuatro aserciones fallidas en `testCaptureAudioAndHelp`. El manifiesto exportó 74 de 74 PNG y registra el resultado XCTest como fallo. |
| Referencias de Emanuel | Queda pendiente comparar los materiales de Emanuel y la misma edición de *Ideas* en Apple Books y Margen. En el árbol revisado y en los archivos de handoff inspeccionados no apareció un archivo de *Ideas* ni un conjunto verificable de capturas asociadas a esa edición. |
| V8 en Arch Linux | 71 de 71 pruebas de backend aprobadas con Node 26.13.1 y PostgreSQL 17.12 temporal en loopback, sin omisiones. Pasaron `actionlint`, `git diff --check`, el análisis XML y el exportador con `xcresulttool` simulado. Tree-sitter aceptó los demás archivos Swift modificados. `EPUBExtraction.swift` conserva una cascada de diagnósticos presente en la base; los fragmentos cambiados se analizaron aparte. Esta herramienta no valida los tipos de UIKit. Los 178 métodos de V7 aparecen en la fuente V8, que declara 192 métodos en total. |
| Main local tras integrar V8 | Repetidas las 71 pruebas de backend, con PostgreSQL temporal y cero omisiones. Pasaron `actionlint`, `git diff --check`, la validación XML y de referencias a recursos y la prueba del exportador con PNG válido y truncado. El inventario confirma 192 métodos XCTest y 76 nombres de capturas esperados en Full. |
| V8, build 63.1 | El [run 48893112919](https://github.com/margen-app/margen/actions/runs/48893112919) compiló `0475c9f8906001b7ce7e3f2d9e089e510d21d68c` con Xcode 16.4 y SDK iOS Simulator 18.5 en modo `reader-experience`. Aprobó 82 de 84 métodos. E12 y E10 acumularon seis aserciones fallidas. Backend, galería y Appetize quedaron fuera de ese modo. |
| V8, build 65.1 | El [run 48908231089](https://github.com/margen-app/margen/actions/runs/48908231089) validó `ecd468b5100635becabdb359d7989019964f861a` en modo Full. Pasaron 192/192 XCTest, incluidos E10 y E12, y 71/71 pruebas backend. El manifiesto registra 76/76 PNG, sin faltantes ni rechazados. CI empaquetó y publicó el artefacto ARM64 de simulador para Appetize. |
| Validación nativa pendiente | Compilar y ejecutar XCTest sobre el SHA final de V8.1, revisar sus PNG y completar los recorridos de iPhone e Instruments descritos en la [auditoría V8.1](v8-1-quality-audit.md). |

En las cuatro capturas históricas revisadas, el modo Páginas conserva título y regreso pero muestra el marco de la imagen y el texto como elementos discretos. En Sepia, la guía cae sobre una línea real de esa muestra. El reproductor de prueba muestra tiempos y controles en texto normal y accesible. Esas imágenes corresponden al build 60.1. El reproductor allí usa estados de fixture y la grabación de tiempos de audio requiere una ejecución interactiva.

Las cinco capturas de Ayuda de 61.1 muestran el estado esperado, incluidas las cuatro etiquetas que fallaban en la aserción inmediata tras desplazar. El helper de la fixture las comprueba ahora después de la estabilización de la ventana, justo antes del render, y exige que la etiqueta montada tenga dimensiones positivas y quede completa dentro del viewport. Esta corrección del fixture requiere una nueva ejecución macOS.

## Estabilización del build 63.1

- **E12.** El registro mide el ancho de `BlockTextView` y su origen en el mismo espacio del lector. En márgenes amplios, los 302 pt de Scroll corresponden a 38 pt de preferencia más 12 pt de padding por lado. Los 326 pt de Páginas corresponden al ajuste normal de 26 pt más los mismos 12 pt. La composición y el montaje usan ahora el ajuste del controlador. La prueba mantiene 1 pt de tolerancia y comprueba 28, 38 y 50 pt efectivos por lado desde el área segura, con un caso asimétrico.
- **E10.** El registro muestra tres comparaciones de 51 pt de marco frente a 49 pt de ancho intrínseco. La contención falló en el caso horizontal de 402 pt. [UIKit coloca las restricciones sobre el rectángulo de alineación](https://developer.apple.com/documentation/uikit/uiview/alignmentrect(forframe:)). La fila reserva el espacio que indica la conversión nativa y la prueba compara anchos en el rectángulo de alineación con la tolerancia original de 1 pt. También exige que el marco completo quede en la fila, que se pueda alcanzar desplazando y que su centro reciba toques. Comprueba que generar requiere activar el consentimiento y se deshabilita al revocarlo. Los insets nativos exactos y el comportamiento al girar el iPhone se deben verificar en plataformas Apple.

En Arch Linux, las 71 pruebas backend pasaron con Node 26.13.1 y PostgreSQL 17.12 temporal en loopback. Pasaron `git diff --check`, `actionlint`, el análisis sintáctico de los siete archivos Swift modificados con Tree-sitter, el análisis XML y la comprobación del exportador con un PNG válido y uno truncado. Se conservaron los 192 métodos XCTest, los seis modos y los 76 nombres de captura para Full. El build 65.1 confirmó en macOS los dos métodos corregidos.

## Niveles de evidencia

| Entorno | Criterio |
| --- | --- |
| Linux, estático | Comprobar diff, contenido de recursos, declaraciones Swift, Storyboards, workflow y exportador de evidencias. |
| XCTest en macOS | Ejecutar el proyecto UIKit con SDK y simulador reales. Confirmar geometría, navegación y estados reproducibles. Conservar `xcresult`, manifiesto y SHA. |
| PNG de UIKit en simulador | Verificar qué contenido llegó al viewport y cómo se dibujó. Registrar formato, apariencia, Dynamic Type y si los datos son una fixture. |
| Appetize offline | Recorrer manualmente el `.app` ARM64, desde importación o Biblioteca. Usar documentos permitidos y datos aislados. Registrar cualquier limitación de audio, permisos o selección del navegador. |
| iPhone e Instruments | Medir hilos, fotogramas, memoria y latencia hasta audio audible. Verificar gestos, VoiceOver, audio local con el dispositivo desconectado y cambios de ruta si se incluyen en el ensayo. |
| Ensayo conectado autorizado | Verificar Deepgram, consentimiento, solicitudes, resultados y recuperación con las credenciales y el entorno de ensayo que proporcione Emanuel. Mantener la configuración fuera del código, el ZIP y los artifacts. |

## Publicar y validar V8

GitHub exige un PR para `main`. Tras recibir autorización, publica el commit de `main` local bajo el nombre de la rama V8 existente. El primer comando comprueba que el `main` remoto sigue incluido. Si la comprobación falla, revisa e integra los cambios de los colaboradores antes de publicar.

```bash
repo=margen-app/margen
ref=feat/sebastian-margen-v8-experience
git fetch origin && git merge-base --is-ancestor origin/main main && \
  git push origin "refs/heads/main:refs/heads/$ref"
```

Inicia los modos por separado. El grupo de concurrencia comparte la referencia y cancela ejecuciones anteriores de la misma rama. Usa el ID que devuelve el disparo o consúltalo con `gh run list`. Espera el diagnóstico antes de iniciar Full.

```bash
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=reader-experience
gh run list --repo "$repo" --workflow ios.yml --branch "$ref" --limit 5
gh run watch RUN_ID --repo "$repo" --exit-status
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=full
gh run list --repo "$repo" --workflow ios.yml --branch "$ref" --limit 5
gh run watch FULL_RUN_ID --repo "$repo" --exit-status
```

Con Full aprobado para el SHA publicado, abre el PR con la misma rama. Tras revisar los checks del PR, el merge con commit conserva los SHA de V8 y permite volver a sincronizar `main` local por fast-forward.

```bash
pr=$(gh pr create --repo "$repo" --base main --head "$ref" \
  --title 'Integrar Margen V8' --body 'Consolida V8 y la metodología de desarrollo sobre main.')
gh pr checks "$pr" --repo "$repo" --watch
gh pr merge "$pr" --repo "$repo" --merge
git switch main && git fetch origin && git merge --ff-only origin/main
```

| Modo | Alcance |
| --- | --- |
| `reader-experience` | XCTest enfocados en apertura, navegación, paginación, herramientas, caché de audio, eliminación, geometría y Repaso. Exporta `Margen-Reader-Experience`. |
| `reader-regressions` | Dos casos sobre el reproductor y la guía de línea. Exporta `Margen-Reader-Regressions`. |
| `full` | Backend, suite XCTest, galería de 81 PNG previstos en V8.1 y `.app` ARM64 para Appetize. |
| `visual` | `IntegratedOfflineCaptureTests` y 72 PNG previstos en V8.1. |
| `ocr` | Dos métodos centrados en apertura de OCR y un PNG previsto. |
| `inspect` | Reexportación y diagnósticos de una ejecución anterior con `-f source_run=RUN_ID`. Conserva el mínimo histórico de 27 PNG. |

En cada ejecución, guardar el resultado antes de que expire la retención y comprobar que `BUILD-INFO.json` coincide con el SHA publicado. Verificar en `MANIFEST.json` el modo, el resultado XCTest y la lista de evidencias faltantes o rechazadas. Un manifiesto completo puede coexistir con un error de XCTest.

```bash
sha=$(gh run view RUN_ID --repo "$repo" --json headSha --jq .headSha)
gh run download RUN_ID --repo "$repo" --name "Margen-XCTest-$sha" --dir results/xctest
gh run download RUN_ID --repo "$repo" --name Margen-Visual --dir results/visual
gh run download RUN_ID --repo "$repo" --name Margen-Appetize --dir results/appetize
```

Con Full y los archivos correlacionados, subir el ZIP ARM64 offline a Appetize para la revisión autorizada. Mantener el nombre del PNG y el identificador de ejecución en cualquier incidencia para relacionarla con el `xcresult`.

## Recorridos y comparaciones para aprobar V8

Registrar el resultado de cada criterio de [incidencias V8](v8-issues.md) con SHA, dispositivo, versión de iOS, documento, modo, apariencia y tamaño de texto. Repetir en anchos compactos de 320 y 375 pt donde los fixtures lo permitan, en 390–393 pt y en 430 pt. Probar orientación horizontal, claro, oscuro y Sepia, con tamaño normal y accesibilidad máxima. Activar VoiceOver, Reducir movimiento y Reducir transparencia en recorridos separados y comprobar orden de foco, acciones, contraste y acceso a los controles.

| Incidencia | Recorrido y aceptación |
| --- | --- |
| E01 · Rendimiento | Abrir EPUB con y sin posición guardada y TXT de control, cambiar páginas, alternar modos y abrir herramientas con Instruments. Comparar el mismo dispositivo, edición, posición, caché y tamaño de texto en base y candidato. Guardar trazas de Time Profiler, Animation Hitches, Points of Interest y Allocations. |
| E02 · Curva | Avanzar, retroceder y cancelar un arrastre desde el interior de un capítulo y en un límite de la ventana residente. Confirmar que solo cambia la página al completar el gesto. Repetir con Reducir movimiento. |
| E03 · Nota desde anotaciones | Entrar al índice, abrir una nota con su cita y cuerpo y comprobar que la posición de lectura permanece igual al cerrar. Pulsar la acción para ir al fragmento y verificar que abre el rango original en Scroll y Páginas. |
| E04 · Toque y selección | Dar un toque simple sobre una palabra, seleccionar un rango por pulsación larga y elegir explícitamente el párrafo completo. Confirmar en cada caso qué acciones aparecen, qué texto reciben y que las selecciones preservan el ancla. |
| E05 · Material de pestañas | Cambiar las tres pestañas sobre contenido desplazado. Confirmar que se ve una sola selección y que el último elemento queda accesible. Repetir con Reducir transparencia y en iOS 17.2 e iOS 26 cuando estén disponibles. |
| E06 · Confirmación local | Completar anotación, marcador y otras acciones locales con confirmación. Verificar que el resultado sea perceptible con VoiceOver y que el lector permita desplazarse, seleccionar o volver durante la confirmación. |
| E07 · Eliminación | Eliminar una obra grande, intentar abrir su entrada y comprobar la respuesta de Biblioteca. Reiniciar la app y verificar que se eliminó la obra correcta, que la biblioteca predeterminada respeta la eliminación y que el hilo principal sigue respondiendo mientras se completa el borrado. |
| E08 · Audio sin salto | Abrir Escuchar desde una selección y narración desde la barra en una instalación limpia. Avanzar el audio o navegar manualmente, pausar y detener. Verificar que viewport y posición guardada cambien solo por navegación del usuario mientras Seguir narración está desactivado. |
| E09 · Narración y sincronía | Activar Seguir narración y narrar con la voz del iPhone desde una página que empieza en una continuación. Comparar señal de inicio real, fragmento audible, palabra resaltada y bloque visible. Verificar el paso a otro bloque, pausa, reanudación, velocidad, interrupción, cierre y final. Repetir fuera de red. |
| E10 · Consentimiento | En Mi repaso, abrir el consentimiento con texto accesible. Confirmar aviso completo, posición alineada del switch, etiqueta de VoiceOver y botón desactivado hasta aceptar. Repetir giro y teclado en los recorridos conectados pertinentes. |
| E11 · Cambio de modo | Alternar Scroll y Páginas a mitad de sección, con un tramo largo dividido y después de volver desde una herramienta. Comprobar la continuidad del pasaje y la persistencia al cerrar y abrir el documento. |
| E12 · Márgenes | Comparar texto principal con el mismo ajuste de márgenes en Scroll y Páginas. Repetir los extremos del ajuste, separación de líneas y texto grande. Comprobar áreas seguras, sin cortes laterales ni pérdida de texto. |
| E13 · Indicador inferior | Avanzar y retroceder por continuación, cambio de sección y ventana. Confirmar que el indicador corresponde al tramo o progreso que describe, que VoiceOver anuncia su estado y que los controles siguen accesibles durante Escuchar. |
| E14 · Título | Abrir una obra con nombre largo desde Inicio y Biblioteca. Comprobar la lectura del título en varios anchos y con VoiceOver, el regreso a origen y el acceso a herramientas. |
| E15 · EPUB Ideas | Conseguir la misma edición que usó Emanuel. Comparar portada, títulos, citas, bloques altos y saltos en Apple Books y Margen, con posiciones y tamaño equivalentes. Usar un EPUB de pruebas para validar el importador y el renderer hasta disponer del original. |
| E16 · Bloques altos | Elegir un párrafo mayor que la altura útil, un título al pie y una página con ilustración. Recorrer todas las continuaciones y verificar que no hay caracteres omitidos o repetidos, desbordes ni cambios de posición al redimensionar. |

Las dos nuevas vistas previstas son `MargenOffline-v8-lector-parrafo-explicito-fixture.png` y `MargenOffline-v8-nota-detalle-fixture.png`. V8 esperaba 76 PNG en Full y 67 en Visual. V8.1 conserva esos nombres y prevé cinco capturas adicionales de [narración y consentimiento](v8-1-quality-audit.md#pruebas-y-evidencias-previstas). La primera muestra las acciones sobre un párrafo elegido y comprueba que el viewport no cambió. La segunda muestra la nota con su cita original antes de saltar. Conservar los 74 nombres V7 en Full.

Para rendimiento, conservar el detalle de [medición V8](v8-performance.md). Separar pulsación a estado de reproducción y pulsación a primer sonido audible. Para este último, usar la misma ruta de audio y una grabación externa que incluya la pulsación visible y el sonido del iPhone. Registrar ejecuciones en frío y en caliente con voz del iPhone, Deepgram con autorización y reproducción desde caché. Incluir mediana, dispersión, pérdidas de frames y memoria tras repetir el recorrido.

En la revisión de publicación, recorrer también apertura, Inicio, Biblioteca, Mi repaso, Cuenta y OCR en el artefacto offline. Verificar OCR completo al reconocer, corregir y guardar una página privada de prueba, y al reabrir el texto guardado. Mantener separados los resultados reproducibles de XCTest, la interacción offline y el ensayo conectado de Entender y Repaso. Se conserva el [protocolo de servicios y consentimiento V5.3](v5-3-verification.md).
