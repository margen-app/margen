# V8.3 · Fundamentos y componentes

> Especificación histórica del prototipo. La tabla conserva los colores y mediciones de esa maqueta. Los tokens de producción se resuelven en [AppTheme.swift](../Margen/App/AppTheme.swift). [Dirección aprobada V8.3.2](v8-3-2-art-direction.md) · [Estado y validación del candidato UIKit](v8-3-native-implementation.md#estado-del-candidato)

La maqueta editable como fuente local usa roles semánticos de color y una escala común de texto e interacción. Los estados de apoyo, las dos apariencias y la biblioteca de controles se pueden recorrer desde el selector del prototipo. El color del papel se selecciona por separado en Temas y ajustes. UIKit seguirá siendo la referencia cuando se autorice la integración.

| Rol | Claro | Oscuro | Uso |
| --- | --- | --- | --- |
| Lienzo | `#FFFBF3` | `#000000` | Fondo principal. |
| Texto / secundario | `#24201F` / `#63574E` | `#F5F3EF` / `#B5B2AE` | Títulos, etiquetas y metadatos. |
| Terciario | `#74675C` | `#A39E99` | Detalles secundarios, sujeto a fondo y tamaño. |
| Superficie / elevada / control | `#F2EADF` / `#F8EFE3` / `#E9DED0` | `#1C1C1E` / `#29292B` / `#343436` | Transiciones de profundidad, agrupación, campos y transporte. |
| Divisor / contorno | `#D8C9B9` / `#827061` | `#3A3837` / `#878280` | Regla editorial frente a límite interactivo. |
| Ámbar | `#EFB160` | `#F6BD68` | Acción primaria y reproducción. Color de texto asociado, `#352312` o `#38240F`. |
| Comprensión | `#E9DBF2` | `#302638` | Fondo lavanda y texto explícito de ayuda o selección. |
| Progreso | `#607046` | `#A8B38B` | Actividad y seguimiento con etiqueta y forma. |
| Error | `#963C38` | `#FFA5A2` | Texto, contorno y acción de recuperación. |
| Material | Crema aproximado con borde | Grafito aproximado con borde | Vista de prototipo. La óptica se valida con UIKit en iOS 26. |

La serif de presentación complementa Plus Jakarta Sans en titulares, episodios y fichas de libro. Las preferencias del texto de lectura conservan Serif/Sans, tamaño, márgenes, espaciado y modos. Padding de 22 pt en capítulos de pantalla, 15–16 pt para anchos estrechos, separaciones internas de 5–16 pt y 44 pt mínimos para controles. Una regla fina separa contenido que comparte contexto. Una superficie se reserva para agrupar acciones que viajan juntas, como un consentimiento, el transporte o una respuesta. El vacío usa espacio abierto, con título, ayuda y acción. La selección intercala color, texto y estado accesible.

| Componente | Variantes exploradas |
| --- | --- |
| Pestañas | Tres destinos, seleccionado/no seleccionado, claro/oscuro, barra opaca y contraste alto. |
| Acciones | Primaria, contextual lavanda, secundaria, icono con etiqueta accesible, deshabilitada y confirmación. |
| Consentimiento | Interruptor, rótulo completo, solicitud habilitada solo tras afirmación. Reflujo a 320 pt y texto de accesibilidad. |
| Lector y audio | Barra tranquila, estado explícito de selección, compacta y expansión en dos direcciones, reproducción/pausa/carga/error. |
| Documento | EPUB con portada, PDF original sin tratamiento cromático y cubiertas tipográficas de muestra. |
| Aprendizaje | Cita, respuesta generada, campo de explicación, respuestas sin seleccionar y seleccionadas, resultado e historial. |
| Estado | Vacío, error y recuperación, preparación no cuantificada, OCR inicial/en progreso/resultado. |

### Contraste calculado en las superficies de la maqueta

Cálculo sRGB sobre los pares opacos usados en el prototipo. El criterio WCAG para texto de tamaño normal es 4,5:1.

| Par | Claro | Oscuro |
| --- | --- | --- |
| Texto principal sobre lienzo | 15,63:1 | 18,95:1 |
| Texto secundario sobre superficie | 5,86:1 | 8,06:1 |
| Texto de acción sobre ámbar | 7,95:1 | 8,69:1 |
| Texto de comprensión sobre lavanda | 8,27:1 | 9,50:1 |
| Texto terciario sobre control | 4,12:1 | 4,68:1 |

Para texto pequeño sobre un control claro se emplea el secundario. El texto terciario no alcanza el umbral en esa combinación. La barra de vidrio y los fondos variables se comprobarán con el contenido desplazándose por debajo y con Reduce Transparency en UIKit. [WCAG 2.2 · Contraste mínimo](https://www.w3.org/TR/WCAG22/#contrast-minimum)

Alturas táctiles, contrastes sobre el fondo real y tipografía adaptativa quedan como pasos de aceptación. [Iconografía](v8-3-iconography.md) · [Accesibilidad y UIKit](v8-3-native-handoff.md)
