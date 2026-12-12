# Margi · Character Bible

![Margi oficial](../Margen/Views/ReadingArtwork.xcassets/MargiOfficial.imageset/MargiOfficial.jpg)

La [imagen adjunta original](../design/v8-2/margi-referencia.png) es la referencia directa para cada pose. Su SHA-256 es `50c9206caec77aedda1762eb02d6f89bffff702ebba1ed8cac22f8c8868d87a8`. El JPEG oficial del repositorio conserva su SHA-256 `80aa1ae57f74d33f9da975efe6f1ba197cda05d332e107d8fffd03919d440f83`. Ambos representan al mismo personaje en la misma pose de lectura.

| Rasgo | Tratamiento |
| --- | --- |
| Silueta | Hoja rectangular crema, laterales blandos y esquinas redondeadas. El doblez grande sale de la esquina superior derecha desde el punto de vista del observador. |
| Proporciones | La hoja domina la silueta. Manos redondas sin dedos, pies lavanda pequeños y rostro bajo respecto al marcador. Ojos poco separados en altura y gesto de boca corto. |
| Marcador | Naranja brillante en el borde superior izquierdo, con punta doble. Es parte de la silueta reconocible y tiene espacio para respirar. |
| Paleta aproximada | Papel `#FFE2BC`, marcador `#FF8A08`, rasgos `#501B3D`, mejillas `#F5A9BD`, cubierta `#782FAD`, pies `#C98BD0`. La variación de iluminación pertenece al volumen 3D. |
| Materiales | Papel crema estilizado y acabado mate similar a arcilla. Los accesorios usan el mismo lenguaje material. |
| Óptica | Cámara frontal o tres cuartos leve. Luz suave cálida arriba a la izquierda y contraste moderado. Margi mantiene contornos legibles sobre marfil y negro. |
| Expresión | Cambia la curva de los ojos, boca o inclinación dentro de los rasgos oficiales. La emoción se comunica con postura y mirada. |
| Accesorios | Libro morado abierto o cerrado, hasta tres libros pequeños, auriculares suaves, documento, lupa o cuaderno y lápiz, según estado. |
| Escala | Activo entero, con cabeza, marcador y pies completos. Reservar al menos 5% de margen en la imagen y utilizar `scaleAspectFit`. |

**Ejemplos a favor.** Una inclinación leve con ojos cerrados comunica Escuchar. La libreta puede aparecer delante del libro sin restar presencia al marcador. Una boca pequeña y el libro contra el pecho comunican acompañamiento en un resultado de Repaso.

**Ejemplos que requieren otra generación.** Una cabeza con orejas, una página cuadrada rígida, sonrisas con dientes, dedos separados, un marcador a la derecha, pies que parecen zapatos humanos, alto brillo plástico o luz azul que neutraliza el papel. Se descarta cualquier pose cortada, con halo visible o con una expresión difícil de distinguir a tamaño de interfaz.

## Cómo entra en la interfaz

Usar una presencia principal de Margi cuando refuerce el propósito de la pantalla. En Inicio y Biblioteca vacía, equilibrarlo con espacio negativo. En Audio del libro, Ayuda y resultado de Repaso puede ocupar un espacio secundario. Las portadas, el pasaje, los estados de progreso, el consentimiento y las acciones conservan sus propias etiquetas. La imagen queda fuera del árbol de VoiceOver. La misma ilustración sirve en las dos apariencias sin filtros cromáticos.


## Prompt común y acciones

Generar un PNG individual de la misma persona a partir de la referencia oficial adjunta. Conservar la hoja vertical crema, esquina doblada a la derecha, marcador naranja arriba a la izquierda, rasgos ciruela, mejillas rosadas y pies lavanda. Cuerpo y accesorios mates, con luz cálida y cámara frontal o tres cuartos leve. Silueta completa, manos redondeadas sin dedos y margen alfa verdadero. Sin texto, escenario, logos ni modificaciones permanentes. Sombra de contacto contenida, comprobada en crema y negro.

- Welcome levanta una mano y lleva el libro cerrado.
- Resume abre el libro en la página marcada y mira al lector.
- Library acomoda dos libros. Importing examina una hoja.
- Listening usa auriculares mate. Thinking se apoya una mano en la mejilla ante el libro abierto.
- Curious examina una palabra. Studying escribe en un cuaderno con lápiz.
- Celebrating levanta el libro. Encouraging lo sostiene contra el cuerpo.
- Sleeping descansa junto al libro cerrado. Scanning examina la página con una lupa. Resting tiene manos sobre las rodillas y dos libros cerrados al lado.

[Hoja de contacto](../design/v8-2/margi-contacto.jpg) · [Procedencia e integración](v8-2-margi-assets.md)
