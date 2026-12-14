# Margen V8.3 Native · Crafted Experience

Implementación UIKit de Personal Ritual. La referencia artística aprobada es Umbral cálido de V8.3.2. La aplicación toma sus datos de Core Data, del importador, de la racha y del motor de audio. El material web sirve para comparar la composición y la interacción.

- Base de implementación `53d28be4a0735d23a37adbb8e4c9826d52e52b3a`. Entrega nativa inicial `1f2f2bab12f8e8884a96699f5eacbca9f7cffff4`. La recuperación `4740e04d448ba2f7852464907d3ec7e70458c6ed` evitó una colisión de nombre de un botón privado de Repaso con UIKit. El candidato funcional publicado de V8.3 es `1cc30d185089ddf3ac74e9d3f20ecee2b102b76d`. Incorporó trazas, una prueba en hoja UIKit y validación del borrador de Explícalo tú.
- `origin/main` en `83380bad78ce1868ccc72dc771be001e8d92de68` es ancestro de la base. Al consolidar, `origin/feat/sebastian-margen-v8-experience` coincidía con `1cc30d185089ddf3ac74e9d3f20ecee2b102b76d`. Los commits locales posteriores de documentación y skills conservan sus entradas de compilación, pruebas y CI.
- GitHub no devolvió ejecuciones del SHA exacto de V8.2.1. El Full histórico de `3aa4a62` pasó Node y falló el trabajo iOS. Las correcciones locales posteriores de posición y anclas se conservan como parte de la base. [Full histórico](https://github.com/margen-app/margen/actions/runs/49021416864)

## Cambios y comparación con V8.3.2

| Referencia aprobada | Implementación UIKit y archivos |
| --- | --- |
| `inicio-umbral-light/dark`, `inicio-historial`, `inicio-hito` | `HomeViewController.swift` une saludo, Reading, cubierta real y posición en una escena cálida. Distingue «Tu primera historia» y «Vuelve a tu historia». Importar y Repaso tienen áreas propias. Se conserva el acceso auxiliar a Biblioteca. `StreakCardView.swift` usa la semana, récord, días totales y trece semanas del modelo. El hito persistido aparece dentro de la tarjeta. |
| `biblioteca-estante`, `biblioteca-vacia` e importación | `LibraryViewController.swift` usa dos columnas desde 390 pt cuando el texto lo permite, y una columna en accesibilidad. El destacado muestra la portada real y el estante usa miniaturas PDF originales y cubiertas tipográficas para textos. Conserva menús, eliminación asíncrona y disponibilidad de los libros durante una importación. Los errores recuperables describen el estado del trabajo. El modelo no persiste autor si la importación no lo proporciona. |
| `navegacion` e `iconos-20/24/28` | `AppTheme.swift`, `AppNavigation.swift`, `AppDelegate.swift` y `MargenSignature.swift` fijan el rostro compacto y los glifos de umbral, estante y hoja comprobada en contorno y relleno. iOS 26 conserva el material y la selección nativos de `UITabBarController`. iOS 17/18 conservan una cápsula de compatibilidad con alternativa opaca. Las tres pilas y el lector sin pestañas usan las rutas existentes. El AppIcon del dispositivo conserva su recurso aprobado. |
| `lector-seleccion`, `ajustes`, `voz-compacta` y `folio-playing` | `ReaderViewController.swift`, `ReaderSheets.swift` y `ReaderSettingsViewController.swift` separan selección, superficie de lectura y reproducción. El compacto expone expansión, pausa y detención. Folio usa cubierta, Listening, título que envuelve, sección y motor reales. Conserva velocidad, seguimiento y retorno. Voz local ofrece el tiempo que conoce, y los saltos quedan sujetos al motor. La hoja de ajustes conserva todas sus preferencias y el papel independiente. |
| `pista`, `claro-comparacion`, `explica-resultado`, `repaso-pregunta`, `repaso-practicar` | `ParagraphHelpViewController.swift` da a cada herramienta escena, pose y acento propios y mantiene el original, editor, avisos y citas. `RepasoHomeView.swift` y `RepasoView.swift` presentan una pregunta a la vez, muestran progreso real, conservan respuestas y borradores incompletos, y dejan disponibles correcciones, historial y cada cita. El consentimiento E10 conserva el switch nativo y el reflujo adaptativo. |
| Cuenta, PDF, OCR y superficies secundarias | `AccountViewController.swift` aplica la marca y Welcome al estado invitado. `PDFSupportControllers.swift` usa Scanning en el OCR local e incluye recuperación. Índice, notas, marcadores, búsqueda, audio del libro y avisos conservan sus componentes nativos y reciben los tokens compartidos donde ya enlazan con la capa Companion. |

El catálogo conserva los trece PNG de poses contextuales y Reading byte por byte. El rostro compacto se copió de `assets/Compact.png` de la referencia aprobada a `MargiCompact.imageset`. Signature es una familia de plantillas UIKit derivada de las formas del prototipo. El contorno y el relleno identifican la selección por forma, además del tinte.

## Matriz real de poses y gestos

| Pose | Situación nativa |
| --- | --- |
| Reading | Apertura de Margen e Inicio, haya o no posición guardada |
| Welcome | Cuenta invitada |
| Resume | Recurso conservado para un retorno contextual distinto de la cabecera de Inicio |
| Library | Biblioteca vacía y elección contextual de documento |
| Importing | Preparación de documento y audio del libro |
| Listening | Folio compacto y expandido y hoja de audio |
| Thinking, Curious, Studying | Pista, Claro y Explícalo tú, respectivamente. Thinking y Studying se aplican también a preguntas y preparación de Repaso |
| Celebrating, Encouraging | Hito o resultado limpio, y recuperación o resultado con respuestas por practicar, respectivamente |
| Scanning | OCR preparado y en curso |
| Resting | Recurso conservado para un cierre explícito cuando exista ese contexto |
| Sleeping | Reserva sin evento productivo |

| Gesto original | Inicio | Cancelación y cierre |
| --- | --- | --- |
| Saludo | Primera visita disponible a Inicio en una escena activa. Un hito pendiente tiene prioridad en esa aparición | Salida, pérdida de foco de escena, sustitución, Reducir movimiento o fin |
| Hojeando | Hoja visible que sigue la preparación de un documento en un trabajo real, una vez por su ID | Resultados parciales, éxito, fallo, cancelación, segundo plano o cierre. Abrir un libro listo sigue la ruta inmediata |
| Celebración de racha | Hito emitido tras persistirlo. El gesto se inicia si su tarjeta está en el área visible | Sale la tarjeta o termina el gesto. El rótulo y la pose pueden quedar visibles |
| Pensando | Arranque de la petición real de Pista tras el consentimiento | Resultado, error, cambio de herramienta, cancelación o salida |
| Escuchando | El motor emite que está reproduciendo. La pose vive en el reproductor visible | Pausa, error, interrupción, fin, cambio de superficie o salida |

`CompanionDocumentArtworkView.swift` mantiene `MargiView` y sus poses. `MargiGesture.swift` confina ImageIO a un actor, prepara un fotograma a la vez, descarta la caché por índice y actualiza el bitmap de la capa en el actor principal sin sustituir la imagen de layout en cada paso. Conserva la pose en los extremos transparentes. La ventana admite una reproducción a la vez. Los avisos del sistema cancelan al dejar la escena activa o al activar Reducir movimiento. [Marcas de tiempo APNG](https://developer.apple.com/documentation/imageio/kcgimagepropertyapngunclampeddelaytime.md) · [Caché por índice de ImageIO](https://developer.apple.com/documentation/imageio/cgimagesourceremovecacheatindex(_:_:).md)

## Recursos y coste

ZIP de Villa, SHA-256 `7630574a940089c61ffa022d241d0d8e36e073a720376779a7ddee50c945c556`. Las maestras siguen en el archivo de origen. En `Margen/Resources/MargiGestures` se incluyó un APNG derivado por gesto, de 384 × 384 RGBA, 25 fps y una sola pasada. Los cuadros son superficies completas e independientes, sin depender de la disposición del fotograma previo. Pillow comparó todos los cuadros de las derivadas con el remuestreo de sus maestras.

| Archivo | Cuadros | Bytes | SHA-256 de la derivada |
| --- | ---: | ---: | --- |
| `margi-saludo.png` | 40 | 2 435 377 | `dfb9c95a8921e0993b6965cd61e7768db01e699b836e3ff71beb090a049a0038` |
| `margi-hojeando.png` | 46 | 3 184 711 | `24348d4569e316cc842af7422a10b8156131a791e6b5d7ad0737cd24fc3fecdb` |
| `margi-celebracion-racha.png` | 44 | 2 817 543 | `38488b641321a556484daf75a228a07cbb9e7dea12e55a2c017298ef70477fe0` |
| `margi-pensando.png` | 43 | 2 655 764 | `c5b3d298b79b084cb2169b51d52901638c26ebc8384b0bdaed880ac01f629d08` |
| `margi-escuchando.png` | 39 | 2 566 218 | `3e3c0bd801da9c4e7cebacb971231a86c77c1948772e0fa0e46b088f59607cba` |

Total 13 659 613 bytes (13,03 MiB), frente a 27 139 626 bytes de las cinco maestras APNG. Un cuadro RGBA ocupa 589 824 bytes (0,56 MiB). La superficie visible y un cuadro de trabajo suman aproximadamente 1,13 MiB de píxeles. Ésta es una estimación de buffers, no el pico real del proceso. Falta medir lectura de APNG en cada SDK, concurrencia, retención del decodificador, energía y rendimiento del lector con Instruments.

## Revisión independiente y riesgos pendientes

- **Inicio y Biblioteca.** La revisión cruzada confirmó el anclaje de la composición en la cubierta y los estados que provienen del modelo. Detectó que un gesto podía consumirse con la escena inactiva. La corrección espera la activación real y resuelve la prioridad entre saludo e hito. Falta comprobar el tamaño de cubierta, el primer encuadre y la última fila en UIKit.
- **Entender y Repaso.** La revisión cruzada corrigió una restricción de una escena oculta, el manejo local de un borrador que no pudo guardarse y el aislamiento de auxiliares UIKit en pruebas. La entrada muestra una sola herramienta y se navega de forma explícita al editor. Falta comprobar teclado, rotación, VoiceOver y contención de E10 en dispositivos.
- **Identidad y movimiento.** La revisión detectó posibles redibujos de layout por cuadro y una asociación obsoleta al mover una vista entre ventanas. Ahora se cambia el bitmap de la capa y se cancela en la ventana registrada. El cálculo estático de contraste del título del Umbral da 11,12:1 en claro y 13,48:1 en oscuro. Sobre el arco da 8,62:1 y 10,91:1. El texto secundario sobre el arco da 5,25:1 y 8,80:1. Los valores se calcularon a partir de los tokens. El cotejo de controles deshabilitados, selección y errores con las superficies compuestas del SDK sigue pendiente. La política nativa de Liquid Glass mantiene una sola selección, pendiente de comprobar material, tintes y contenido bajo la barra en iOS 26. [Adopción de Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)
- **Lector.** Se conservaron las rutas de Scroll/Páginas, Curl, selección explícita, anotaciones y persistencia del ancla. Los casos E01–E16 siguen siendo criterios de regresión. Las correcciones de V8.2.1 y el ancla con selección activa exigen volver a ejecutarse en macOS. El audio audible y la continuidad al volver de Folio necesitan iPhone. [Criterios funcionales](v8-issues.md) · [Arquitectura](v8-reader-architecture.md) · [Contrato de audio](v8-audio.md)

## Comprobaciones e inventario de evidencias

Arch Linux. Pasaron el análisis sintáctico tree-sitter de 62 archivos Swift, `git diff --check`, el inventario de recursos y el manifiesto. Hay 209 métodos XCTest declarados, con los 198 originales conservados. El backend ejecutó 71 casos, 67 aprobados, cuatro integraciones de PostgreSQL omitidas por falta de su base desechable y cero fallos. Playwright MCP comprobó el entorno web local y OpenAI Docs MCP respondió a una consulta genérica. ImageMagick, Pillow y FFmpeg se usaron para verificar imagen y material revisado. No hay Xcode, simulador ni Mac autorizado en el entorno de esta entrega. Estos resultados corresponden a la entrega inicial. La ejecución posterior de GitHub acredita la compilación y parte de XCTest en iOS 18.5, como se detalla abajo.

Full conserva sus 85 nombres históricos y añade diez PNG previstos (95 en total). Visual pasa de 76 a 86. Se añadieron `MargenOffline-v8-3-{umbral,historial,estante,navegacion,folio}-{claro,oscuro}`. Las evidencias existentes de lector, estados de audio, Pista/Claro/explicación, Repaso, Cuenta, importación y OCR siguen en el manifiesto. Los ejemplos nativos nuevos de Folio usan un estado controlado y se identifican como fixture. Verificar también tamaños de 320, 375, 393, 402 y 430 pt, texto grande, contraste alto y transparencia reducida. Rehacer el cotejo de cada captura con los PNG individuales del prototipo, incluidos apertura, racha, biblioteca, perfil, lectura con selección, ajustes, compacto, Folio, ayuda, consentimiento, Repaso y OCR.

## Estado del candidato

V8.3.1 Native incorpora la corrección de Explícalo tú en `17bfc6eef26522089f6bb95a314140c4b77d25b7`. Este SHA es la referencia de código local. El build 80.1 de abajo acredita el candidato publicado anterior. La revisión técnica independiente abarcó geometría, accesibilidad y compatibilidad de UIKit. [Estabilización y matriz de regresión](v8-3-consent-geometry.md#estabilización-v831-native)

En Arch Linux se comprobaron sintaxis de 62 archivos Swift, 210 nombres de XCTest preservados, XML, manifiesto y deployment target. Se verificaron los 14 PNG de poses, los cinco hashes de APNG y la decodificación de sus 212 fotogramas. El backend pasó **71/71**, sin fallos ni omisiones, con PostgreSQL temporal 18.7 y servicios de prueba locales. CI histórico usa PostgreSQL 17. Quedan pendientes la compilación de este SHA con UIKit, los dos métodos ampliados, Reader Experience, Full y las comprobaciones de VoiceOver, Liquid Glass y capturas nativas del candidato.

El único run de `1cc30d185089ddf3ac74e9d3f20ecee2b102b76d` fue [Reader Experience 80.1](https://github.com/margen-app/margen/actions/runs/49053564741), con `default`, Xcode 16.4 (16F6), SDK iOS 18.5, iPhone 16 Pro simulado con iOS 18.5 y arm64. Resolvió paquetes y compiló UIKit. El informe XCTest registró **96 aprobados, 2 fallidos y 0 omitidos de 98 ejecutados**, con siete aserciones fallidas. Quedaron **112 de los 210 métodos declarados fuera de esta selección**. El manifiesto diagnóstico solicitaba cero PNG y conservó el resumen de XCTest. Node y la exportación Appetize se omitieron por el modo. [Diagnóstico y resultado XCTest](https://github.com/margen-app/margen/actions/runs/49053564741#artifacts)

| Grupo ejecutado | Aprobados / ejecutados |
| --- | ---: |
| CraftedExperienceTests | 6/6 |
| IntegratedOfflineCaptureTests, solo narración con eventos controlados | 1/1 |
| LibraryDeletionTests | 4/4 |
| ReaderFolioTests | 2/2 |
| ReaderInitialLayoutTests | 17/17 |
| ReaderNavigationTests | 20/20 |
| ReaderPageLayoutTests | 11/11 |
| ReadingToolsTests | 4/4 |
| RepasoViewTests | 6/6 |
| SpeechAudioCacheTests | 6/6 |
| TabGeometryTests | 19/21 |

Pasaron E10 de Repaso, E12 de márgenes, título con Back, retorno Páginas → Scroll, restauración UTF-16, los dos casos de Folio, borrador de Repaso y los seis casos de identidad, poses, APNG y cancelación. Las dos pruebas fallidas fueron `testExplanationConsentFitsAtCompactAndAccessibleWidths` y `testExplanationConsentIsReachableInPresentedSheetWithAndWithoutKeyboard`. El montaje raíz de 430 pt y Dynamic Type máximo dejó el desplazamiento en cero. La hoja real a 402 pt permitió pulsar el switch y Enviar con y sin teclado. La propiedad `UISwitch.isAccessibilityElement` dio `false` en las cinco configuraciones. La causa del desplazamiento y la semántica accesible siguen abiertas. [Geometría de Explícalo tú](v8-3-consent-geometry.md) · [E01–E16](v8-issues.md) · [Auditoría EM01–EM31](emanuel-functional-audit.md)

Los dos Full del candidato de entrega inicial aprobaron **71/71 backend**. El árbol backend coincide con el de `1cc30d1`. Esos resultados sirven de referencia para el backend, con el SHA histórico registrado. El modo Full vuelve a ejecutar Node como parte del workflow. [Full histórico 77.1](https://github.com/margen-app/margen/actions/runs/49043780173) · [Full histórico 78.1](https://github.com/margen-app/margen/actions/runs/49044165304)

### V8.3.2 Native — transición del fixture modal

[Reader Experience 81.1](https://github.com/margen-app/margen/actions/runs/49135763377) compiló el SHA publicado `1409b7e` y registró 97/98 métodos aprobados, con 0 omitidos. Pasó la prueba de ventana raíz. El único método fallido dejó cuatro aserciones de hit-testing antes de que concluyera la geometría de la hoja con navegación, a 402 pt y Dynamic Type máximo. El cambio `f37deefe3db673e825b0db99a9c34c5e0582e1f7` se limita a `TabGeometryTests.swift`. Conserva la matriz, el hit-testing, los controles de producción y los recursos. [Diagnóstico, trazas y revisión independiente](v8-3-consent-geometry.md#build-811-y-estabilización-modal-v832-native)

En Linux, el candidato pasó el análisis sintáctico de 62 archivos Swift, la comprobación del inventario de 210 métodos, XML y manifiesto, y la revisión de las catorce poses y 212 cuadros de los cinco APNG. Los **71 casos backend aprobaron** con PostgreSQL 18.7 temporal en loopback, sin omisiones. La compilación UIKit, la espera del fixture, los hit-tests y VoiceOver del nuevo SHA siguen pendientes en Apple.

### Inventario de V8.3.2

- 210 métodos XCTest declarados y 71 casos backend. Evidencia prevista en [el manifiesto](../.github/scripts/visual_evidence.py), Full **95**, Visual **86**, OCR **1**, Inspect **27** recuperables de una ejecución anterior. Los dos modos de regresión lectora producen diagnósticos sin cuota PNG.
- Seis modos en [el workflow](../.github/workflows/ios.yml), `reader-experience`, `reader-regressions`, `visual`, `full`, `ocr` e `inspect`.
- `default` selecciona Xcode 16.4, SDK y runtime iOS 18.5, con iPhone 16 Pro preferido. `ios26` selecciona la versión estable 26.x más reciente instalada con SDK 26, el runtime iOS 26.x más reciente y preferencia por iPhone 17 Pro. Registrar la versión real de cada ejecución. Full también intenta empaquetar el ZIP de Appetize para simulador arm64.

## Gate de validación de V8.3.2 Native

El 13 de diciembre de 2026 se publicó por avance directo el SHA autorizado `ef9c955a04f342427b3ba5b2f42df0bd6406d710` a `feat/sebastian-margen-v8-experience`, desde `1409b7e`. `origin/main` seguía en `83380bad78ce1868ccc72dc771be001e8d92de68`. El gate se detuvo tras Full con iOS 26. Ambas ejecuciones verificaron exactamente el SHA autorizado, que sigue en la integración. Al cierre, `origin/main` había avanzado a `87ffd0704ad3db0a17c8ed94e37fd8771fb28639` por el PR #19 de analítica, con cambios en lector, ayuda, Repaso y backend, entre otros. `main` local quedó 22 commits por delante y dos por detrás de `origin/main`. Ese avance remoto sigue fuera del candidato validado y debe revisarse antes de una publicación posterior.

| Etapa | Entorno efectivo | XCTest | Backend | Evidencia y Appetize |
| --- | --- | --- | --- | --- |
| [Reader Experience 82.1](https://github.com/margen-app/margen/actions/runs/49164979218) | Xcode 16.4 (16F6), SDK/runtime iOS 18.5, iPhone 16 Pro, arm64 | 98 aprobados de 98, 0 fallos, 0 omitidos | Omitido por el modo | 0/0 PNG en el manifiesto; 13 adjuntos recuperados del xcresult para revisión, sin Appetize |
| [Full / ios26 83.1](https://github.com/margen-app/margen/actions/runs/49166098323) | Xcode 26.6 (17F113), SDK/runtime iOS 26.5, iPhone 17 Pro, arm64 | 209 aprobados de 210, 1 método fallido, 4 aserciones, 0 omitidos | 71/71, 0 fallos, 0 omitidos, PostgreSQL 17.12 | 95/95 PNG, 0 faltantes o rechazados. ZIP Appetize generado y verificado |
| Full / default | Pendiente de autorización posterior al diagnóstico | Sin ejecución por el gate de 83.1 | Sin ejecución | Sin galería Full ni ZIP de la toolchain de compatibilidad |

### Regresiones y criterio de parada

- **Bloqueante del gate, persistencia del ancla en iOS 26.5.** `ReaderInitialLayoutTests.testPageModeShowsVisiblePagesFlipsToADistinguishablePageAndReturnsToTheSameBlock` avanzó visualmente una página. Su primer texto era el párrafo 15, pero antes de volver a Scroll el ID guardado ya era el del párrafo 16. Scroll abrió el 16 y mantuvo ese ID. Las cuatro aserciones fallaron en las líneas 234, 242, 246 y 247. La última, sobre el guardado posterior, constata el ID incorrecto pero no demuestra una nueva sobrescritura. En 82.1 el mismo método pasó. Full 73.1 ya registraba el salto visible de 15 a 16; entonces la prueba no comprobaba el ID antes de volver. [Log iOS de 83.1](https://github.com/margen-app/margen/actions/runs/49166098323/job/151245882351) · [Antecedente 73.1](v8-2-verification.md).
- El fallo ocurre en un fixture de integración que usa el lector, el paginador y su persistencia reales. El registro no identifica si el primer bloque compuesto, el callback de fin de giro o el momento de observación del fixture originan la divergencia. No hay señal de un fallo del runner o del consentimiento modal. Para distinguirlo hace falta observar índice y primer bloque de página, offset, callback de giro y valor guardado en Páginas antes del regreso, y repetir con la misma configuración de dispositivo y modo de giro.
- **Consentimiento validado en ambos simuladores.** Pasaron ambas pruebas de Explícalo tú, los hit-tests que fallaban en 81.1 y las comprobaciones con teclado; no hay trazas `[ConsentHit]`. También aprobaron E10, E12, ambos casos de Folio, el borrador de Repaso, selección y la prueba separada de restauración UTF-16. En 83.1 aprobó `testNativeTabsKeepTheirCapsuleInsideTheSafeAreaAndHideWithTheReader`. [Geometría y trazas](v8-3-consent-geometry.md#resultado-de-la-validación-del-gate)

### Evidencia visual y Appetize

Las 95 imágenes de 83.1 son capturas UIKit de XCTest a 1206 × 2622 px. El manifiesto etiqueta 87 como fixtures controlados y ocho como operaciones offline. En 82.1 el exportador diagnóstico esperaba cero PNG; se recuperaron 13 adjuntos del xcresult, de Inicio/Biblioteca y narración controlada. La comparación entre toolchains queda limitada a esas superficies y estados. [Artefactos de 82.1](https://github.com/margen-app/margen/actions/runs/49164979218#artifacts) · [Galería 83.1](https://github.com/margen-app/margen/actions/runs/49166098323/artifacts/16698098772)

| Superficie | Cotejo con la referencia aprobada V8.3.2 |
| --- | --- |
| Navegación | Signature conserva tres glifos distintos y un único resaltado de selección. iOS 26.5 muestra el material translúcido de UIKit sobre el contenido. Las capturas de iOS 18.5 muestran la cápsula de compatibilidad. La referencia web ilustra la jerarquía y la forma, mientras UIKit determina su material y posición efectiva. |
| Inicio y Biblioteca | Umbral, Obsidian Paper, cubierta protagonista, racha, historial de 13 semanas y estante de dos columnas conservan la jerarquía aprobada. Los números de racha, la selección de documentos y el desplazamiento del historial son datos y estados del fixture. |
| Lector y Folio | Los PNG muestran la selección, las herramientas y un Folio expandido con cubierta, Margi, transporte, seguimiento y regreso al lector. **P1, descubribilidad.** El botón «Abrir reproductor» del Folio compacto tiene acción y etiqueta accesible probadas, pero su zona queda visualmente vacía en iOS 18.5 y 26.5. El prototipo muestra el chevrón. La causa del recurso de sistema sigue por comprobar. |
| Entender | Pista, Claro y Explícalo tú conservan superficies distintas con original, comparación o editor y consentimiento. **P1, accesibilidad visual.** En la captura oscura de Claro el texto activo y su fondo tienen aproximadamente 1,05:1 de contraste según muestreo del PNG convertido de Display P3 a sRGB. La causa del color efectivo de UIKit sigue pendiente. |
| Repaso, Cuenta e importación | Las capturas representan selección, consentimiento, pregunta y resultados de Repaso, Cuenta invitada sin proveedor configurado, error de formato, PDF y preparación de OCR. La referencia final carece de un PNG homólogo para Cuenta. Los estados figurados no acreditan una cuenta, voz audible ni llamadas externas. |

El ZIP offline de Appetize 83.1 tiene 26 695 167 bytes y SHA-256 `8534d99138e5f2afe5b2cd6e218531395059cbfb9637d8dbd97682d0a55c32b4`. Se verificaron integridad, plataforma de simulador arm64, SDK iOS 26.5 y servicios vacíos. La ejecución del ZIP en Appetize queda pendiente. [ZIP de Appetize](https://github.com/margen-app/margen/actions/runs/49166098323/artifacts/16698552662) · [xcresult de 83.1](https://github.com/margen-app/margen/actions/runs/49166098323/artifacts/16698995351)

La revisión independiente de UIKit situó la discrepancia de ancla antes del retorno a Scroll y confirmó la estabilidad del consentimiento. QA cotejó logs, resultados XCTest, backend, los 95 PNG y el ZIP. Diseño comparó la galería nativa, los adjuntos de Reader Experience y los PNG de V8.3.2, y registró los dos hallazgos P1. Sigue pendiente el cotejo de ambas galerías Full. En iPhone quedan la hoja real a 430 pt, VoiceOver y su foco, teclado y rotación, toque físico del objetivo ampliado, persistencia tras reabrir, audio audible y rendimiento.

## Orden de validación previsto para V8.3.2

La secuencia de esta publicación se detuvo en 83.1. Se conserva el procedimiento original. La [secuencia para V8.3.3](#orden-de-validación-de-v833) comienza con iOS 26.

1. **En macOS con Xcode 16.4 e iOS 18.5**, ejecutar primero los dos métodos de abajo sobre el siguiente SHA publicado o el código local equivalente. Repetir la hoja con un viewport Apple real de 430 pt cuando esté disponible. Verificar las trazas `[ConsentGeometry]` y `[ConsentHit]`, la activación táctil y la exposición en VoiceOver por separado.
2. **Publicar solo con autorización y lanzar `reader-experience/default`.** Verificar SHA y entorno, cero fallos en Explícalo tú y las regresiones de E10/E12, Folio, borrador de Repaso, selección y anclas. Un rerun de 81.1 conserva el SHA anterior. Usar el comando de nueva ejecución para validar el candidato actualizado.
3. **Si pasa, ejecutar `full/ios26`.** Revisar resultado completo, PNG, óptica de Liquid Glass y ZIP de Appetize con runtime compatible. Full incluye las capturas de Visual.
4. **A continuación, ejecutar `full/default`.** Cerrar la verificación de la toolchain de compatibilidad. Ejecutar Visual por separado si hace falta recuperar una evidencia concreta.
5. **En iPhone**, verificar foco y activación en VoiceOver, teclado, área táctil, rotación, selección y anclas, audio audible y coste con Instruments. En iOS 17.0 comprobar la rama sin `isScrollAnimating`, disponible a partir de iOS 17.4.

Cada publicación o ejecución requiere autorización. Los modos comparten la concurrencia por rama. Esperar la conclusión y revisar el SHA antes de iniciar el siguiente. Si el primer modo falla, detener la secuencia y contrastar sus trazas con 81.1.

### Publicación y ejecución autorizadas

Desde la raíz del checkout, verificar que `main` contiene el código revisado y que la integración existente admite avance directo.

```bash
repo=margen-app/margen
ref=feat/sebastian-margen-v8-experience
test "$(git branch --show-current)" = main &&
git diff --quiet && git diff --cached --quiet &&
git fetch origin &&
git merge-base --is-ancestor origin/main main &&
git merge-base --is-ancestor "origin/$ref" main &&
git push origin "refs/heads/main:refs/heads/$ref"
```

1. `gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v8-experience -f mode=reader-experience -f toolchain=default`
2. `gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v8-experience -f mode=full -f toolchain=ios26`
3. `gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v8-experience -f mode=full -f toolchain=default`

La ejecución focalizada local reutiliza los dos selectores existentes. Un modo CI adicional ahorraría métodos ejecutados, pero compilaría el mismo target UIKit y repetiría su infraestructura. Se preservaron los seis modos y se conserva `reader-experience` como primera comprobación remota, que además verifica las regresiones de lectura.

### Reproducción local en macOS

Seleccionar Xcode 16.4 y un simulador de iOS 18.5. Ejecutar primero con el iPhone de referencia y repetir en un simulador cuyo viewport real permita 430 pt. Sustituir el UUID por el que muestra `simctl` y arrancar el simulador.

```bash
xcodebuild -version
xcrun simctl list devices available
xcodebuild -resolvePackageDependencies -project Margen.xcodeproj -scheme Margen
results_dir="$(mktemp -d)"
xcodebuild test -project Margen.xcodeproj -scheme Margen \
  -destination 'platform=iOS Simulator,id=UUID_DEL_SIMULADOR' \
  -parallel-testing-enabled NO -resultBundlePath "$results_dir/Margen-V83.xcresult" \
  -only-testing:MargenTests/TabGeometryTests/testExplanationConsentFitsAtCompactAndAccessibleWidths \
  -only-testing:MargenTests/TabGeometryTests/testExplanationConsentIsReachableInPresentedSheetWithAndWithoutKeyboard
xcrun xcresulttool export attachments --path "$results_dir/Margen-V83.xcresult" \
  --output-path "$results_dir/capturas"
```


## V8.3.3 Native · Integridad lectora y ajustes visuales

La base publicada fue `ef9c955a04f342427b3ba5b2f42df0bd6406d710`. El informe del gate quedó en `c5fd4db` y el merge local `1a33ff7` incorporó `87ffd0704ad3db0a17c8ed94e37fd8771fb28639`. El conflicto en Explícalo tú se resolvió conservando el consentimiento explícito de la consulta y la comprobación separada del permiso de estadísticas antes de registrar una ayuda mostrada. Se incorporaron la actividad de lectura, escucha, importación, ayudas y repaso, las referencias opacas por instalación y cuenta, la lista de campos permitidos y la migración 003. La analítica del lector observa sus intervalos y sus ayudas. La persistencia del ancla sigue en el modelo del lector. [PR #19](https://github.com/margen-app/margen/pull/19)

| Incidencia | Resultado de la investigación | Cambio y revisión local |
| --- | --- | --- |
| RI-01 | En 83.1 el párrafo 16 ya constaba como guardado mientras Páginas mostraba el 15. Al volver, Scroll abrió el 16 y lo mantuvo. Los registros no atribuyen el salto a un callback concreto. Slide recalculaba el índice de página desde el offset y el controlador resolvía ese índice sobre una composición mutable. Las esperas fijas del fixture también podían muestrear estados distintos entre runtimes. | `b007a4a` confirma la identidad de la vista montada al acabar el giro, preserva el ancla ante cancelaciones y restaura Scroll antes de volver a seguir sus callbacks. La prueba usa geometría en dos muestras consecutivas y consulta un SQLite temporal desde un contexto nuevo antes y después del cambio de modo. Se añadió la prueba de identidad del giro en ambos sentidos en los cuatro modos. [Arquitectura](v8-reader-architecture.md#confirmación-del-ancla-en-v833) |
| VP-01 | En los PNG 82.1 y 83.1 la zona del botón está dibujada y su glifo está ausente. El lookup opcional sin alternativa de `chevron.up.chevron.up` es la hipótesis principal. Falta comprobar el valor devuelto por UIKit en esos runtimes. | `43eb0e1` elige `chevron.up.2` con alternativa `chevron.up` y modo plantilla. El test comprueba recurso, tinte, etiqueta y 44 × 44 pt. Se conserva la acción y el test que abre el reproductor. |
| VP-02 | El PNG oscuro convertido a sRGB dio aproximadamente 1,05:1, con fondo muestreado `#EEE2F7` y glifo `#EEDAFD`. El par nominal oscuro `#2D2634` / `#EEDAFC` da aproximadamente 11,17:1 por cálculo. La discrepancia aparece en el estilo de configuración de UIKit. El PNG por sí solo no permite atribuirla a una transformación interna concreta. | `1a79ae4` aplica un fondo opaco y un título atribuido desde los mismos traits con un contorno de selección. El test comprueba 4,5:1 para los colores configurados, ambas apariencias, contraste aumentado y el crecimiento del título con Dynamic Type. El contraste efectivo y Reducir transparencia requieren captura del candidato. |

Las referencias históricas conservan el mismo alcance. [Full 73.1](https://github.com/margen-app/margen/actions/runs/49021416864) registró el salto 15 → 16 al volver. [Reader Experience 81.1](https://github.com/margen-app/margen/actions/runs/49135763377) documentó el fallo del fixture modal por separado. [Reader Experience 82.1](https://github.com/margen-app/margen/actions/runs/49164979218) pasó el método de RI-01 y ambos casos de consentimiento. [Full 83.1](https://github.com/margen-app/margen/actions/runs/49166098323) pasó el consentimiento y registró las cuatro aserciones de RI-01.

**Validación local en Arch Linux.** Pasaron el análisis sintáctico de los 62 Swift, `git diff --check`, los cuatro XML, el análisis OpenStep del proyecto Xcode y el cotejo de sus fuentes y del deployment target 17.0. Se comprobaron los seis modos y dos toolchains, la sintaxis Bash de los pasos del workflow y los recuentos del manifiesto. Se decodificaron 14 poses y los 212 cuadros de los cinco APNG, con hashes de APNG y ZIP maestro coincidentes. Los recursos, el proyecto y CI coinciden byte a byte con el candidato publicado.

El inventario es de **214 métodos XCTest**. El merge llevó los 210 históricos a 211 al ampliar las comprobaciones de analítica. Se añadieron tres métodos de regresión y se ampliaron los de identidad programática y regreso a Scroll. Pasaron **72/72 casos backend**, sin omisiones, en PostgreSQL 18.7 temporal, con verificación de revocación, listas permitidas y campos privados. Se aplicaron las migraciones 001, 002 y 003 en una base separada. La segunda ejecución omitió las tres versiones ya registradas y se comprobó `analytics_consent.first_grant_observed_at`. La validación de Linux no compila con UIKit ni ejecuta XCTest.

Se completaron las revisiones independientes de lectura, integración/backend, diseño/accesibilidad y QA. La revisión QA señaló que cancelar un giro debe invalidar el layout en la raíz para aplicar una recomposición diferida. Se incorporó esa corrección antes del commit RI-01. Las evidencias previstas siguen siendo **95 Full**, **86 Visual**, **1 OCR** y **27 recuperables con Inspect**. Los dos modos lectores exportan diagnósticos sin cuota PNG.

### Orden de validación de V8.3.3

Con autorización y después de comprobar ambos ancestros, publicar el `main` local por avance directo en la integración existente. Lanzar un modo por vez. Confirmar el SHA y el runtime efectivo de cada ejecución y detenerse si falla la etapa anterior.

```bash
integration=feat/sebastian-margen-v8-experience
test "$(git branch --show-current)" = main &&
git diff --quiet && git diff --cached --quiet &&
git fetch origin &&
git merge-base --is-ancestor origin/main main &&
git merge-base --is-ancestor "origin/$integration" main &&
git push origin "refs/heads/main:refs/heads/$integration"
```

1. `gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v8-experience -f mode=reader-experience -f toolchain=ios26`. Incluye `ReaderInitialLayoutTests`, `ReaderFolioTests` y `TabGeometryTests`. Revisar las trazas de RI-01 con el runtime iOS 26.5 del fallo cuando esté disponible. `reader-regressions` solo incluye dos casos del reproductor y la guía de línea.
2. `gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v8-experience -f mode=full -f toolchain=ios26`. Revisar las capturas del chevrón y del selector, medir el par renderizado en oscuro, confirmar el resto de la experiencia nativa y verificar el ZIP de simulador.
3. `gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v8-experience -f mode=full -f toolchain=default`. Acreditar Xcode 16.4/iOS 18.5 sobre el nuevo SHA y cotejar ambas galerías Full. Usar Visual por separado solo si hace falta recuperar evidencia de una superficie.

Quedan pendientes como recorridos separados la ejecución en Appetize, VoiceOver, el viewport real de 430 pt, la rotación y cancelación de un giro, la persistencia tras reabrir, el audio audible y rendimiento con Instruments. El test de estilos comprueba la identidad confirmada. La animación real de Curl y la transición con Reducir movimiento requieren una ejecución nativa.
