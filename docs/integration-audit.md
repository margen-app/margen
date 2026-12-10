# Margen iOS · Auditoría de integración

## Ramas verificadas el 9 de diciembre de 2026

| Referencia | Commit | Resultado |
| --- | --- | --- |
| `feat/sebastian-uikit-design` | `8c8253dda566438035c1fe078049df223faafecf` | Base visual V4.3 y respaldo local intacto. |
| `origin/main` | `e644e5c53767b5d8092d32210911fe4773d932c0` | Integrado en `1c14dcf`. |
| `origin/feat/default-library` | `e69120979a67e12864528a1b37e2918bd16d1713` | Ya incluido en `main`. |
| `origin/feat/reader-experience` | `1d3293b282382636cff8e0126120481792806a0d` | Ya incluido en `main`. |
| `origin/feat/supabase-auth-analytics` | `b18d5f45b762f6490e88070dda2176cd36828b90` | Ocho commits sobre `main`. El PR #12 sigue abierto. GitHub Actions pasó en ese SHA. Integrado localmente en `d136dd8`. |

El trabajo está en `integration/sebastian-margen-final`. `main` local y la rama visual conservan sus punteros. El primer commit integrado se compiló remotamente. La revalidación de las correcciones de XCTest se detalla abajo. [PR #12](https://github.com/margen-app/margen/pull/12) · [CI de Supabase](https://github.com/margen-app/margen/actions/runs/48296818326) · [CI de V4.3](https://github.com/margen-app/margen/actions/runs/48140635582)

## Resolución de la integración

| Archivo | Resolución |
| --- | --- |
| `Margen.xcodeproj/project.pbxproj` | Conserva la unión de las fases de compilación y recursos. El target `Margen` contiene los Storyboards, ilustraciones, cuatro fuentes con licencia, tres libros de ejemplo y código de Cuenta. `MargenTests` contiene las pruebas de Emanuel y las de geometría. |
| `Margen/Views/LibraryViewController.swift` | La acción de importación conserva `@IBAction` y toma la reserva del coordinador antes de presentar el selector. El flujo de importación manual y presentación de progreso convive con la importación automática. |
| `Margen/App/AppDelegate.swift` | El arranque monta las escenas de Inicio y Biblioteca desde Storyboard, mantiene las tres pilas y dispara la importación de ejemplo tras abrir Core Data. Conserva la restauración de Cuenta, el servicio de estadísticas con permiso y el acceso al lector desde cada pestaña. |
| `Margen/Views/HomeViewController.swift` | Integra el callback de Cuenta con un botón de 44 × 44 pt en la fila de marca, visible con la barra nativa de navegación oculta en Inicio. |
| `MargenTests/TabGeometryTests.swift` | Conserva las pruebas V4.3 y agrega evidencias de las pantallas integradas. |
| `backend/test/postgres.integration.test.mjs` | Corrige dos expectativas descubiertas usando PostgreSQL 17.12. Un permiso repetido puede responder `unchanged` antes de la revocación y los tokens de versión incluyen microsegundos que `Date` trunca. La prueba comprueba que la revocación avanza la versión y prevalece. |
| `.github/workflows/ios.yml` | Añade un PostgreSQL efímero para las pruebas, trazabilidad de los artifacts y controles sobre el bundle offline. Conserva XCTest, las capturas y el ZIP ARM64. |

Los dos Storyboards permanecen iguales a V4.3, siguen siendo editables y conservan sus identificadores, outlets y acciones. La paleta clara y oscura, la cápsula nativa, las ilustraciones, Plus Jakarta Sans y el componente de racha mantienen los archivos de V4.3. El código de producción del lector, Repaso, Core Data, importación, Supabase y backend coincide con la rama de Emanuel en esas áreas. Para ver la lista acumulada de archivos recibidos de ambas ramas, ejecuta `git diff --name-status 8c8253d HEAD` desde el repositorio.

## Biblioteca predeterminada

| Recurso | Control local |
| --- | --- |
| `Don Quijote.epub` | Miembro del target, hash aprobado y archivo EPUB válido. El motor lee el EPUB según su orden de capítulos. |
| `El ciclo del agua.pdf` | Miembro del target, hash aprobado y PDF de dos páginas con texto extraíble. |
| `Cuentos de amor de locura y de muerte.txt` | Miembro del target y hash aprobado. |

`DefaultLibrary.swift` conserva las identidades fijas, las marcas de finalización y la conciliación cuando se interrumpe una importación. Una eliminación confirmada se conserva entre lanzamientos. Las pruebas del paquete cubren paridad con la importación manual, duplicados, borrado, recuperación y prioridad del selector. CI además comparará los tres archivos del `.app` con los originales mediante `cmp`.

## Pantallas, funciones y evidencias

`Margen-Visual` está preparado para las nueve capturas V4.3 (`MargenVisual-*`) y 18 vistas integradas (`MargenOffline-*`). Todas se tomarán de vistas UIKit montadas en el simulador. Las primeras nueve usan fixtures de geometría. La nueva galería importa los tres libros distribuidos a un almacén aislado. Los ejemplos de marcadores, resaltados y notas, así como el PDF escaneado, son datos preparados exclusivamente para XCTest y llevan `fixture` en el nombre. La captura de Apertura monta el componente; en Appetize se verifica la transición completa desde un inicio limpio. Se recuperaron 26 PNG originales del build 38.3. Falta la captura de OCR de ese build.

| Sección | Comportamiento que preserva la integración | Evidencia preparada o revisión pendiente |
| --- | --- | --- |
| Apertura, Inicio y racha | Overlay con reducción de movimiento, importación tras abrir la base, retomar posición y racha real de 13 semanas. | Apertura como componente, Inicio con ejemplos y galería V4.3. En Appetize, observar el primer lanzamiento y luego reabrir tras borrar un ejemplo. |
| Biblioteca | EPUB, PDF y TXT reales. Selector nativo, progreso, cancelación, reanudación y eliminación. | Tres formatos, vacío y poblado. Verificar importación y borrado con un archivo público de prueba. |
| Lector Scroll y Páginas | Dos modos con ancla de lectura compartida. Transiciones Deslizar, Curl, Desvanecer y Ninguna, con prioridad a Reducir movimiento. | Ambas vistas con texto real de Don Quijote. Pasar una página hacia delante y atrás en Appetize. |
| Temas y ajustes, guía de línea | Tipografía Serif/Sans, tamaño, interlineado, márgenes y temas Sistema, Claro, Oscuro y Sepia. Guía de línea ajustable. | Dos posiciones de la hoja de ajustes. Comprobar manualmente cada tema aplicado, conservar ancla y verificar la guía con VoiceOver. |
| Índice y marcadores | Índice por sección y marcadores locales que vuelven al bloque guardado. | Índice del EPUB y lista de marcadores preparada con Core Data. Comprobar un salto y su retorno manualmente. |
| Resaltados y notas | Rangos de texto y notas en Core Data. La interfaz de anotaciones se ofrece para contenido refluible. | Resaltado visible y pestaña Notas con anotaciones de prueba. Revisar alta, edición y vuelta al fragmento. |
| Buscar, copiar, compartir y traducir | Búsqueda en el libro, portapapeles, hoja de compartir y traducción del sistema cuando está disponible. | Búsqueda en Don Quijote. Copiar/compartir y disponibilidad de idiomas por verificar en runtime compatible. |
| Audio y almacenamiento | Voz del iPhone, audio remoto Deepgram por fragmento y preparación consentida del libro por separado. Estado de descarga y caché con limpieza. | Hoja del libro sin descarga. Validar voz del iPhone en runtime con voces instaladas y descarga/caché con backend de prueba. |
| Ayuda del fragmento | Pista, Claro y Explícalo tú, limitados al fragmento seleccionado con consentimiento. | Hoja antes de enviar. Errores del proveedor y salida con citas requieren backend de prueba. |
| Repaso | Entrada por pestaña o lector, selección de sección ya leída, tres preguntas validadas, respuestas mezcladas, historial, resultados y citas. | Entrada sin sesión. Validar generar, responder, reabrir resultado y navegar a una cita con backend de prueba. |
| PDF y OCR | Página PDF original y reconocimiento Vision acotado, con vista previa, cancelación y guardado en el dispositivo. | PDF original y entrada a OCR con escaneo de prueba. Ejecutar y revisar la vista previa en el simulador antes de guardar. |
| Cuenta y estadísticas | Alta, sesión, cierre y permiso opcional para estadísticas. Cuenta muestra el consentimiento y su estado de sincronización. | Cuenta sin configurar. Validar alta, confirmación de correo, restauración, permiso y revocación con un proyecto Supabase autorizado. El tablero numérico queda fuera del alcance implementado. |

## Preparación del build offline

El workflow manual construye `Debug` para `iphonesimulator` ARM64 desde `Margen.xcodeproj`. `BUILD-INFO.json` acompaña `Margen-Visual`, `Margen-Appetize` y `Margen-XCTest-<sha>`. Incluye commit obtenido del checkout, ref, ejecución, configuración y build `número-de-ejecución.intento`. El mismo build se escribe en `CFBundleVersion`. Los artifacts se retienen tres días.

Los cuatro ajustes de configuración de API y Supabase se vacían en XCTest y en la exportación. Antes de comprimir, el workflow verifica `Info.plist`, inspecciona archivos de `Margen.app` para detectar los valores de servicios del proyecto, compara los libros, comprueba arquitectura y plataforma Mach-O, y restablece la política ATS predeterminada de Apple en el bundle offline. Se detectaron valores preexistentes de URL y token en `project.pbxproj`; quedan fuera del export offline. Emanuel debe verificar si el token sigue activo y coordinar el reemplazo si corresponde.

Para una validación autorizada con servicios se necesita un proyecto Supabase de prueba (`MARGEN_SUPABASE_URL` y clave publicable `MARGEN_SUPABASE_ANON_KEY`), una API HTTPS de prueba (`MARGEN_API_BASE_URL`), verificación de JWT en el backend (`SUPABASE_URL` y JWKS o la configuración HS256 correspondiente) y PostgreSQL desechable con la migración `001_analytics.sql`. DeepSeek y Deepgram requieren claves de prueba en el servidor para sus escenarios. Los JWT de mantenimiento, claves de servicio y credenciales de producción se mantienen fuera de la app y los artifacts. La recopilación sigue requiriendo permiso explícito. [Configuración del repositorio](development.md) · [Contrato de Cuenta y estadísticas](accounts-and-analytics-plan.md)

## Refinamiento visual posterior a la prueba integrada

Las referencias de Onlook V3.1, V3.2 y V3.8 y los tableros de fases posteriores se consultaron desde el paquete de handoff original. La carpeta local `Margen_Handoff_Visual` no estaba disponible en este equipo. El paquete y las imágenes quedan como referencias. Los recursos de la aplicación siguen siendo los originales de V4.3.

1. **Apertura, Inicio y Biblioteca.** Comparar el arranque con movimiento reducido, el botón Cuenta con Dynamic Type y el acomodo de títulos reales largos en Bibliotecas clara y oscura. Revisar la transición hacia el progreso de importación y conservar la cápsula y la racha.
2. **Lector y Contenidos.** Usar las referencias de lectura y del índice para ordenar acciones, conservar un área de lectura tranquila y unificar contraste de selección. Diseñar la extensión a Marcadores, Notas, Búsqueda, los cuatro temas y la guía de línea, que no tienen cobertura completa en Onlook.
3. **Audio y Ayuda.** Extender los estados de voz, preparación y error de Onlook al progreso del libro completo, caché y limpieza. Aplicar la misma jerarquía al texto original, consentimiento y citas. Conservar los controles nativos de compartir y traducir.
4. **Repaso, PDF y OCR.** Alinear las hojas de selección, preguntas, resultados, cita y guardado con los patrones ya explorados. Diferenciar con color y texto el progreso de OCR, la vista previa y el estado guardado, en ambas apariencias.
5. **Cuenta y estadísticas.** Diseñar acceso, formularios, validaciones, confirmación de correo y estados de permiso activo, pendiente y revocado. Validar con Emanuel los mensajes de privacidad antes de aplicar la identidad visual.

## Verificación y ejecución autorizada

En Linux pasaron las 49 pruebas Node, incluidas las dos contra PostgreSQL 17.12 desechable. Las dos pruebas de PostgreSQL pasaron en cinco repeticiones adicionales. También se verificaron las fases del proyecto y sus archivos, hashes de libros, XML, lectura sintáctica de Swift en los cambios, `actionlint`, Bash, Python y la extracción de attachments con un manifiesto sintético. El parser Swift repite dos observaciones preexistentes sobre la sintaxis de las clausuras de traits de UIKit. En el build 38.3 pasaron el backend y la exportación a Appetize. La suite iOS quedó roja por el incidente descrito abajo.

### Incidente de Auto Layout al abrir OCR

El registro interno de `XCTWaiter` en los dos `.xcresult` confirma una `NSGenericException` al activar una restricción entre `UILabel.width` y `UIStackView.width` sin ancestro común. En `ScannedPagesViewController`, la restricción del ancho de `failedLabel` se activaba en `buildLayout()` durante `viewDidLoad()`. La etiqueta solo entra en la jerarquía de `contentStack` en la fase de error. Los constructores de títulos, notas y texto reconocido también creaban y activaban sus restricciones de ancho antes de montar esas vistas. Ahora `render()` desactiva las restricciones de la fase anterior y activa las nuevas después de montar el contenido. [Documentación de Auto Layout](https://developer.apple.com/documentation/uikit/nslayoutconstraint/isactive)

| Build | Excepción registrada en Lima | Cierre del proceso |
| --- | --- | --- |
| 38.3 | `NSGenericException` a las 14:12:29.869. La última captura guardada fue el PDF original. | `SIGABRT` en `_swift_task_dealloc_specific` bajo `TaskLocal.withValue` en el observador de XCTest. [Ejecución](https://github.com/margen-app/margen/actions/runs/48371126007/attempts/3) |
| 39.1 | La misma `NSGenericException` a las 15:09:44.975, tras importar el PDF escaneado. El manifiesto registra 0 de 1 PNG. | `SIGSEGV` en `swift_task_localValuePopImpl()` bajo el mismo observador de XCTest. [Ejecución](https://github.com/margen-app/margen/actions/runs/48392423721/attempts/1) |

Las líneas de captura que aparecen al final del log de GitHub también están en el registro interno y se volcaron después del aviso de salida del proceso. La excepción identifica la activación de Auto Layout durante la carga de la pantalla. El fallo ocurre antes de que pueda ejecutarse **Reconocer texto**. El efecto independiente de `Task.detached` sobre el observador de XCTest queda sin confirmar.

La prueba síncrona `TabGeometryTests.testScannedPagesReadyScreenLoadsAndFits` carga la pantalla inicial antes de montarla y comprueba su título y botón en dos anchos. La prueba integral conserva la importación del PDF escaneado, valida la página sin texto y ejecuta la captura en la tarea de XCTest sobre `MainActor`. Al volver de la preparación y el desmontaje, registra el PNG como adjunto en el método de prueba. Las etapas `[MargenCapture]` marcan el principio y el final de cada operación, desde la carga del controlador hasta `add(attachment)`.

Margen CI tiene cuatro modos de ejecución manual. `ocr` ejecuta la regresión de Auto Layout y la captura integral de OCR, `visual` ejecuta los ocho grupos y `inspect` descarga y extrae un resultado histórico disponible. Estos tres modos omiten el backend y el empaquetado Appetize. `full` ejecuta la suite completa con backend, geometría, galería y Appetize. Si XCTest falla, el extractor sigue publicando los PNG válidos y `MANIFEST.json` con el estado, los archivos disponibles y los faltantes. Si XCTest pasa pero falta una evidencia del alcance seleccionado, la extracción publica el manifiesto y marca el job como fallido. El resultado histórico identificado por `inspect` conserva el `BUILD-INFO.json` original y los diagnósticos disponibles.

Una vez publicada la corrección, ejecuta primero `ocr`, luego `visual` y por último `full`. Usa el mismo SHA y comprueba `BUILD-INFO.json` y `MANIFEST.json` en cada ejecución. El alcance esperado es 1, 18 y 27 PNG respectivamente.

```bash
branch=integration/sebastian-margen-final
gh workflow run ios.yml --repo margen-app/margen --ref "$branch" -f mode=ocr
# Después de validar OCR
gh workflow run ios.yml --repo margen-app/margen --ref "$branch" -f mode=visual
# Si necesitas volver a inspeccionar el artifact original antes de que caduque
gh workflow run ios.yml --repo margen-app/margen --ref "$branch" -f mode=inspect -f source_run=48371126007
```

Cuando se autorice publicar, usa estos comandos en la terminal de Arch Linux.

```bash
cd /home/seba/Proyectos/IOS/margen
branch=integration/sebastian-margen-final
git status --short --branch
git log -1 --format=%H "$branch"
git push --no-follow-tags --set-upstream origin "refs/heads/$branch:refs/heads/$branch"
gh workflow run ios.yml --repo margen-app/margen --ref "$branch" -f mode=full
gh run list --repo margen-app/margen --workflow ios.yml --branch "$branch" --event workflow_dispatch
```

También se puede seleccionar esa rama en **Actions → Margen CI → Run workflow**. Selecciona el ID del run que coincida con el commit y descárgalo con GitHub CLI. [Ejecución manual en GitHub](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)

```bash
run_id=ID_DE_LA_EJECUCION
gh run watch "$run_id" --repo margen-app/margen --exit-status
gh run download "$run_id" --repo margen-app/margen --dir artifacts
cat artifacts/Margen-Appetize/BUILD-INFO.json
unzip -tq artifacts/Margen-Appetize/Margen-Appetize.zip
```

En Appetize, usa **Upload** y selecciona el ZIP interior `Margen-Appetize.zip`. El ZIP contiene `Margen.app` y se puede subir directamente. Para verificar el flujo completo, abre la app recién instalada y espera la importación de los tres libros antes de revisar cada pantalla. Conserva `BUILD-INFO.json` junto con tus capturas. [Formato iOS de Appetize](https://docs.appetize.io/platform/app-management/uploading-apps/ios)

## Validación de Margen V5

La rama `feat/sebastian-margen-v5` parte de `10cd00c73c3bd9266f711056bdaf02384bd478a3`. En ese commit, Margen CI #41, intento 2, confirmó la apertura de OCR en macOS con dos pruebas aprobadas y un PNG. La galería V5 vuelve a comprobar la apertura. El reconocimiento y guardado del texto quedan por validar desde la aplicación.

| Modo | Alcance esperado en V5 |
| --- | --- |
| `ocr` | Dos pruebas y un PNG del estado previo al reconocimiento. |
| `visual` | Nueve grupos de capturas integradas y 32 PNG, incluidas 13 evidencias nuevas en oscuro. |
| `full` | Suite completa, 41 PNG y `Margen-Appetize` para simulador ARM64. |
| `inspect` | Extrae las capturas disponibles de una ejecución histórica. Las capturas oscuras de V5 se exportan cuando están presentes. |

La imagen de Biblioteca exige que Cuenta esté desmontada y que los títulos de los tres documentos estén visibles en la pestaña activa. La del PDF original comprueba encuadre, centro y proporción. Las evidencias de notas, resultados de Repaso y OCR usan los fixtures identificados en sus nombres. El artefacto offline conserva los servicios externos desactivados.

La apertura usa la marca provisional compartida con Inicio. El logotipo y el personaje definitivos quedan pendientes de la entrega de Villavicencio.

Una vez autorizado el push, desde el repositorio ejecuta `git push --no-follow-tags --set-upstream origin feat/sebastian-margen-v5`. Usa esa rama en **Actions → Margen CI → Run workflow**. Ejecuta `visual` y luego `full` sobre el mismo SHA. El comando equivalente es `gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v5 -f mode=visual`. Para el empaquetado cambia el modo a `full`. Antes de comparar capturas, comprueba el SHA en `BUILD-INFO.json` y el alcance en `MANIFEST.json`.

## Margen V5 y refinamiento V5.1

La rama de trabajo es `feat/sebastian-margen-v5`. El build **48.1** del commit `9503716da0258d79c5cc24ea55331e75e15ad2c2` compiló en macOS, aprobó 164 pruebas iOS y 49 de backend, y exportó 41 de 41 PNG con manifiesto completo y un ZIP ARM64 para Appetize. [Margen CI 48.1](https://github.com/margen-app/margen/actions/runs/48594118823/attempts/1)

La auditoría contrastó los 41 PNG de ese build con Onlook V3.1–V3.8 y Duonote. Las capturas del lector montaban el controlador como raíz, así que carecían de una pantalla anterior. También dejaron en blanco el título de la cabecera personalizada. V5.1 usa el título nativo de UIKit, reserva espacio para el regreso y conserva la acción Repaso en Más opciones. La evidencia de lectura ahora utiliza una pila con Biblioteca como origen y comprueba título, regreso y destino al desapilar.

| Modo | V5 | V5.1 previsto |
| --- | --- | --- |
| `ocr` | 1 PNG | 1 PNG y las dos pruebas de apertura |
| `visual` | 32 PNG | 35 PNG |
| `full` | 41 PNG | 44 PNG, suite completa y ZIP ARM64 |
| `inspect` | Alcance histórico | Exporta también las evidencias de V5.1 si existen en el resultado histórico |

Los tres PNG añadidos cubren las acciones Entender y Escuchar junto a un fragmento seleccionado, las cuatro muestras de tema y Mi repaso con una posición guardada y una sesión de prueba. Los 41 nombres de V5 permanecen en el manifiesto. La selección de texto y los documentos de las capturas proceden de la biblioteca de prueba. Los ejemplos de anotaciones, OCR y sesiones de Repaso permanecen en XCTest.

V5.1 conserva las 164 pruebas iOS y las 49 de backend. Añade regresiones para los ajustes discretos y el contraste en claro y oscuro, y amplía las comprobaciones de retorno, foco del editor, acceso al consentimiento y etiquetas de OCR. Los pares de texto normal auditados con los valores sRGB de los estilos compartidos miden entre **5,47:1 y 13,82:1**. La compilación y la revisión real de V5.1 en macOS siguen pendientes, incluida la interacción con el teclado y VoiceOver. El reconocimiento y guardado de OCR y los servicios externos siguen requiriendo validación separada. Villavicencio mantiene a cargo el logotipo y personaje definitivos.

## Margen V5.2

La rama `feat/sebastian-margen-v5-2` integra el último `origin/main` verificado y conserva la referencia validada de V5.1. El alcance de CI pasa a 43 PNG en `visual` y 52 PNG en `full`, pendientes de ejecución en macOS. La matriz funcional, el diagnóstico de audio, los recursos de marca y los pasos para el entorno autorizado se detallan en [Verificación de Margen V5.2](v5-2-verification.md).
