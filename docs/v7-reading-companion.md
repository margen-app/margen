# Margen V7 · Reading Companion

La rama local es `feat/sebastian-margen-v7`. Parte de `2fd906e15f03ac1c885ad917ef1679688d8e3032` ([build 60.1](https://github.com/margen-app/margen/actions/runs/48712304459)). GitHub Actions confirmó 177 XCTest y 71 pruebas backend aprobadas, 67 PNG, manifiesto completo y exportación ARM64 para Appetize. El SHA de implementación y pruebas V7 previo a este documento es `76184fad18cbfd63077c392dbaada6727145f2de`. La revisión que incluye este documento se identifica con `git rev-parse feat/sebastian-margen-v7` y en el próximo CI con `BUILD-INFO.json`.

El remoto `main` estaba en `e3deb128d6ef340c73b4aaa01026eeaada13172d` y ya era ancestro de la base. Las puntas consultadas de `feat/final-ui-ux`, `feat/account-moderation`, `feat/supabase-auth-analytics` y `docs/agent-guidance-review` también estaban incluidas. No hizo falta incorporar commits adicionales ni mezclar ramas experimentales. V6.2 queda como respaldo.

## Decisión de composición

La fase aplica los criterios de `margen-product-design` a las capturas nativas del 60.1. Las referencias de [la exploración de 24 imágenes](../design/exploration/referencias.md) y [su ficha de movimiento](../design/exploration/movimiento.md) se usan como criterio. Apple Books y las capturas de Emanuel orientan el botón de regreso, el menú junto al texto y las muestras de tema. Matter orienta el transporte compacto y el título del libro junto a la cubierta. Readwise Reader orienta la cita junto a la herramienta. Headspace, Finch y Headway separan acompañamiento, hábito y protagonismo de las portadas. Duolingo aporta el principio de reconocer un resultado real con texto y símbolo. Ningún recurso externo aparece en la app.

La fase [V6.2](v6-2-reading-companion.md) conserva la composición de Inicio, Biblioteca, Mi repaso, racha y cápsula. V7 reserva el papel de lectura a `ReaderSettings`, con sus temas Sistema, Claro, Oscuro y Sepia. La identidad Leche/Ciruela se usa en las hojas y superficies de producto. `Companion` añade superficie elevada, fondo de entrada, selección lila, éxito oliva, aviso ámbar, error rojizo, texto destructivo, estados deshabilitados y transporte ciruela. El naranja permanece en la marca compacta. Los roles de texto probados por sRGB en esta fase alcanzan como mínimo 5,14:1 en claro y 6,02:1 en oscuro.

| Pantalla | Implementación V7 |
| --- | --- |
| Lector y selección | Cabecera con separación fina y título real. Menú nativo agrupado por acciones del libro y herramientas. El fragmento seleccionado conserva contexto y las acciones se apilan con texto accesible. Los indicadores de posición usan el color semántico del tema. |
| Contenidos, búsqueda y nota | Índice y marcadores usan divisores y una superficie lila para la selección. Búsqueda prioriza el campo, separa los resultados por sección y destaca la coincidencia. La nota conserva su editor nativo y confirma el guardado real. |
| Temas y ajustes | Muestra viva con márgenes, tamaño, interlineado y fuente actuales. Las muestras Aa de tema y fuente toman el papel y la tinta de lectura pertinentes. Las divisiones entre ajustes sustituyen el fondo individual de las filas y se mantienen todos los controles del motor, incluida la opción «Normales». |
| Escuchar y Audio del libro | Relojes y distribución de V6.2 con transporte en ciruela y controles ámbar. El audio del libro abre con la cubierta local, título y estado, y mantiene la ilustración existente para TXT. Conserva la divulgación de Deepgram, la descarga por fragmentos, la disponibilidad, la pausa y los reintentos soportados. |
| Entender | El fragmento original ocupa una cita en papel con una regla de margen. Pista, Claro y Explícalo tú son filas en un solo índice de herramientas. Sus resultados conservan marcado de procedencia, original, cotejo, advertencias, editor, consentimiento, citas y reintentos. |
| Repaso | La obra encabeza el cuestionario. Los divisores separan preguntas y la respuesta elegida mantiene símbolo y estado accesible. La puntuación ocupa el bloque de resultados y las citas usan una superficie de cuaderno. «Correcta» y «Por revisar» conservan símbolos distintos, respuestas y regreso al párrafo. |
| Cuenta | Estado de sesión sobre el lienzo y formulario con etiquetas visibles. Estadísticas en un bloque propio y tratamiento separado de error y cierre de sesión. Conserva los modos conectados existentes y el estado sin configuración. |
| PDF y OCR | El PDF mantiene sus píxeles, proporciones, zoom y navegación. OCR separa páginas pendientes, aviso de privacidad, acción principal, fragmentos reconocidos y recuperación. Las restricciones de ancho se activan después del montaje. |
| Apertura | El fondo usa la misma Leche/Ciruela de Inicio. Margi usa el PNG transparente oficial y el JPEG original se conserva. Sigue disponible la inyección de una vista animada. |

La captura sepia del 60.1 mostraba un aviso de figura vectorial en el lugar de la cubierta. El EPUB de Don Quijote declara una sola imagen, un JPEG. `StoredImageView` construía la etiqueta SVG visible antes de resolver la carga raster. V7 la oculta al iniciar y la muestra únicamente en el estado vectorial o con el mensaje de error correspondiente. Se conserva el archivo original, la lectura raster asíncrona y el tamaño reservado.

## Movimiento

| Interacción | Tratamiento y límite |
| --- | --- |
| Pulsar acciones principales | Estado presionado de UIButton y estado habilitado de cada operación real. |
| Abrir obra, apertura y pestañas | Push nativo y feedback existente de Inicio. La apertura conserva su disolución de 180 ms y la selección de tab sus 200 ms. Reducir movimiento aplica la alternativa directa. La cápsula conserva su variante con Reducir transparencia. |
| Aparecer acciones de selección | Opacidad de 140 ms en la barra cuando se abre, con interacciones habilitadas. Reducir movimiento muestra la barra de inmediato. |
| Cambiar tema | Disolución de 150 ms en la hoja de ajustes al elegir un tema. La preferencia y el papel se aplican en el mismo evento. |
| Audio del fragmento | Opacidad de 140 ms al cambiar el texto de un estado real, sin tocar el layout ni animar cada reloj. Los signposts siguen midiendo comando y estado de reproducción. |
| Guardado, Repaso y racha | Confirmación háptica tras guardar una nota con éxito. Se conserva el reconocimiento de Margi tras un repaso nuevo y la disolución de 160 ms cuando la racha real cambia. |

El archivo animado definitivo y la decisión sobre el símbolo naranja pequeño quedan con Villa y el equipo. La revisión de refs y recursos encontró la imagen oficial y su variante transparente, sin una secuencia oficial adicional publicada en el repositorio. Se mantiene el símbolo vigente hasta esa confirmación. AppIcon conserva el archivo existente.

## Commits y archivos

| Commit | Archivos principales |
| --- | --- |
| `01d977d` | Tokens y superficies en `AppTheme.swift`. |
| `768f27b` | `ReaderViewController.swift`, `ReaderBlockViews.swift`, `ReaderSheets.swift`, `ReaderSettingsViewController.swift` y cabecera compartida. |
| `c1787de` | Reproductor y Audio del libro en `ReaderViewController.swift` y `ReaderSheets.swift`. |
| `bc5391f` | Cita, herramientas y resultados en `ParagraphHelpViewController.swift`. |
| `23a8dac` | Cuestionario y resultados en `RepasoView.swift`. |
| `9375535` | `AccountViewController.swift` y `PDFSupportControllers.swift`. |
| `192b809` | `LaunchView.swift` y confirmaciones de lectura, audio y ajustes. |
| `76184fa` | Regresión raster, ajuste de Dynamic Type en Repaso, `TabGeometryTests.swift`, exportador y revisión de restricciones. |

## Evidencias y verificación

El manifiesto conserva los 67 nombres y agrega siete fixtures con prefijo `MargenOffline-v7-`. `ayuda-pista-fixture`, `ayuda-claro-fixture` y `ayuda-explicacion-fixture` muestran los tres resultados. `ayuda-carga-fixture` y `ayuda-error-fixture` recorren el consentimiento con transporte simulado en XCTest. `repaso-cuestionario-fixture` y `repaso-cuestionario-texto-grande-fixture` montan el mismo cuestionario restaurado en claro y en oscuro con Dynamic Type. Se amplió la comprobación del editor para alcanzar el botón principal con teclado abierto. El nuevo XCTest de raster exige que el aviso SVG permanezca oculto durante la carga del JPEG y sea visible para un SVG.

Se esperan **178 XCTest** y se conservaron las 71 pruebas backend. Full espera **74 PNG** y visual **65**. OCR conserva uno, inspect conserva el mínimo histórico de 27, y reader-regressions exporta diagnósticos de dos métodos. Los cinco modos y el job ARM64 siguen con el mismo runner, Xcode del workflow y deployment target.

En Arch Linux pasaron las 71 pruebas backend con PostgreSQL 17 real, actionlint, XML de Storyboards, diff, comparación de nombres y una prueba del exportador con `xcresulttool` simulado. Tree-sitter cubrió los Swift modificados. En Cuenta se conserva una limitación del parser ante el `switch try await` de la base, comprobada con una expresión equivalente en memoria. La compilación, XCTest, los PNG de V7 y el rendimiento nativo quedan pendientes.

### Protocolo nativo

1. **Simulator offline.** Ejecutar reader-regressions y Full. Revisar Claro/Oscuro/Sepia y texto extremo. Probar voz del iPhone, pausa/reanudación, cambio de velocidad, error, racha, edición de notas y restauración de Repaso. Reconocer una página, revisar, guardar y reabrir OCR. Rotar, recorrer controles con VoiceOver y comprobar foco, contraste, Reducir movimiento y Reducir transparencia.
2. **iPhone offline.** Repetir con un documento real y una nota guardada. Medir memoria de apertura, EPUB, hoja, PDF/OCR en Instruments y volver al texto tras cada herramienta. Registrar toque, estado de preparación, transporte y primer sonido audible por separado, con y sin caché. Verificar pulsación, cambio de tema, regreso y guardado con interacción real.
3. **Ensayo conectado autorizado por Emanuel.** Con configuración temporal de ensayo fuera del ZIP y de los logs, separar Deepgram frío y cacheado, Entender y sus consentimientos, corrección de cifras y citas, generación real de Repaso, autenticación y revocación de estadísticas. Los fixtures solo prueban presentación y rutas locales. El tiempo hasta el primer sonido audible todavía requiere medición.

Una vez publicada la rama con autorización, ejecutar cada modo por separado y esperar que termine antes de lanzar otro. `full` incluye la galería. `visual` sirve para revisar solo las capturas.

```bash
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v7 -f mode=reader-regressions
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v7 -f mode=visual
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v7 -f mode=full
```

Verificar `BUILD-INFO.json` y comparar las nuevas capturas con el 60.1 en igual documento, tamaño y estado. El protocolo [V5.3](v5-3-verification.md) y la revisión [V6.1](v6-1-art-direction.md) conservan los escenarios previos.
