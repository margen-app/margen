# V8.3 · Sistema de Margi

> Exploración histórica de identidad y escala. La versión nativa usa el rostro compacto aprobado en cabecera y mantiene Reading tanto al abrir la app como en Inicio. [Dirección aprobada V8.3.2](v8-3-2-art-direction.md) · [Estado y validación del candidato UIKit](v8-3-native-implementation.md#estado-del-candidato)

La identidad pertenece a la hoja crema de esquinas suaves, doblez superior derecho, marcador naranja, rasgos ciruela, mejillas rosadas, pies lavanda, libro morado y acabado volumétrico. La representación funcional de la cabecera mantiene el doblez, el marcador y la expresión. La pose original y las trece variantes siguen en su catálogo de producción.

## Tratamientos

| Tratamiento | Diseño y tamaño de evaluación |
| --- | --- |
| Completo | `MargiPresentation` con volumen y libro abierto. Para bienvenida, apertura y escenas donde gesto y postura se lean a 140–215 pt. Restituye la pose de Inicio que usaba `Companion.margi()` en V8.1. |
| Cabecera compacta | Estudio rasterizado de rostro, hoja, mejillas y marcador obtenido con ImageGen a partir de la referencia del usuario. Evaluar desde 32 a 44 pt. En la copia de revisión se retiraron 13 928 residuos desconectados con alfa 1/255 y se ajustó el margen de exportación. Se conserva el original generado. |
| Símbolo | Dibujo editorial reducido para 20–28 pt con áreas planas, doblez, marcador y cara. El prototipo lo usa junto al nombre Margen. Dos recuadros de AppIcon exploran fondos de contraste como decisión aparte. |

V8.2 introdujo poses según la situación. La selección pasó de `Companion.margi()` a `MargiView`: Resume con posición, Welcome sin ella y Importing al preparar. El cambio fue funcional. La nueva composición recupera Reading por su claridad como saludo y reserva los otros gestos para estados donde aporten información real. La cabecera existente usa `Theme.styleMark` y `book.closed`; su propuesta visual se reemplaza por el símbolo simplificado. [Guía y procedencia V8.2](v8-2-margi-character-bible.md) · [Auditoría por módulo](v8-3-visual-review.md)

## Matriz de presencia

| Pose | Desencadenante real | Lugar y escala propuesta |
| --- | --- | --- |
| Reading | Apertura o entrada a Inicio | Escena principal de 150–215 pt. |
| Welcome | Primera visita sin selección | Mensaje de primera visita de 105–150 pt, tras comprobar utilidad frente a Reading. |
| Resume | Hay un documento con posición guardada | Acompañamiento de continuar si la escena ya da protagonismo a la cubierta, 95–125 pt. |
| Library | Colección vacía | Estado de importación inicial, 142–168 pt. |
| Importing | Importación iniciada | Junto al nombre del archivo y el estado, 90–125 pt. |
| Listening | Preparando o reproduciendo voz | Compacto opcional 32–48 pt. Expandido 110–160 pt con contexto real. Priorizar el glifo de reproducción cuando el ancho o el texto grande necesiten el espacio. |
| Thinking | Se abrió Pista | Cabecera corta 96–120 pt, por encima de la cita. |
| Curious | Se abrió Claro | Junto al encabezado de comparación, 96–120 pt. |
| Studying | Explicación o preparación de Repaso | Junto al título de la tarea, 90–120 pt. Mantener área de teclado y consentimiento. |
| Celebrating | Se completó un repaso o hito comprobable | Cerca del resultado real, 110–150 pt, alternativa estática. |
| Encouraging | Hay un fallo recuperable o respuestas por revisar | Junto al siguiente paso, 92–125 pt. Mensaje sin juicio al lector. |
| Sleeping | Descanso solicitado, si se acepta ese estado | Control opcional de visita tranquila. Ninguna atribución de sueño por inactividad ni bloqueo del retorno. |
| Scanning | PDF pide OCR inicial o está en reconocimiento | En la cabecera, 100–130 pt. El estado será textual y el progreso solo cuando pueda medirse. |
| Resting | Cierre explícito o superficie tranquila de historial | Al cierre o en espacio disponible, 100–130 pt, sin solicitar otra acción. |

Solo una pose protagonista por escena. Mantener un rectángulo útil para títulos largos, primer plano del texto y áreas de toque. El modo oscuro conserva el color y se apoya en composición sobre negro y grafito. Las ilustraciones puramente decorativas se excluyen de VoiceOver. El AppIcon y la animación oficial de Villa quedan para revisión específica.
