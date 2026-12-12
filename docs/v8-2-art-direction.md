# Reading Companion: Alive

Margen acompaña a quien quiere leer, comprender y recordar. Las portadas, el texto y la posición real llevan el peso editorial. Margi pone un gesto a la situación y las herramientas se apartan cuando empieza la lectura.

## Punto de partida

El [build 68.1](https://github.com/margen-app/margen/actions/runs/48919137240) validó 194 XCTest y 71 pruebas de backend. Su galería de 81 PNG documenta iOS 18.5 con Xcode 16.4. Al comparar sus tomas en claro y oscuro, las superficies ciruela compiten con las cubiertas, la racha y la selección de pestaña. Inicio contiene una ilustración repetida y la acción de regresar al libro queda visualmente separada. Entender y Repaso tienen contenido útil, pero repiten superficies con una jerarquía parecida. El lector ya tenía una cabecera estable y herramientas que dependen de una selección explícita. Esa parte funcional se preserva.

## Composiciones

| Módulo | Dirección elegida | Alternativa que sirve de contraste |
| --- | --- | --- |
| Inicio | Folio asimétrico. Saludo corto junto a Margi fuera de una tarjeta. La cubierta y el punto de regreso comparten una única acción. La semana y el historial conservan espacio propio. | Lectura centrada con figura y portada apiladas. Más tranquila, pero empuja la acción principal y la racha hacia abajo en 320 pt. |
| Biblioteca | Estante editorial con cubiertas de proporción natural, metadatos próximos y menú con área propia. Lectura destacada por contenido, no por tintar todas las filas. | Catálogo lineal. Facilita títulos largos, pero le resta peso a la colección. Se mantiene la adaptación de espacio para texto grande. |
| Lector | Sepia, oscuro, claro y Sistema siguen perteneciendo al documento. La tipografía de lectura y el ancla permanecen intactas. Los ajustes usan muestras de papel con el tamaño elegido y un contorno legible sobre cada muestra. | Una capa de cristal adicional sobre el reproductor o sobre la selección da demasiado protagonismo a los controles. |
| Audio | Grafito y ámbar para el transporte. El audio del libro puede dar espacio a Listening y a la portada. | Un reproductor ancho con ilustración encima del texto. Ocupa el viewport y confunde audio de fragmento con narración. |
| Entender | Una cita con margen editorial y una acción por intención. Pista, Claro y Explícalo tú cambian color, icono y personaje contextual. | Tres personajes simultáneos desplazan el fragmento y los avisos. |
| Repaso | La obra y la sección abren el cuaderno. Indicador y respuesta juntos. Resultado con una expresión amable y regreso a la cita. | Una tarjeta para cada frase o celebración de pantalla completa diluye el feedback. |
| Cuenta y utilidades | Agrupaciones semánticas, tipografía de interfaz y niveles de grafito. Back, acciones y alertas siguen los controles nativos. | Extender Margi a formularios y alertas críticas distrae del propósito. |
| Biblioteca vacía, importación y OCR | Una figura local junto a una acción real. El texto distingue preparación, actividad, error y recuperación. El progreso proviene de la operación. | Ilustración y porcentaje ficticio. No se incorpora. |

Las cuatro hojas de conceptos en [design/v8-2](../design/v8-2/) reúnen las dos alternativas de Inicio y Biblioteca, ambas apariencias, Lector, narración, Entender, Mi repaso, resultados, Biblioteca vacía y navegación. Los conceptos usan recursos propios o cubiertas que ya pertenecen al catálogo de la app. Son exploración, no capturas de UIKit. El diseño local conserva Plus Jakarta Sans para interfaz y la tipografía configurada para leer. La serif de cubierta en el concepto es una exploración editorial, no una orden de cambiar la fuente de la UI.

## Portadas

`CompanionDocumentArtworkView` ya diferencia la cubierta tipográfica y la imagen, y consulta una caché compartida por archivo local para EPUB y PDF. Biblioteca, Inicio y las hojas pueden fotografiarse antes o después de completar esa carga. Hay diferencias de tiempo y definición de fixture entre las tomas 68.1 de Don Quijote. Las capturas por sí solas no demuestran que la extracción o la caché pierdan una cubierta. Se conserva el cargador y se verificará un mismo documento ya importado después de estabilizar las tres vistas. La cubierta provisional muestra título real, formato e identidad de Margen.

La comparación local empareja la galería 68.1 con *conceptos* V8.2. Reemplazar la segunda columna por los PNG del nuevo SHA después de ejecutar Visual y Full. Cualquier comprobación de composición que dependa de texto grande, insets o material se cierra solo con evidencia nativa.
