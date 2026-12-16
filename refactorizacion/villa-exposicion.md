# Cómo explicar el módulo de Villa

## Apertura

«Me encargué de siete herramientas del lector. Partimos de una aplicación existente y de borradores del equipo. Mi trabajo consiste en trasladar la estructura visual a Storyboard y mantener los datos y las acciones de los controladores.»

## Qué hace cada archivo

«Notas.storyboard tiene dos escenas. Una permite editar el texto y otra muestra la nota con su cita. Visualizadores.storyboard presenta una imagen del EPUB o una página del PDF. Busqueda.storyboard contiene la barra de búsqueda y la tabla. Contenidos.storyboard presenta índice, marcadores y notas. Narracion.storyboard muestra el Folio con el estado de reproducción.»

## IBOutlet e IBAction

«Un IBOutlet conecta una propiedad Swift con una vista creada en Interface Builder. Por ejemplo, textView permite leer el texto que escribió el usuario. Un IBAction conecta un evento con un método. Guardar llama a saveNote. La vista comunica el texto al lector mediante onSave y el lector se encarga de guardarlo.»

## Por qué no guardo de nuevo en Core Data

«El lector ya es responsable de persistir la nota. Si el editor guardara también, habría dos escrituras para una acción. Mi controlador devuelve el texto una vez y conserva el flujo existente.»

## Cómo recibe datos una escena

«El Storyboard sabe cómo construir los controles, pero necesita que le entreguemos la nota, el documento o la página. fromStoryboard usa un creador con coder para recibir esas dependencias antes de cargar la vista. Después, los outlets permiten mostrar esos datos.»

## Tabla y celdas

«En Buscar y Contenidos, UITableViewDataSource indica cuántas filas hay y qué mostrar en cada celda. UITableViewDelegate responde a la selección. Buscar conserva el identificador UUID del párrafo y el NSRange de la coincidencia. Así el lector vuelve al lugar correcto.»

## Auto Layout y teclado

«Las restricciones relacionan tamaños y posiciones con la zona segura. En el editor, el borde inferior del texto sigue keyboardLayoutGuide. Esto permite desplazarse y escribir cuando aparece el teclado. Los controles de navegación conservan Guardar y Cancelar.»

## Narración

«Folio utiliza el reproductor existente. Recibe su estado y devuelve las acciones al lector. Cambiar el interruptor de seguimiento llama a onFollowChange. Preparar el audio de todo el libro pertenece a otro módulo.»

## Estado que puedo acreditar

«La integración se preparó desde Windows y se valida en los Macs de GitHub Actions. Las pruebas cargan las escenas reales y comprueban sus conexiones, callbacks y estados. También se capturan las vistas originales y las migradas con el mismo tamaño y apariencia. Los resultados concretos están en villa-validacion.md; el simulador no acredita una prueba física con VoiceOver.»

La [guía de estudio](villa-estudio.md) amplía esta explicación con las siete
clases, ejemplos de IBOutlet e IBAction y preguntas probables del profesor.
