# Margen V8.3 Native · Crafted Experience

Implementación UIKit de Personal Ritual. La referencia artística aprobada es Umbral cálido de V8.3.2. La aplicación toma sus datos de Core Data, del importador, de la racha y del motor de audio. El material web sirve para comparar la composición y la interacción.

- Base de implementación `53d28be4a0735d23a37adbb8e4c9826d52e52b3a`. Candidato de código y pruebas `f9c8ba1300d05acb024c992dc5518032b2f321aa`. El commit de cierre y de la comprobación final de encuadre se identifica con `git rev-parse HEAD`.
- `origin/main` actualizado apuntaba a `83380bad78ce1868ccc72dc771be001e8d92de68`, ancestro de la base. La rama de integración apuntaba a `3aa4a62459ed66e1247b6bde48c232617614f645`.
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

Arch Linux. Pasaron el análisis sintáctico tree-sitter de 62 archivos Swift, `git diff --check`, el inventario de recursos y el manifiesto. Hay 209 métodos XCTest declarados, con los 198 originales conservados. El backend ejecutó 71 casos, 67 aprobados, cuatro integraciones de PostgreSQL omitidas por falta de su base desechable y cero fallos. Playwright MCP comprobó el entorno web local y OpenAI Docs MCP respondió a una consulta genérica. ImageMagick, Pillow y FFmpeg se usaron para verificar imagen y material revisado. No hay Xcode, simulador ni Mac autorizado en el entorno de esta entrega. La compilación UIKit, XCTest, las capturas nativas y la validación de iOS 17, 18 y 26 siguen pendientes.

Full conserva sus 85 nombres históricos y añade diez PNG previstos (95 en total). Visual pasa de 76 a 86. Se añadieron `MargenOffline-v8-3-{umbral,historial,estante,navegacion,folio}-{claro,oscuro}`. Las evidencias existentes de lector, estados de audio, Pista/Claro/explicación, Repaso, Cuenta, importación y OCR siguen en el manifiesto. Los ejemplos nativos nuevos de Folio usan un estado controlado y se identifican como fixture. Verificar también tamaños de 320, 375, 393, 402 y 430 pt, texto grande, contraste alto y transparencia reducida. Rehacer el cotejo de cada captura con los PNG individuales del prototipo, incluidos apertura, racha, biblioteca, perfil, lectura con selección, ajustes, compacto, Folio, ayuda, consentimiento, Repaso y OCR.

## Ejecución futura autorizable

`default` usa Xcode 16.4 e iOS 18.5 con iPhone 16 Pro preferido. `ios26` elige la versión estable 26.x más reciente instalada con SDK 26 y el runtime 26.x más reciente, con iPhone 17 Pro preferido. Full prepara el ZIP de simulador arm64 de Appetize. El entorno que lo abra necesita un runtime compatible con la ruta de compilación. En un Mac autorizado, seleccionar ambas toolchains por separado, confirmar runtime y tomar las capturas del mismo SHA. Repetir con el runtime mínimo disponible y ejecutar la revisión de accesibilidad y rendimiento en dispositivo.

```bash
xcodebuild -version
xcrun simctl list devices booted
xcodebuild -resolvePackageDependencies -project Margen.xcodeproj -scheme Margen
xcodebuild test -project Margen.xcodeproj -scheme Margen \
  -destination 'platform=iOS Simulator,id=UUID_DEL_SIMULADOR' \
  -parallel-testing-enabled NO -resultBundlePath /tmp/Margen-V83.xcresult
xcrun xcresulttool export attachments --path /tmp/Margen-V83.xcresult \
  --output-path /tmp/Margen-V83-capturas
```

Publicación y validación, únicamente con autorización posterior. Confirmar que el artefacto corresponde al SHA resuelto de `main` y esperar a que termine cada ejecución antes de disparar la siguiente.

```bash
repo=margen-app/margen
ref=feat/sebastian-margen-v8-experience
git fetch origin
git merge-base --is-ancestor origin/main main &&
  git merge-base --is-ancestor "origin/$ref" main &&
  git push origin "refs/heads/main:refs/heads/$ref"

gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=reader-experience -f toolchain=default
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=visual -f toolchain=default
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=visual -f toolchain=ios26
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=full -f toolchain=default
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=full -f toolchain=ios26
```
