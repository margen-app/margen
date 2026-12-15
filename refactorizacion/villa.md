# Villa · Herramientas del lector

[Plan general](README.md) · [Preparación y entrega](integracion.md)

Las siete escenas de Villa están implementadas y conectadas desde el lector en
`codex/villa-storyboards`, PR #25. Se reutilizaron los borradores publicados.
La integración mantiene los inicializadores anteriores y usa creadores tipados
para las nuevas entradas Storyboard. La aceptación visual y los resultados de
cada ejecución se registran por separado.

## Material y primera entrega

Consulta el [mapa de recursos](recuperacion.md#mapa-de-adaptación) y
`Abrir-primero.md` del ZIP. Hay siete XIB de pantalla y
`ReaderTextCell.xib`, compartida entre Buscar y Contenidos. El parche contiene
hunks en ReaderSheets, ReaderBlockViews y PDFSupportControllers.

Prepara Notas.storyboard con las jerarquías del editor y el detalle. Los controladores ya se extrajeron en la rama Villa con autorización de su titular. Cristopher debe revisar los cambios compartidos antes de fusionar. Entrega ambos identificadores y callbacks para probar una
nota desde el lector actual. Después continúa con Imagen y PDF.

Conserva el nombre y registro único de ReaderTextCell para ambas tablas,
revisando el propietario de outlets y el identificador de reutilización.
Cristopher conecta las presentaciones desde
[el lector](../Margen/Views/ReaderViewController.swift) y los bloques de imagen.

## Orden de trabajo

El nombre de cada clase es también el Storyboard ID propuesto. Los enlaces apuntan al código de partida.

- [x] **1. Editor de notas** en `Notas.storyboard` · [`NoteEditorViewController`](../Margen/Views/NoteEditorViewController.swift)

  Recibir note, mostrarlo en un UITextView y conservar Guardar y Cancelar. Al guardar, devolver el texto mediante onSave una sola vez. Probar una nota larga con teclado y descartar una edición sin cambiar la nota anterior.

- [x] **2. Detalle de nota** en `Notas.storyboard` · [`ReaderNoteDetailViewController`](../Margen/Views/ReaderNoteDetailViewController.swift)

  Mostrar note y quote por separado. Respetar canLocateQuote al ofrecer volver al texto. Mantener onEdit, onDelete y onJump. Probar una cita que ya no se puede localizar y cancelar la eliminación.

- [x] **3. Imagen EPUB** en `Visualizadores.storyboard` · [`ImagePreviewViewController`](../Margen/Views/ImagePreviewViewController.swift)

  Recibir image. Colocar UIImageView en UIScrollView, mantener proporciones, delegado de zoom y cierre. Ampliar una imagen vertical y otra horizontal y volver al mismo bloque.

- [x] **4. Página PDF** en `Visualizadores.storyboard` · [`PDFPageImageViewController`](../Margen/Views/PDFPageImageViewController.swift)

  Recibir url y pageIndex. Reutilizar el patrón de zoom y conservar el renderizado PDF existente. Abrir una página distinta de la primera y comprobar el índice. El reconocimiento OCR pertenece a Cristopher.

- [x] **5. Buscar en el libro** en `Busqueda.storyboard` · [`BookSearchViewController`](../Margen/Views/BookSearchViewController.swift)

  Recibir documentID, context e initialQuery opcional. Conectar UISearchBar y tabla. Revisar búsqueda inicial, resultados vacíos y teclado. onJump devuelve UUID de párrafo y NSRange. Confirmar que el salto selecciona la coincidencia correcta.

- [x] **6. Contenidos y marcadores** en `Contenidos.storyboard` · [`ReaderContentsViewController`](../Margen/Views/ReaderContentsViewController.swift)

  Mostrar sections, currentIndex, bookmarks y annotations. Mantener onSelect, onSelectBookmark, onSelectAnnotation y onDeleteAnnotation. Respetar el Bool que confirma la eliminación. Probar listas vacías, salto a marcador y apertura del detalle de nota.

- [x] **7. Narración** en `Narracion.storyboard` · [`ReaderFolioViewController`](../Margen/Views/ReaderFolioViewController.swift)

  Recibir document y onFollowChange. Conservar la presentación del libro, seguimiento y onClose. Verificar que cambiar el interruptor actualiza el lector y cerrar recupera la lectura. La preparación del audio completo se gestiona en Audio del libro.

## Cómo entregar una pantalla

Para cada escena, indicar a Cristopher el storyboard, ID, parámetros y acciones disponibles. Por ejemplo, para editar una nota, el lector entrega el texto actual, el editor devuelve el texto guardado y el lector persiste el cambio. No crear una segunda escritura desde el botón.

Revisar también [Narración](../MargenTests/ReaderFolioTests.swift) y [navegación del lector](../MargenTests/ReaderNavigationTests.swift).

## Registro de entrega

Siete implementaciones conectadas en la rama Villa. Las casillas señalan implementación de la escena. La validación nativa y la aceptación visual se documentan en la tabla de integración.

| Escena | Revisión Git y entorno | Recorrido | Resultado y evidencia |
| --- | --- | --- | --- |


## Integración en codex/villa-storyboards

El 15 de diciembre, Villa autorizó completar la integración en su rama y
publicarla como PR en borrador para validación en GitHub Actions. La base es
`d3a3abad93c93ed1e93a2505f9d9fe3aa6144385`.

Se extrajeron únicamente sus siete clases de ReaderSheets.swift,
ReaderBlockViews.swift y PDFSupportControllers.swift. Las clases ajenas
permanecen en sus archivos. Se registraron los recursos en Xcode y el lector
utiliza creadores `fromStoryboard` con dependencias explícitas. Se conservan
los inicializadores anteriores mediante XIB para las pruebas y rutas previas.

| Pantalla | Storyboard | Controlador | Implementación | Validación | Commit |
| --- | --- | --- | --- | --- | --- |
| Editor | Notas | NoteEditorViewController | Conectada desde lector | Contratos nativos aprobados, manual pendiente | 1eb65e7 |
| Detalle | Notas | ReaderNoteDetailViewController | Conectada desde lector | Contratos nativos aprobados, manual pendiente | 1eb65e7 |
| Imagen | Visualizadores | ImagePreviewViewController | Conectada desde bloque EPUB | Contratos nativos aprobados, manual pendiente | 1eb65e7 |
| PDF | Visualizadores | PDFPageImageViewController | Conectada desde lector | Contratos nativos aprobados, manual pendiente | 1eb65e7 |
| Buscar | Busqueda | BookSearchViewController | Conectada desde lector | Contratos nativos aprobados, manual pendiente | 1eb65e7 |
| Contenidos | Contenidos | ReaderContentsViewController | Conectada desde lector | Contratos nativos aprobados, manual pendiente | 1eb65e7 |
| Narración | Narracion | ReaderFolioViewController | Conectada desde lector | Contratos nativos aprobados, manual pendiente | 1eb65e7 |

Se añadieron nueve pruebas en VillaStoryboardTests.swift para cargar las escenas
y comprobar sus contratos. Pasaron 9/9 pruebas de Villa y 36/36 de la selección nativa en iOS 26.5. Véase [la evidencia](villa-validacion.md). Las pruebas existentes siguen conservadas. La revisión
estática se repite con `python scripts/check-villa-storyboards.py`.

Pendientes de aceptación nativa: apertura en Interface Builder, compilación,
XCTest, capturas comparables, teclado, VoiceOver, texto grande y revisión óptica.
No se modificaron Core Data, modelos, servicios REST, proveedores, OCR, AppTheme,
Main.storyboard, Info.plist ni AppDelegate.
