# Margen iOS · Auditoría de integración

## Ramas verificadas el 9 de diciembre de 2026

| Referencia | Commit | Resultado |
| --- | --- | --- |
| `feat/sebastian-uikit-design` | `8c8253dda566438035c1fe078049df223faafecf` | Base visual V4.3 y respaldo local intacto. |
| `origin/main` | `e644e5c53767b5d8092d32210911fe4773d932c0` | Integrado en `1c14dcf`. |
| `origin/feat/default-library` | `e69120979a67e12864528a1b37e2918bd16d1713` | Ya incluido en `main`. |
| `origin/feat/reader-experience` | `1d3293b282382636cff8e0126120481792806a0d` | Ya incluido en `main`. |
| `origin/feat/supabase-auth-analytics` | `b18d5f45b762f6490e88070dda2176cd36828b90` | Ocho commits sobre `main`. El PR #12 sigue abierto. GitHub Actions pasó en ese SHA. Integrado localmente en `d136dd8`. |

El trabajo está en `integration/sebastian-margen-final`. `main` local y la rama visual conservan sus punteros. La rama de integración todavía requiere publicación autorizada para compilarla en GitHub Actions. [PR #12](https://github.com/margen-app/margen/pull/12) · [CI de Supabase](https://github.com/margen-app/margen/actions/runs/48296818326) · [CI de V4.3](https://github.com/margen-app/margen/actions/runs/48140635582)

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

`Margen-Visual` está preparado para las nueve capturas V4.3 (`MargenVisual-*`) y 18 vistas integradas (`MargenOffline-*`). Todas se tomarán de vistas UIKit montadas en el simulador. Las primeras nueve usan fixtures de geometría. La nueva galería importa los tres libros distribuidos a un almacén aislado. Los ejemplos de marcadores, resaltados y notas, así como el PDF escaneado, son datos preparados exclusivamente para XCTest y llevan `fixture` en el nombre. La captura de Apertura monta el componente; en Appetize se verifica la transición completa desde un inicio limpio. La primera ejecución integrada y sus PNG siguen pendientes.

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

En Linux pasaron las 49 pruebas Node, incluidas las dos contra PostgreSQL 17.12 desechable. Las dos pruebas de PostgreSQL pasaron en cinco repeticiones adicionales. También se verificaron las fases del proyecto y sus archivos, hashes de libros, XML, lectura sintáctica de Swift en los cambios, `actionlint`, Bash, Python y la extracción de attachments con un manifiesto sintético. El parser Swift repite dos observaciones preexistentes sobre la sintaxis de las clausuras de traits de UIKit. Quedan por ejecutar la compilación Xcode, XCTest, la galería y la revisión interactiva del nuevo build en Appetize.

Cuando se autorice publicar, usa estos comandos en la terminal de Arch Linux.

```bash
cd /home/seba/Proyectos/IOS/margen
branch=integration/sebastian-margen-final
git status --short --branch
git log -1 --format=%H "$branch"
git push --no-follow-tags --set-upstream origin "refs/heads/$branch:refs/heads/$branch"
gh workflow run ios.yml --repo margen-app/margen --ref "$branch"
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
