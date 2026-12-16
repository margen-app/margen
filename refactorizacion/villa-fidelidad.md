# Fidelidad de las siete vistas de Villa

## Referencia y alcance

La referencia es la implementación UIKit de `d3a3aba`. Los tres archivos de
origen (ReaderSheets.swift, ReaderBlockViews.swift y
PDFSupportControllers.swift) no presentan diferencias entre el candidato
aprobado `1ee8795` y esa base. Se comprobó con `git diff` sobre esos archivos.

Las siete clases migradas son UIViewController de UIKit; utilizan las mismas
tablas, campos, delegados, estilos y contratos de la aplicación. Storyboard
describe la estructura de UIKit y no implica utilizar SwiftUI.

## Correcciones de la revisión

| Hallazgo | Corrección | Alcance |
| --- | --- | --- |
| Narración mostraba Cerrar en lugar del chevron original | Restaurado chevron.left y su etiqueta accesible | Narracion.storyboard, XIB y controlador |
| Búsqueda heredaba disclosureIndicator de la celda compartida | Se establece accessoryType = .none, como en UIKit | BookSearchViewController |
| Se había añadido un botón sobre la imagen | Restaurado cierre por toque; gesto conectado desde IB | Visualizadores y XIB de imagen |
| Búsqueda añadía Cerrar a la navegación original | Se conserva la hoja descartable original | Busqueda y su controlador |
| Previsualizaciones con fuentes del sistema y colores fijos | Jakarta y colores nombrados existentes | Recursos del módulo; AppTheme sin cambios |
| Capturas comparativas iniciales vacías | Ventanas asociadas a una UIWindowScene y comprobación del montaje | Solo XCTest |
| Prueba comparativa consultaba por KVC una propiedad Swift privada de la referencia | Inspección de la jerarquía UIKit para esperar al PDF | Solo XCTest |
| El visor original dejaba indefinido el tamaño de su contentLayoutGuide y recortaba la imagen | Se define el tamaño del contenido respecto al viewport; se prueba ajuste y zoom | Corrección geométrica explícita en Visualizadores y su XIB |
| El título y el título del seguimiento en Folio heredaban un color de previsualización distinto de UILabel | Se conserva UIColor.label como en UIKit original | Controlador y previsualización de Narración |

Las capturas negras de la primera tentativa no acreditan fidelidad visual y no
se utilizan como comparativas aprobadas.

La corrección del recorte de imagen es una diferencia intencional respecto al
defecto de la referencia. Se mantiene la misma imagen, fondo negro, modo
aspectFit, ampliación y cierre con un toque; no se oculta ese cambio en las
mediciones ni se altera la clase de referencia para aparentar igualdad.

## Reconciliación con el equipo

El 16 de diciembre se incorporó `a43f007`, que fusiona las entregas publicadas
de Cristopher y Sebas. Se conservan su arranque, lector, audio, OCR, ajustes,
ayuda, importación y Repaso. Los controladores de Villa utilizan la separación
real ya publicada; no se repite la extracción sobre los archivos compartidos.

Los conflictos add/add de las siete clases se resuelven conservando sus
escenas conectadas y creadores tipados. Los archivos compartidos se toman de
main y solo se cambian las seis construcciones de destinos del lector y la
del visor de imagen. project.pbxproj conserva las entradas del equipo y suma
los recursos de Villa que faltaban, una vez cada uno.

## Método de comparación

VillaStoryboardTests contiene copias de las siete clases originales en el
target de pruebas, con nombres VillaReference. Se conservan sus jerarquías y
comportamiento originales; no se incluyen como segunda implementación en el
target de la aplicación.

La comparación utiliza el mismo texto, imagen, documento Core Data y PDF de
dos páginas. Captura cada pareja a 320 y 402 puntos, en claro y oscuro. La
referencia está a la izquierda y el Storyboard a la derecha. Registra el error
medio de los canales de color y los marcos de controles con identificador o
rol equivalente. Las métricas son diagnóstico: deben examinarse también las
imágenes.

El PDF espera a que se renderice. Una prueba adicional comprueba que se
obtiene la segunda página azul y no la primera roja, además de las
proporciones. Otra prueba monta un detalle extenso con texto de accesibilidad
y comprueba que se puede desplazar verticalmente sin desbordamiento horizontal.

## Reproducción

En el workflow Margen CI de la rama `codex/villa-storyboards`:

1. Elegir `villa` y `default` para las pruebas del módulo en iOS 18.5.
2. Elegir `full` e `ios26` para la regresión completa y galería de la aplicación.
3. Descargar el artefacto `Margen-Villa-Comparacion-<SHA>`.
4. Consultar `manifest.json`, el JSON de mediciones y los PNG cuyo nombre
   humano empieza por `villa-`. BUILD-INFO.json identifica la compilación.

En la entrega local se proporcionan nombres legibles y comparacion.html.
Los resultados concretos y la revisión de capturas se registran en
[villa-validacion.md](villa-validacion.md).

## Límites de la evidencia

Compilar Storyboards con ibtool y cargarlos en XCTest verifica recursos y
conexiones; no acredita una sesión de edición en la interfaz gráfica de Xcode.
Las propiedades de accesibilidad y la geometría no equivalen a recorrer las
pantallas con VoiceOver en un dispositivo físico. Los fixtures comparativos
no cubren todos los documentos posibles ni sustituyen el vídeo entregado.

No se han cambiado Core Data, servicios, backend, OCR, proveedores de voz,
AppTheme, Main.storyboard, Info.plist o AppDelegate en este módulo. Las rutas
del lector cambian únicamente la construcción por fromStoryboard.
