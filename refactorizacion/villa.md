# Villa · Herramientas del lector

[Plan general](README.md) · [Preparación y entrega](integracion.md)

Tus siete pantallas tienen borradores publicados en el
[paquete de Villa](recuperacion.md#procedencia-y-descarga). Ninguna de esas
escenas está migrada en la base actual. Empieza por las dos escenas de Notas.
Puedes preparar el diseño mientras Cristopher extrae tus clases de los
archivos compartidos.

## Material y primera entrega

Consulta el [mapa de recursos](recuperacion.md#mapa-de-adaptación) y
`Abrir-primero.md` del ZIP. Hay siete XIB de pantalla y
`ReaderTextCell.xib`, compartida entre Buscar y Contenidos. El parche contiene
hunks en ReaderSheets, ReaderBlockViews y PDFSupportControllers.

Prepara Notas.storyboard con las jerarquías del editor y el detalle. Cuando
Cristopher entregue las clases separadas, traslada los hunks al archivo de
cada controlador. Entrega ambos identificadores y callbacks para probar una
nota desde el lector actual. Después continúa con Imagen y PDF.

Conserva el nombre y registro único de ReaderTextCell para ambas tablas,
revisando el propietario de outlets y el identificador de reutilización.
Cristopher conecta las presentaciones desde
[el lector](../Margen/Views/ReaderViewController.swift) y los bloques de imagen.

## Orden de trabajo

El nombre de cada clase es también el Storyboard ID propuesto. Los enlaces apuntan al código de partida.

- [ ] **1. Editor de notas** en `Notas.storyboard` · [`NoteEditorViewController`](../Margen/Views/ReaderSheets.swift)

  Recibir note, mostrarlo en un UITextView y conservar Guardar y Cancelar. Al guardar, devolver el texto mediante onSave una sola vez. Probar una nota larga con teclado y descartar una edición sin cambiar la nota anterior.

- [ ] **2. Detalle de nota** en `Notas.storyboard` · [`ReaderNoteDetailViewController`](../Margen/Views/ReaderSheets.swift)

  Mostrar note y quote por separado. Respetar canLocateQuote al ofrecer volver al texto. Mantener onEdit, onDelete y onJump. Probar una cita que ya no se puede localizar y cancelar la eliminación.

- [ ] **3. Imagen EPUB** en `Visualizadores.storyboard` · [`ImagePreviewViewController`](../Margen/Views/ReaderBlockViews.swift)

  Recibir image. Colocar UIImageView en UIScrollView, mantener proporciones, delegado de zoom y cierre. Ampliar una imagen vertical y otra horizontal y volver al mismo bloque.

- [ ] **4. Página PDF** en `Visualizadores.storyboard` · [`PDFPageImageViewController`](../Margen/Views/PDFSupportControllers.swift)

  Recibir url y pageIndex. Reutilizar el patrón de zoom y conservar el renderizado PDF existente. Abrir una página distinta de la primera y comprobar el índice. El reconocimiento OCR pertenece a Cristopher.

- [ ] **5. Buscar en el libro** en `Busqueda.storyboard` · [`BookSearchViewController`](../Margen/Views/ReaderSheets.swift)

  Recibir documentID, context e initialQuery opcional. Conectar UISearchBar y tabla. Revisar búsqueda inicial, resultados vacíos y teclado. onJump devuelve UUID de párrafo y NSRange. Confirmar que el salto selecciona la coincidencia correcta.

- [ ] **6. Contenidos y marcadores** en `Contenidos.storyboard` · [`ReaderContentsViewController`](../Margen/Views/ReaderSheets.swift)

  Mostrar sections, currentIndex, bookmarks y annotations. Mantener onSelect, onSelectBookmark, onSelectAnnotation y onDeleteAnnotation. Respetar el Bool que confirma la eliminación. Probar listas vacías, salto a marcador y apertura del detalle de nota.

- [ ] **7. Narración** en `Narracion.storyboard` · [`ReaderFolioViewController`](../Margen/Views/ReaderSheets.swift)

  Recibir document y onFollowChange. Conservar la presentación del libro, seguimiento y onClose. Verificar que cambiar el interruptor actualiza el lector y cerrar recupera la lectura. La preparación del audio completo se gestiona en Audio del libro.

## Cómo entregar una pantalla

Para cada escena, indicar a Cristopher el storyboard, ID, parámetros y acciones disponibles. Por ejemplo, para editar una nota, el lector entrega el texto actual, el editor devuelve el texto guardado y el lector persiste el cambio. No crear una segunda escritura desde el botón.

Revisar también [Narración](../MargenTests/ReaderFolioTests.swift) y [navegación del lector](../MargenTests/ReaderNavigationTests.swift).

## Registro de entrega

Siete borradores disponibles, pendientes de adaptación e integración. Añadir una fila por escena o bloqueo.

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
| Editor | Notas | NoteEditorViewController | Conectada desde lector | Estática aprobada, XCTest pendiente | Rama Villa |
| Detalle | Notas | ReaderNoteDetailViewController | Conectada desde lector | Estática aprobada, XCTest pendiente | Rama Villa |
| Imagen | Visualizadores | ImagePreviewViewController | Conectada desde bloque EPUB | Estática aprobada, XCTest pendiente | Rama Villa |
| PDF | Visualizadores | PDFPageImageViewController | Conectada desde lector | Estática aprobada, XCTest pendiente | Rama Villa |
| Buscar | Busqueda | BookSearchViewController | Conectada desde lector | Estática aprobada, XCTest pendiente | Rama Villa |
| Contenidos | Contenidos | ReaderContentsViewController | Conectada desde lector | Estática aprobada, XCTest pendiente | Rama Villa |
| Narración | Narracion | ReaderFolioViewController | Conectada desde lector | Estática aprobada, XCTest pendiente | Rama Villa |

Se añadieron ocho pruebas en VillaStoryboardTests.swift para cargar las escenas
y comprobar sus contratos. Las pruebas existentes siguen conservadas. La revisión
estática se repite con `python scripts/check-villa-storyboards.py`.

Pendientes de aceptación nativa: apertura en Interface Builder, compilación,
XCTest, capturas comparables, teclado, VoiceOver, texto grande y revisión óptica.
No se modificaron Core Data, modelos, servicios REST, proveedores, OCR, AppTheme,
Main.storyboard, Info.plist ni AppDelegate.
