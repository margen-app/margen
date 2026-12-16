# Villa · Herramientas del lector

[Plan general](README.md) · [Preparación y entrega](integracion.md)

Tus siete pantallas tienen borradores publicados en el
[paquete de Villa](recuperacion.md#procedencia-y-descarga). Ninguna de esas
escenas está migrada en la base actual. Empieza por las dos escenas de Notas.
La [preparación local de Cristopher](plan-cristopher.md#entrega-0-separación-realizada)
ya separa tus clases y registra las fuentes. La compilación nativa sigue
pendiente; adapta los hunks en los archivos nuevos.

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

- [ ] **1. Editor de notas** en `Notas.storyboard` · [`NoteEditorViewController`](../Margen/Views/NoteEditorViewController.swift)

  Recibir note, mostrarlo en un UITextView y conservar Guardar y Cancelar. Al guardar, devolver el texto mediante onSave una sola vez. Probar una nota larga con teclado y descartar una edición sin cambiar la nota anterior.

- [ ] **2. Detalle de nota** en `Notas.storyboard` · [`ReaderNoteDetailViewController`](../Margen/Views/ReaderNoteDetailViewController.swift)

  Mostrar note y quote por separado. Respetar canLocateQuote al ofrecer volver al texto. Mantener onEdit, onDelete y onJump. Probar una cita que ya no se puede localizar y cancelar la eliminación.

- [ ] **3. Imagen EPUB** en `Visualizadores.storyboard` · [`ImagePreviewViewController`](../Margen/Views/ImagePreviewViewController.swift)

  Recibir image. Colocar UIImageView en UIScrollView, mantener proporciones, delegado de zoom y cierre. Ampliar una imagen vertical y otra horizontal y volver al mismo bloque.

- [ ] **4. Página PDF** en `Visualizadores.storyboard` · [`PDFPageImageViewController`](../Margen/Views/PDFPageImageViewController.swift)

  Recibir url y pageIndex. Reutilizar el patrón de zoom y conservar el renderizado PDF existente. Abrir una página distinta de la primera y comprobar el índice. El reconocimiento OCR pertenece a Cristopher.

- [ ] **5. Buscar en el libro** en `Busqueda.storyboard` · [`BookSearchViewController`](../Margen/Views/BookSearchViewController.swift)

  Recibir documentID, context e initialQuery opcional. Conectar UISearchBar y tabla. Revisar búsqueda inicial, resultados vacíos y teclado. onJump devuelve UUID de párrafo y NSRange. Confirmar que el salto selecciona la coincidencia correcta.

- [ ] **6. Contenidos y marcadores** en `Contenidos.storyboard` · [`ReaderContentsViewController`](../Margen/Views/ReaderContentsViewController.swift)

  Mostrar sections, currentIndex, bookmarks y annotations. Mantener onSelect, onSelectBookmark, onSelectAnnotation y onDeleteAnnotation. Respetar el Bool que confirma la eliminación. Probar listas vacías, salto a marcador y apertura del detalle de nota.

- [ ] **7. Narración** en `Narracion.storyboard` · [`ReaderFolioViewController`](../Margen/Views/ReaderFolioViewController.swift)

  Recibir document y onFollowChange. Conservar la presentación del libro, seguimiento y onClose. Verificar que cambiar el interruptor actualiza el lector y cerrar recupera la lectura. La preparación del audio completo se gestiona en Audio del libro.

## Cómo entregar una pantalla

Para cada escena, indicar a Cristopher el storyboard, ID, parámetros y acciones disponibles. Por ejemplo, para editar una nota, el lector entrega el texto actual, el editor devuelve el texto guardado y el lector persiste el cambio. No crear una segunda escritura desde el botón.

Revisar también [Narración](../MargenTests/ReaderFolioTests.swift) y [navegación del lector](../MargenTests/ReaderNavigationTests.swift).

## Registro de entrega

Siete borradores disponibles, pendientes de adaptación e integración. Añadir una fila por escena o bloqueo.

| Escena | Revisión Git y entorno | Recorrido | Resultado y evidencia |
| --- | --- | --- | --- |
