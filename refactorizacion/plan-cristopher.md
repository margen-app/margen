# Cristopher · Plan de ejecución y preparación

La preparación documentada aquí separó clases antes de migrar la estructura
visual a Storyboard. No inició workers. La
[ejecución autorizada posterior](ejecucion-cristopher.md) desarrolla este plan
con tres workers en full access. Conserva UIKit, la apariencia y los contratos
de la app; Swift mantiene contenido dinámico, animaciones y lógica.

## Base comprobada

La inspección del 15 de diciembre de 2026 parte de `d3a3aba`. Después de
`git fetch origin`, `HEAD` y `origin/main` coinciden. No hay commits entrantes.
El diff de `0a93584` a esta base está vacío para `Margen`, `MargenTests`,
`Margen.xcodeproj` y `.github/workflows/ios.yml`. La carpeta preexistente
`work/`, sin seguimiento, se conserva.

Se recuperaron los tres ZIP de `db3cdfbe87358cd338bee3b03697ecdef703ba68`
fuera del árbol de fuentes. Sus SHA-256 coinciden con el manifiesto publicado;
también coinciden los 34 recursos de sus manifiestos internos. Se leyeron las
instrucciones y se revisó el alcance de los hunks antes de extraer clases.
Los tres parches pasan individualmente `git apply --check` antes de la
extracción. Ninguno se aplicó. Consultar la [procedencia](recuperacion.md).

La preparación es un diff local sin commit ni publicación. Su base Git no
identifica por sí sola estos cambios sin confirmar. La compilación nativa y
la comparación visual de esta preparación siguen pendientes.

## Opciones y decisión

El reparto agrupa trabajo relacionado y limita los archivos compartidos.

- **Un worker por pantalla:** produce cinco entregas pequeñas, pero aumenta
  las sesiones y los cruces de inicializadores y recursos. No es el reparto
  elegido para esta ejecución.
- **Tres workers por módulos:** Lector; Ajustes seguido de Audio; Ayuda IA
  seguida de OCR. Es la opción recomendada y solicitada. La ejecución posterior
  usa checkpoints entre escenas y revisión del orquestador al recibir cada
  tarea terminada, sin espera humana entre las dos escenas de un worker.
- **Migración secuencial por el orquestador:** sirve si se prioriza reducir la
  coordinación o falta acceso a los modelos. Requiere cambiar el reparto con
  Cristopher; no es una sustitución automática.

T3 confirmó el orquestador actual `gpt-6.1-sol`, `reasoningEffort=high`, y la
oferta Codex de `gpt-6-luna` con `reasoningEffort=high`. Ese identificador
corresponde al GPT-6 Luna solicitado. Se usarán como máximo tres workers.
Antes de lanzarlos, comprobar la oferta si cambió el proveedor o se produjo un
error. Si el modelo deja de estar disponible, informar y esperar autorización
para sustituirlo. No se lanzaron agentes en esta entrega.

## Entrega 0: separación realizada

Las clases se trasladaron sin modificar sus cuerpos, inicializadores,
callbacks, restricciones ni acciones. Cada fuente nueva figura una sola vez
en Compile Sources del target Margen y en el grupo Views.

| Archivo nuevo en `Margen/Views/` | Origen | Dueño posterior |
| --- | --- | --- |
| `ReaderContentsViewController.swift` | `ReaderSheets.swift` | Villa |
| `BookSearchViewController.swift` | `ReaderSheets.swift` | Villa |
| `NoteEditorViewController.swift` | `ReaderSheets.swift` | Villa |
| `ReaderNoteDetailViewController.swift` | `ReaderSheets.swift` | Villa |
| `ReaderFolioViewController.swift` | `ReaderSheets.swift` | Villa |
| `ImportOptionsViewController.swift` | `ReaderSheets.swift` | Sebas |
| `BookAudioSheetViewController.swift` | `ReaderSheets.swift` | Cristopher |
| `ImagePreviewViewController.swift` | `ReaderBlockViews.swift` | Villa |
| `PDFPageImageViewController.swift` | `PDFSupportControllers.swift` | Villa |

`ReaderSheets.swift` conserva `SelectionActions` y `SelectionActionsBar`.
`ReaderBlockViews.swift` conserva caché, imagen almacenada, bloques, texto y
su punto de presentación. `PDFSupportControllers.swift` conserva OCR.
Los imports de origen se mantienen en las clases extraídas. El alias privado
`PageToolStyle` se conserva en OCR y se copia como alias privado al visor PDF;
no se amplían accesos privados. No se trasladaron puntos de presentación.

`Main.storyboard`, `MainStoryboardDependencies`, `dependencies.decode`,
las cuatro escenas de Sebas, `LibraryDocumentCell.xib`, el icono, los servicios
y las pruebas no se modificaron. No se registraron recursos de borrador.
La separación tiene comprobación estática; aún no tiene aceptación nativa.

## Dependencias detectadas en los borradores

La integración posterior debe resolver estas dependencias explícitamente.

1. `installSheetContent` y `applySheetConfiguration` aparecen como extensiones
   **private** nuevas dentro del parche de Villa para `ReaderSheets.swift`.
   No existen en la base. Tras separar archivos, Audio e ImportOptions no
   pueden consumirlas allí. El orquestador decidirá una implementación común
   pequeña en `SheetInterfaceSupport.swift`, con acceso interno acotado, o
   adaptará las llamadas con auxiliares locales. No copiar extensiones
   privadas suponiendo que serán visibles desde otros archivos.
2. `ReaderListEmptyStateView` está en el mismo parche y se comparte entre
   Buscar y Contenidos. Villa debe asignarle un archivo único antes de migrar
   ambos. `ReaderTextCell.xib` requiere revisar su clase y reutilización; no
   duplicar su registro ni sobrescribir una celda prototipo con otra clase.
3. Lector referencia `AjustesLector` y el parche propone navegación con
   selectores de relaciones. Sustituir esa creación por un creador explícito
   con `coder` y dependencias. El destino final se llama `Ajustes.storyboard`.
4. OCR propone `RepasoHeroCard`, ausente en la base. No condicionar OCR al
   cuestionario pendiente de Sebas. Adaptar sus bloques visuales conservando
   `MargiSectionScene` o acordar un componente compartido antes de integrarlo.
5. Ayuda modifica también `MargiSectionScene`, dentro de
   `ParagraphHelpViewController.swift`. El worker 3 conserva sus entradas
   actuales y revisa los consumidores de OCR. No modifica Core Data, API,
   consentimiento ni los componentes de otros dueños como efecto colateral.
6. Los cambios de constructores en `ReaderInitialLayoutTests.swift`,
   `RepasoViewTests.swift` y `TabGeometryTests.swift` los integra el
   orquestador.
   Mantener las aserciones y usar factories reales; no eliminar cobertura para
   conseguir una compilación.

Cada hunk se adapta al archivo extraído al migrar su escena. La comprobación
individual del parche anterior no prueba compatibilidad conjunta ni vigencia
sobre los archivos ya separados.

## Propiedad de archivos durante la ejecución

Las rutas de esta tabla son exclusivas. Un worker propone cambios en los
archivos ajenos mediante un informe; no los edita.

| Responsable | Archivos que puede escribir |
| --- | --- |
| Worker 1 · Lector | `Margen/Views/ReaderViewController.swift`, `Margen/Views/Lector.storyboard` |
| Worker 2 · Ajustes y después Audio | `Margen/Views/ReaderSettingsViewController.swift`, `Margen/Views/Ajustes.storyboard`, `Margen/Views/BookAudioSheetViewController.swift`, `Margen/Views/Audio.storyboard` |
| Worker 3 · Ayuda y después OCR | `Margen/Views/ParagraphHelpViewController.swift`, `Margen/Views/AyudaIA.storyboard`, `Margen/Views/PDFSupportControllers.swift`, `Margen/Views/OCR.storyboard` |
| Orquestador | `Margen/App/AppDelegate.swift`, `Margen/Views/Main.storyboard`, `Margen.xcodeproj/project.pbxproj`, `Margen/App/Info.plist`, `Margen/App/AppNavigation.swift`, `Margen/App/AppTheme.swift`, `Margen/Views/LaunchView.swift`, `.github/workflows/ios.yml`, pruebas y registro de entrega |

El orquestador conserva además `ReaderSheets.swift`, `ReaderBlockViews.swift`
y el posible auxiliar `SheetInterfaceSupport.swift`. No reorganizar carpetas
ni modificar los modelos, servicios o componentes dinámicos del lector como
parte de esta entrega. Una necesidad adicional requiere asignación concreta.

Mientras Worker 1 sea dueño de `ReaderViewController.swift`, el orquestador
no edita ese archivo. Worker 2 y Worker 3 entregan las llamadas que necesitan.
Tras finalizar y liberar Worker 1 su entrega, el orquestador conecta las
herramientas en ese archivo, una por vez. Lo mismo se aplica a correcciones:
se devuelve la propiedad antes de que otro escritor intervenga.

Los archivos extraídos de Villa y Sebas quedan fuera de estos workers.
Sebas mantiene importación y cuestionario; Villa mantiene notas, imágenes,
PDF, búsqueda, contenidos y Narración. `ReaderFolioViewController` es Narración
de Villa; `BookAudioSheetViewController` es Audio del libro de Cristopher.

## Contrato común de creación

Cada escena usa su clase como Custom Class y Storyboard ID, módulo `Margen`.
El worker entrega `static instantiate(...)` con entradas explícitas y un
inicializador `coder` que llama a `super.init(coder:)`. La factory usa
`UIStoryboard(name:bundle:)` e
`instantiateViewController(identifier:creator:)`. No se reinyectan datos en
otra instancia ni se depende de un selector de relación.

Se conserva cada inicializador anterior mientras lo utilicen rutas o pruebas.
La entrega identifica todos sus consumidores y propone su adaptación, sin
silenciar aserciones. Solo se retira la ruta anterior cuando la integración
haya actualizado sus usos y la comprobación nativa lo permita. Las factories
se prueban cargando sus recursos de producción y conectando outlets.

El worker elimina el montaje duplicado de la estructura migrada. En Storyboard
quedan visibles y editables los controles estáticos, grupos de estados,
contenedores, restricciones y conexiones. Swift conserva textos variables,
filas repetidas, páginas, dibujo, animación y selección de estados. Una escena
vacía que reconstruye toda la pantalla en `viewDidLoad` no cierra la migración.

## Briefs para los tres workers

Los siguientes contratos son asignaciones previstas. Antes del despacho,
guardar una especificación por worker con la base y el diff de preparación,
sus rutas permitidas, ubicación real del ZIP recuperado y ruta de informe.
Ningún worker crea ramas, ejecuta comandos Git que alteren estado, publica,
modifica configuración global, lanza subagentes ni ejecuta Xcode por su cuenta.
Puede hacer consultas Git de solo lectura y validaciones de XML y recursos.

### Worker 1: Lector

Usa `Lector.storyboard` y los hunks de `ReaderViewController.swift` del paquete
de Cristopher. Recibe `documentID`, `initialParagraphID`, `client`,
`showsRepasoShortcut`, `analytics` y `speech`, incluidos sus valores por
defecto.
Conserva los callbacks de selección, hojas, citas y herramientas existentes.

Migra contenedor, tabla, host de páginas, indicador, pie y barras estables.
Revisa carga, lectura, error, selección, reproducción y cambio de modo.
Mantiene ventana acotada, rangos UTF-16, notas, posición, página, guía y voz.
Lector abierto desde una cita mantiene `showsRepasoShortcut=false` y vuelve al
mismo resultado en la pila de origen. No incorpora por su cuenta las escenas
de Villa ni el cuestionario de Sebas.

Aceptación: abrir por Inicio, Biblioteca y cita; cambiar scroll/páginas y
tamaño; seleccionar, abrir una hoja y volver; guardar y reabrir en el mismo
punto. El orquestador revisa `ReaderInitialLayoutTests`,
`ReaderNavigationTests`, `ReaderPageLayoutTests`, `ReadingToolsTests`,
`ReaderFolioTests` y las capturas de modos y narración.

### Worker 2: Ajustes y después Audio del libro

Primero adapta `AjustesLector.storyboard` a `Ajustes.storyboard`. Recibe
`settings` y `defaults`; devuelve `onChange(ReaderSettings)`. Conserva muestra,
fuente, tamaño, interlineado, márgenes, tema, transición, guía y limpieza de
ambos almacenes de audio. Mantiene persistencia, Reducir movimiento y ancla.
La hoja conserva `.medium()` y `.large()`, cierre y tema del documento.

Aceptación de Ajustes: cada control aplica una vez, persiste al reabrir y
mantiene el párrafo. Revisar los tests existentes de ajustes y márgenes de
`TabGeometryTests`, y `testCaptureSettingsAndSearch`. Después de la revisión
continúa con Audio dentro de la misma asignación.

Para Audio usa `BookAudioSheetView.xib` como fuente de `Audio.storyboard` y
adapta los hunks a `BookAudioSheetViewController.swift`. Recibe `documentID`,
`context`, `client` y la instancia existente de `preparation`; el cierre es
modal, sin crear una sesión de narración nueva.

Conserva estados sin preparar, trabajo, pausa, continuación desde manifiesto,
completo, error, reintento y borrado. La preparación requiere su divulgación y
opt-in propios; abrir la hoja no inicia solicitudes. El audio del fragmento y
la voz del iPhone mantienen sus rutas. Aceptación: rechazar y cerrar sin red;
preparar con proveedor controlado, pausar, continuar tras reapertura, reintentar
y borrar sin mover el texto. Revisar `ReadingToolsTests`,
`SpeechAudioCacheTests`, `CacheCapacityTests` y `testCaptureAudioAndHelp`.

### Worker 3: Ayuda IA y después OCR

Primero usa `Entender.xib` para construir `AyudaIA.storyboard`. Recibe
`paragraph`, `client`, `results`, `analytics` y `reduceMotionEnabled`;
conserva `onDisappearCallback`. Revisa vista compacta y expandida, original,
Pista, Claro, editor opcional, consentimiento, carga, resultado, error y
reintento. Cancelar cierra la tarea; volver conserva selección y foco.

Aceptación de Ayuda: Pista y Claro se pueden abrir directamente, Explícalo tú
es opcional, el editor y el consentimiento son alcanzables con teclado y texto
grande, y solo sale el fragmento autorizado. Se conservan citas y alertas de
números. Revisar `ReviewAndAPITests`, las pruebas de ayuda y consentimiento de
`TabGeometryTests` y `testCaptureAudioAndHelp`. Después de la revisión continúa
con OCR dentro de la misma asignación.

Para OCR usa `ScannedPagesView.xib` como fuente de `OCR.storyboard` y adapta
solo `ScannedPagesViewController` en `PDFSupportControllers.swift`. Recibe
`documentID`, `pdfURL`, `pages` y `context`. El cierre y el guardado mantienen
el regreso actual al documento. No modifica el visor PDF de Villa.

Conserva preparado, trabajo, vista previa, guardado y fallo; cancelar,
descartar, reintentar y cerrar. El grupo lo limita `ScannedPageOCR.nextGroup`;
no hay cámara ni backend. Aceptación: reconocer páginas elegidas, alcanzar
Guardar con texto largo, descartar sin guardar y conservar el documento y
la página al volver. Revisar importación/OCR, el test de geometría de OCR y
el modo `ocr` existente, además de `testCaptureOCRDark` al cerrar.

## Integración y contenedor

El orquestador integra una escena por vez y concentra los cambios comunes.

1. Revisar esta separación en macOS cuando esté disponible. Si está bloqueado,
   los workers futuros pueden preparar sus recursos y cambios independientes,
   identificados como pendientes de validación nativa. La falta de Mac no
   convierte las verificaciones estáticas en aceptación de una escena.
2. Antes de cambiar pantallas, capturar la base de app `0a93584` o `d3a3aba`
   con las pruebas existentes y datos sintéticos. Conservar los diagnósticos
   de las ejecuciones fallidas de
   [recuperación](recuperacion.md#evidencia-de-ci).
3. Acordar las factories y resolver auxiliares compartidos antes de integrar
   llamadas que los necesiten. Despachar los tres briefs con rutas disjuntas.
4. Recibir Lector, Ajustes y Ayuda como primeras entregas. Revisar diff,
   contratos y XML; registrar fuentes y recursos una vez. Liberar la propiedad
   de Lector antes de conectar allí las factories de las herramientas.
5. Integrar Audio y OCR después de sus primeras escenas. Conectar entregas
   de Villa y Sebas cuando existan; conservar las rutas actuales hasta entonces.
6. Completar la estructura estática de contenedor y lanzamiento en una escena
   identificada de Main: host de contenido, lanzamiento, marca y estado de
   error con restricciones y outlets. Mantener el Tab Bar como escena inicial
   actual de Main y crear el contenedor explícitamente desde SceneDelegate con
   dependencias. La animación y el contenido de Margi siguen en Swift.
7. Mantener una sola ventana y los servicios actuales. No introducir un
   segundo arranque desde Info.plist, duplicar observadores ni relanzar
   importaciones. Conservar `dependencies.decode` alrededor de Main y Cuenta.

Lector se sigue empujando en la pila que lo abrió. Ajustes y Audio mantienen
sus hojas medianas/grandes; OCR conserva su hoja grande. No combinar un segue
con otro push o present para la misma acción.

## Verificación centralizada

Las capturas del usuario son opcionales para comenzar. La referencia de
aceptación se genera desde la app base; si Cristopher aporta imágenes, se
registran como referencias adicionales con su entorno.

En Linux se comprueban XML, IDs y destinos de conexiones, existencia de
recursos, registro único, integridad de clases, links de documentación y diff.
XML válido no demuestra que los outlets o selectores funcionen. No se ejecuta
una compilación Xcode por worker.

En macOS el integrador abre los recursos en Interface Builder y ejecuta una
compilación integrada y las pruebas enfocadas en cada escena. El workflow
[Margen CI](../.github/workflows/ios.yml) ya ofrece `reader-experience`, `ocr`,
`visual` y `full`, además de modos de regresiones e inspección. Usar
`reader-experience` para la integración del lector y herramientas, `ocr` para
OCR, y `visual` y `full` al cierre. Registrar el SHA realmente ejecutado y el
`BUILD-INFO.json`; no cambiar el workflow solo para crear otro carril.

GitHub Actions solo valida contenido publicado. La entrega actual no autoriza
commits, ramas nuevas, push ni ejecuciones remotas. Si se necesita Actions,
preparar primero el diff revisable y usar el flujo de publicación autorizado
por Cristopher y AGENTS.md. No atribuir a este diff las 216 pruebas iOS y 72
backend históricas de `0a93584`.

Cada antes/después usa el mismo dispositivo, runtime iOS, datos, tema, tamaño
de texto y estado. Fijar el simulador al comparar: la selección automática del
workflow puede elegir otro dispositivo o runtime entre ejecuciones. Revisar
pantalla pequeña, texto grande, oscuro, VoiceOver, Reducir movimiento, teclado,
gestos, cierre y retorno. Registrar defectos ya presentes en la base y separar
los nuevos; la igualdad de píxeles no sustituye la revisión de comportamiento.

## Evidencia de esta preparación y entrega futura

Las comprobaciones siguientes se ejecutaron sobre el diff local de preparación.

| Comprobación | Resultado real |
| --- | --- |
| Fetch y comparación con origin/main | Ambos en `d3a3aba`; sin cambios entrantes |
| ZIP y recursos internos | 3 ZIP y 34 recursos con huellas coincidentes |
| XML de borradores | 22 XML analizados sin error sintáctico |
| XML actuales | 5 storyboards y 1 XIB válidos e intactos |
| Extracción | 9 cuerpos idénticos al origen; 3 archivos conservados salvo extracción y espacio final |
| Proyecto Xcode | Parseo OpenStep; 9 fuentes únicas en el target; objetos existentes conservados salvo las listas ampliadas |
| Documentación | 96 enlaces locales y anclas comprobados en las 7 fichas; sin errores |
| Diff | `git diff --check` aprobado |
| Build, XCTest y apertura en Interface Builder | Pendientes; `xcodebuild` no está disponible en Linux |
| Capturas y comparación visual | Pendientes; no se ejecutó Actions ni se enlazó un Mac |

Ninguna de las cinco escenas pendientes se declara migrada por esta entrega.
El informe final de cada escena debe incluir archivos, storyboard e ID,
factory y dependencias, navegación conectada, estados, pruebas ejecutadas con
resultado y entorno, evidencia visual, limitaciones y bloqueos. Registrar el
SHA y cualquier diff local adicional. Actualizar la ficha de Cristopher al
aceptar la escena, diferenciando código integrado y aceptación visual.
