# Cristopher · Entrega local y validación nativa

> **Cierre actualizado 2026-12-15:** XCTest 219/219 y galería actual 95/95. El fixture integrado limita el TXT de captura a un párrafo en memoria y su comparación de contenido con la referencia se declara no equivalente. Consulta la [validación nativa actual](validacion-nativa-cristopher.md). Los artefactos están en `/Users/cristopherarias/Documents/Dev/margen-validacion-cristopher-20261215/worker-coordination/finish-resume-01/`.

La implementación local de las cinco pantallas y del contenedor parte de
`d3a3abad93c93ed1e93a2505f9d9fe3aa6144385`, sin commit ni publicación. La
validación nativa actual ejecutó 219 pruebas y exportó 95 PNG. Main → Inicio →
Lector y el fixture integrado muestran texto; el fixture se limita a un párrafo
TXT en almacenamiento temporal. La galería se revisó y compara escenas
equivalentes con la referencia, salvo los estados cuyo contenido cambió.

Los tres workers trabajaron con Codex GPT-6 Luna, esfuerzo high y full access.
Lector recibió una corrección consolidada; el orquestador reparó los defectos
confirmados durante la integración. Los informes originales se conservaron
como evidencia y no se tomaron como prueba de ejecución nativa.

El detalle que sigue conserva el reporte de la revisión estática anterior al
traslado a macOS. Para compilación, XCTest y capturas del candidato transferido,
prevalece la [validación nativa actual](validacion-nativa-cristopher.md).

## Archivos y contratos por escena

Las rutas de esta tabla son relativas a `Margen/Views/`, salvo el arranque.
Los nombres de las factories conservan sus entradas y valores por defecto.

| Escena | Archivos principales | Creación, dependencias y retorno |
| --- | --- | --- |
| Contenedor y lanzamiento | Main.storyboard, LaunchView.swift, LaunchOverlayView.xib y `Margen/App/AppDelegate.swift` | RootContainerViewController.instantiate con persistence, importer, client, defaultLibrary, auth y analytics. SceneDelegate conserva una ventana. Main mantiene su Tab Bar inicial y decode de dependencias |
| Lector | ReaderViewController.swift, Lector.storyboard y siete XIB de controles | ReaderViewController.instantiate recibe documentID, initialParagraphID, client, showsRepasoShortcut, analytics y speech. Se empuja en la pila de origen; la cita no ofrece Repaso otra vez |
| Temas y ajustes | ReaderSettingsViewController.swift, Ajustes.storyboard | Factory con settings y defaults; onChange conserva actualización y ancla. La hoja mantiene navegación, tema y detents del caller |
| Ayuda del fragmento | ParagraphHelpViewController.swift, AyudaIA.storyboard | Factory con paragraph, client, results, analytics y reduceMotionEnabled. Conserva onDisappearCallback, fragmento, tareas, consentimientos y retorno al lector |
| Audio del libro | BookAudioSheetViewController.swift, Audio.storyboard | Factory con documentID, context, client y preparation existente. Preparar, continuar, pausar, reintentar, eliminar y cerrar siguen siendo acciones explícitas |
| OCR | PDFSupportControllers.swift, OCR.storyboard | Factory con documentID, pdfURL, pages y context. Reconoce solo el grupo recibido; vista previa, guardado, descarte, error y cierre conservan documento y contexto |
| Selección de texto | ReaderSheets.swift, SelectionActionsBar.xib | SelectionActionsBar conserva su API, payload exacto, menús y callbacks de selección; carga su estructura desde XIB |

Los siete componentes del lector son `ReaderFooterView.xib`,
`ReaderBottomBarView.xib`, `ReaderFolioCompactView.xib`,
`ReaderSpeechErrorRow.xib`, `ReaderPlayerBarView.xib`,
`ReaderSelectedActionsRow.xib` y `ReaderPageIndicatorView.xib`.
Sus controles se conectan al objeto de producción mediante File's Owner;
las raíces son UIView normales para evitar cargas recursivas.

Las páginas, bloques, resultados, filas variables, estilos adaptativos,
animaciones y servicios permanecen en Swift. Se retiraron los montajes
programáticos duplicados de los cinco controladores. Se conservan los
constructores programáticos de componentes compartidos cuando forman parte
de las APIs usadas por otros módulos.

## Integración y preservación

La separación inicial entrega a Villa y Sebas ocho archivos sin cambios
posteriores de contenido: Contenidos, Buscar, Editor, Detalle, Narración,
ImportOptions, visor de imagen y visor PDF. Audio es el noveno archivo extraído
y sí recibió su migración. Todas las fuentes están registradas una vez.

Los recursos nuevos son cinco storyboards y nueve XIB. El proyecto contiene
en total diez storyboards y diez XIB registrados. Las nueve escenas previas de
Main y su controlador inicial se conservan. `MainStoryboardDependencies`,
`dependencies.decode`, la implementación del Tab Bar, los servicios y la
configuración de arranque automático permanecen sin cambios funcionales.

Se comprobaron por igualdad de bytes 103 archivos protegidos: datos,
servicios, backend, assets, configuración compartida, las escenas de Sebas,
LibraryDocumentCell.xib y el workflow. La carpeta preexistente `work/` se
conserva y no forma parte de los cambios del producto.

La revisión corrigió conexiones de XIB asignadas a una raíz incorrecta,
controles fuera de `subviews`, quince acciones de Ayuda/OCR que apuntaban al
File's Owner retirado y restricciones duplicadas del reproductor. También
restauró márgenes, zonas seguras, tipografías y prioridades de la base.
Los callbacks de layout y traits protegen el periodo anterior a la carga de
outlets. El consentimiento tiene un solo registro de acción.

## Comprobaciones realmente ejecutadas

La tabla combina análisis estático del diff con la ejecución nativa actual enlazada arriba.

| Comprobación | Resultado |
| --- | --- |
| Recuperación de borradores | Tres ZIP y 34 recursos internos con SHA-256 coincidentes; 22 XML recuperados analizados |
| Interfaces integradas | Diez storyboards y diez XIB analizados; IDs únicos y destinos, propiedades y acciones revisados |
| Jerarquía y restricciones XML | Estructura de subviews, File's Owner y ancestro compartido de restricciones comprobados |
| Proyecto Xcode | Parseo OpenStep y registros únicos de fuentes y recursos |
| Controles del lector | Siete recursos cargados, 73 outlets resueltos y grafo de carga sin recursión |
| Lógica del lector | 22 cuerpos de métodos idénticos a la base y dos con guardas explícitas antes de cargar outlets |
| Ayuda y OCR | 18 cuerpos de métodos de selección, consentimiento, solicitudes, reconocimiento y guardado idénticos a la base |
| Audio | Proyección completa de estados y consulta por documento idénticas a la base |
| Pruebas existentes | 22 construcciones cambiadas a factories; las aserciones anteriores se conservan |
| Diff | `git diff --check` sin errores |
| Build, XCTest, dispositivo y capturas | Estado actual y límites descritos en la validación nativa enlazada arriba |

Se añadió
`MainStoryboardTests.testToolStoryboardsBindActionsToTheirInjectedControllers`.
Instancia las escenas reales, comprueba que las acciones apuntan al controlador,
que el consentimiento comienza apagado y que cambiar de herramienta conserva
el fragmento. OCR carga sin reconocer ni guardar automáticamente. La prueba
se ejecutó en la suite completa actual.

## Continuación centralizada en macOS

Al cerrar la revisión apareció el Mac de Cristopher vinculado y alcanzable.
El enlace T3 tiene acceso `approval-required`; no equivale al full access de
los workers Linux. La validación puede continuar allí al aceptar el traslado
del hilo con sus cambios. No se modificó esa configuración de permisos.

Antes de ejecutar Xcode, el integrador debe conservar los cambios locales que
ya existan en el Mac, incluidos los prompts de refactorización. Confirmar la
base, los recursos nuevos y el diff transferido. No aplicar un parche encima
de cambios desconocidos ni atribuir al diff una prueba del main publicado.

La secuencia de comprobación es la siguiente.

1. Leer AGENTS.md, esta entrega y los documentos de desarrollo. Inspeccionar
   status, versión de Xcode, SDK y simuladores disponibles. No crear ramas,
   commits ni publicar como efecto de validar.
2. Abrir o compilar los diez storyboards y diez XIB con Interface Builder.
   Resolver primero errores de esquema, clases, outlets y restricciones.
3. Ejecutar la prueba nueva y MainStoryboardTests en un simulador dedicado,
   después ReaderInitialLayoutTests, ReaderNavigationTests,
   ReaderPageLayoutTests, ReaderFlowTests, ReadingToolsTests,
   ReaderFolioTests, ReviewAndAPITests y TabGeometryTests. Mantener las
   aserciones; corregir el código o recurso que falle.
4. Revisar los estados de OCR y Ayuda, consentimiento, teclado, texto grande,
   tema oscuro, selección, voz, gestos y retorno. Comprobar importación y
   Repaso como regresiones sin migrar los módulos de Sebas y Villa.
5. Capturar la app base `0a93584` o `d3a3aba` y el candidato con el mismo
   dispositivo, iOS, datos, tema, tamaño de texto y estado. Usar los fixtures
   existentes y evitar documentos personales. Una copia de solo lectura por
   `git archive` permite construir la referencia sin reemplazar el checkout.
6. Ejecutar el conjunto completo cuando los checks enfocados lo permitan.
   Registrar SHA base y diff, Xcode, SDK, runtime, dispositivo, comandos,
   exit codes, xcresult y PNG. Separar defectos ya presentes de regresiones.

Los comandos del [workflow existente](../.github/workflows/ios.yml) y de
[desarrollo](../docs/development.md#automated-checks) son la referencia. Usar
`CODE_SIGNING_ALLOWED=NO` y los valores vacíos de API y cuenta del workflow
para las pruebas offline. No llamar a proveedores como parte del smoke test.

GitHub Actions solo valida código publicado. Esta entrega no hizo commit,
push ni ejecución remota. Los modos `reader-experience`, `ocr`, `visual` y
`full` siguen disponibles si más adelante se autoriza su publicación y uso.

## Evidencia visual y límites

La captura Main y la integrada contienen texto. La escena integrada sustituye
el contenido del documento solo dentro del fixture de prueba; por ello, no se
usa como comparación equivalente de lectura. XCTest actual reportó 219/219 y
la galería contiene 95 PNG. La captura del lector y su revisión, incluida la
limitación visible de `drawHierarchy`, están descritas en la validación nativa.
Las cifras históricas de `0a93584` y `d3a3aba` siguen siendo referencias de
sus respectivos commits y no sustituyen esta ejecución.
