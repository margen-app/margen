# Arquitectura del lector en V8

## Identidades y presentación

La posición persistente sigue perteneciendo al párrafo original. Índice, notas, resaltados, marcadores, citas y Repaso mantienen las identidades existentes. Cada bloque lógico tiene un ID derivado del párrafo y un rango UTF-16 en su texto. Una página puede dibujar una porción de ese bloque. La porción conserva el ID y un rango más estrecho. Cambiar ancho, tipografía o modo puede cambiar la página renderizada, mientras que la sesión conserva el offset cuando dispone de una porción activa. Al volver a abrir el libro se usa el ancla persistente existente.

El compositor usa métricas UIKit y conserva el orden y los caracteres. Prefiere conservar encabezados y figuras completos cuando caben en una página nueva. Para un cuerpo largo aprovecha las líneas útiles y divide en un límite de carácter compuesto, priorizando los cortes próximos a una palabra. La selección, anotaciones y audio se proyectan al rango dibujado. El paginador monta texto hasta dos páginas a cada lado. Al mostrar el reproductor, la página conserva su composición si el ancho y Safe Area se mantienen, y puede desplazarse verticalmente en el espacio disponible.

En Curl, UIKit aplica una transición entre imágenes de la página saliente y la entrante, sobre el color opaco del papel. El gesto y la animación se tratan como una operación: se rechaza un segundo giro en marcha, se descartan transiciones al recomponer y el cursor se actualiza al completar el giro. Slide sigue usando el desplazamiento de UIKit. Reducir movimiento aplica el cambio directo. Falta verificar la dirección, la adaptación al girar y el comportamiento con VoiceOver en dispositivo.

Un `UIPageViewController` con `.pageCurl` aportaría arrastre interactivo y cancelación de hoja nativa. Su data source y ciclo de vida tendrían que coordinarse con la ventana de documento, el cambio de altura del reproductor, el rango seleccionado y la guía. V8 conserva esos contratos y usa Curl discreto por gesto o zona táctil. Cualquier sustitución debe comparar las tres transiciones, los inicios/finales y la estabilidad del ancla en el mismo dispositivo. [UIPageViewController](https://developer.apple.com/documentation/uikit/uipageviewcontroller)

## Qué se conserva del EPUB

Margen usa Readium Swift Toolkit 3.11.1 con ReadiumShared y ReadiumStreamer fijados en el proyecto. El importador consume la secuencia de lectura y los locators del contenido para generar párrafos persistentes. La extracción de texto de esa versión presenta elementos con rol de cuerpo, y un selector `#id` puede ocultar que el elemento de origen es un `h1–h6` o un `blockquote`. También corta en saltos `br`. El lector no reproduce las CSS del EPUB, sus páginas fijas ni todos los pies, separadores y listas con estilo editorial.

V8 recupera etiquetas XHTML de encabezados, citas y notas usando metadatos del capítulo y los selectores existentes. Se acota la lectura de metadatos a recursos de longitud conocida de hasta 1 MiB. La ruta previa sigue disponible cuando la información es insuficiente. La recuperación del rol no agrega registros, cambia sus posiciones ni modifica su texto. El archivo local de *Don Quijote* tiene 141 encabezados con IDs en 36 recursos XHTML válidos. La prueba de importación cubre ese EPUB y se añadió un caso aislado con etiquetas, IDs opacos y falsos positivos por clase CSS.

El documento *Ideas* y las capturas del mismo archivo en ambos lectores no aparecieron en los materiales inspeccionados. Fuente, versión, empaquetado, CSS, saltos explícitos y presentación en Apple Books siguen pendientes de contrastar sobre esa edición autorizada. Conservamos los saltos y secciones disponibles en el pipeline y evitamos introducir páginas por palabras del texto. [Readium Swift](https://readium.org/swift-toolkit/) · [Código fijado](https://github.com/readium/swift-toolkit/tree/3.11.1)

| Opción | Beneficio | Coste y puerta de decisión |
| --- | --- | --- |
| A. Mejorar extracción y paginador de Margen | Recupera roles y continuidad con la base ya importada. Es la vía implementada. | La fidelidad CSS y el formato fijo siguen limitados. Medir Ideas, Don Quijote, PDF y TXT en dispositivos. |
| B. Usar el navegador EPUB de Readium para composición | Permite evaluar formato fijo, CSS y localizadores de origen en el documento renderizado. | Requiere un mapeo verificable locator ⇄ ID de párrafo/rango y acciones de notas, búsqueda y cita. Un experimento puede convivir con el render actual sin cambiar los datos. |
| C. Migrar el lector visual progresivamente | Permitiría un render especializado por formato sobre anclas comunes. | Solo se justifica si B demuestra que recupera la composición necesaria con rendimiento suficiente. Añadir versión de mapeo y migración idempotente, probar lectura de registros previos y conservar una ruta reversible. |

V8 mantiene los Storyboards y el esquema de Core Data. El único ajuste de persistencia funcional es el borrado confirmado en una cola privada y la edición explícita de notas ya soportadas por el modelo.
