# Villa: explicación de las siete vistas

## UIKit y Storyboard

UIKit es el framework que proporciona UIViewController, UILabel, UIButton,
UITextView, UITableView, UIScrollView y UINavigationController. Storyboard es
un archivo editable de Interface Builder que describe esos mismos objetos.
No son alternativas: estas siete vistas usan UIKit **y** Storyboard.
No utilizan SwiftUI ni UIHostingController.

Antes, viewDidLoad creaba gran parte de los objetos y sus restricciones con
Swift. Ahora las estructuras estáticas están en cinco Storyboards y sus
conexiones. Swift conserva datos, acciones, estados y componentes dinámicos
compartidos, como el reproductor existente.

## Mapa que debes saber explicar

| Vista | Archivo visual | Clase | Entrada | Salida |
| --- | --- | --- | --- | --- |
| Editor | Notas.storyboard | NoteEditorViewController | Texto de la nota | onSave(String), una sola vez |
| Detalle | Notas.storyboard | ReaderNoteDetailViewController | Nota, cita, canLocateQuote | onEdit, onDelete, onJump |
| Imagen | Visualizadores.storyboard | ImagePreviewViewController | UIImage del documento | Cierre con un toque o acción accesible |
| PDF | Visualizadores.storyboard | PDFPageImageViewController | URL y pageIndex | Página renderizada, zoom y cierre |
| Buscar | Busqueda.storyboard | BookSearchViewController | documentID, contexto Core Data, consulta inicial | UUID y NSRange de la coincidencia |
| Contenidos | Contenidos.storyboard | ReaderContentsViewController | Secciones, posición, marcadores y notas | Selección y confirmación Bool de eliminación |
| Narración | Narracion.storyboard | ReaderFolioViewController | Documento y estado del reproductor | onFollowChange y onClose |

## Tres conceptos con ejemplos reales

**IBOutlet:** una propiedad que referencia un objeto creado por el Storyboard.
En el editor, textView permite mostrar la nota y leer la edición. No crea otro
UITextView encima del que ya existe.

**IBAction:** un método conectado a una acción del usuario. Guardar ejecuta
saveNote; comprueba que el texto no esté vacío, evita una segunda devolución,
cierra el editor y entrega el texto al lector mediante onSave. El lector
conserva la responsabilidad de persistirlo. Cancelar no llama a onSave.

**Auto Layout:** las restricciones expresan relaciones entre controles,
márgenes y área segura. En el editor y la búsqueda, keyboardLayoutGuide
adapta el borde inferior cuando aparece el teclado. El detalle utiliza una
pila vertical dentro de UIScrollView para las notas extensas.

## Cómo recibe datos una escena

La llamada fromStoryboard usa UIStoryboard e
instantiateViewController(identifier:creator:). El creator entrega el coder y
las dependencias al inicializador específico. Ese inicializador llama a
super.init(coder:). Después se cargan los outlets y se configura el contenido.

No se debe abrir estas escenas con un segue automático sin proporcionar sus
dependencias. El init(coder:) sin datos devuelve nil. Los inicializadores
anteriores conservan XIB de compatibilidad porque otras rutas y pruebas
todavía pueden utilizarlos.

## Tablas, búsqueda y posición lectora

UITableViewDataSource proporciona las filas y configura las celdas
reutilizables ReaderTextCell. UITableViewDelegate responde a la selección.
La búsqueda consulta los párrafos del documento en Core Data, excluye los
bloques de imagen y limita el resultado a 80 filas. No utiliza respuestas
simuladas. NSRange describe la coincidencia con índices UTF-16; el UUID
identifica su párrafo.

Contenidos distingue sección actual, marcadores y anotaciones. Un marcador
conserva también el índice del bloque. La eliminación por deslizamiento no
se completa hasta que onDeleteAnnotation devuelve true. No se añadió una
segunda persistencia ni se cambió cómo el lector guarda su posición.

## PDF y Narración

PDF usa PDFKit para obtener la página solicitada. El renderizado se realiza
fuera del hilo principal y la actualización visual vuelve al principal.
UIScrollViewDelegate permite ampliar la imagen sin cambiar sus proporciones.
Si la página no existe, se conserva el estado de recuperación existente.

Narración corresponde al Folio expandido. Reutiliza ReaderPlayerBarView,
Margi y el arte del documento. No sustituye el reproductor por botones
decorativos ni cambia voces o servicios. Seguir la narración comunica un
Bool al lector; cerrar devuelve al mismo recorrido.

## Qué mostrar al profesor

1. Abrir Notas.storyboard: seleccionar el UITextView, sus restricciones y las
   conexiones con NoteEditorViewController.
2. Abrir saveNote y señalar el guard didSave, la devolución mediante onSave
   y la ausencia de una escritura Core Data en el editor.
3. Abrir Busqueda.storyboard y sus delegado/dataSource; mostrar search(for:)
   y el retorno de paragraphID y matchRange.
4. Abrir Visualizadores.storyboard: mostrar las dos escenas y explicar que
   una recibe UIImage y otra una URL y un número de página.
5. Abrir Contenidos y Narracion: explicar callbacks, selección y reutilización
   de componentes. Presentar la evidencia de pruebas con su SHA y entorno.

## Preguntas probables

- **¿Por qué no guardas desde el editor?** El lector ya persiste la nota;
  duplicar esa responsabilidad podría generar dos escrituras.
- **¿Storyboard reemplaza UIKit?** No. Describe visualmente sus objetos.
- **¿Por qué hay dos escenas en Notas?** Editar y consultar tienen controles
  y entradas distintas, pero pertenecen al mismo flujo.
- **¿Por qué permanecen algunos objetos creados en Swift?** Son estados
  dinámicos y componentes compartidos existentes. Las estructuras estáticas
  de estas escenas están en Interface Builder.
- **¿Todo está probado en un iPhone físico?** No. La evidencia automatizada
  procede del simulador de GitHub Actions; las comprobaciones físicas deben
  identificarse por separado.

No memorices cifras de una ejecución vieja: consulta villa-validacion.md para
los resultados y limitaciones de la revisión que vas a entregar.
