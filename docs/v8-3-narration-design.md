# Margen V8.3 · Diseño de narración

> Exploración histórica de Folio y Atril. V8.3.2 eligió Folio y la versión nativa incorporó los dos tamaños del reproductor. [Dirección aprobada V8.3.2](v8-3-2-art-direction.md) · [Estado y validación del candidato UIKit](v8-3-native-implementation.md#estado-del-candidato)

**Estado:** dos conceptos para aprobación, con viabilidad revisada en el código de `53d28be4a0735d23a37adbb8e4c9826d52e52b3a`. El lector actual reproduce desde su barra inferior. Expandir, colapsar y llevar el selector de seguimiento al reproductor son propuestas de presentación. Los conceptos usan datos de demostración. El sonido, la sincronía perceptible y la integración de UIKit requieren comprobación nativa.

## Folio de voz

La lectura tiene prioridad. Abajo aparece una franja editorial con un divisor, un título funcional y un estado escrito, seguidos de Pausar/Reanudar y Detener. La acción «Abrir reproductor» tiene nombre y un objetivo táctil propio. Velocidad y seguimiento caben como acciones secundarias cuando hay espacio. En un ancho pequeño o con texto de accesibilidad pasan al reproductor expandido, que siempre se puede abrir. La barra ocupa su espacio bajo el texto, incluida la zona de seguridad, y el papel conserva su tamaño de composición.

La hoja expandida da protagonismo a la cubierta, el título y la fuente de audio. Margi Listening ocupa una zona de acompañamiento separada del transporte y la cubierta. En la fila de transporte hay una única acción dominante. Debajo se agrupan velocidad, seguimiento cuando procede y «Volver al texto». La cubierta proviene de un EPUB que la contiene. Para PDF se usa la miniatura de su primera página y para TXT o portada ausente se usa la cubierta tipográfica de Margen.

**Fortaleza:** se expande hacia una experiencia de escucha sin quitarle espacio permanente al libro. **Punto de revisión:** comprobar que Estado, Pausar/Reanudar y Detener sigan siendo inequívocos sin convertir la barra en una segunda cabecera ni ocultar el acceso al reproductor.

## Atril

El documento permanece como referencia visual al escuchar. La barra compacta muestra el tipo de audio y su estado con el transporte adyacente. La hoja expandida empieza con una banda de contexto, el título y la fuente. Un pasaje breve del original, con marcador tipográfico de estado en su margen, toma el protagonismo. La cubierta queda como identificación secundaria. Margi Listening acompaña en un plano contiguo a la cita, fuera del texto y del orden de VoiceOver. «Volver al texto» queda visible cerca del transporte, junto a velocidad y seguimiento cuando corresponda.

Para un fragmento, el atril usa el rango seleccionado original. Para narración continua puede usar el texto del bloque audible, identificado por `activeBlockID`. Si ese contenido todavía no se puede resolver sin cargar texto o desplazar el lector, conserva título y fuente y omite la cita. La misma regla vale para el capítulo. El capítulo de la página visible no representa necesariamente el capítulo que se oye con seguimiento desactivado. La sección de audio se toma del bloque audible o se omite. Un documento sin capítulos no necesita inventar uno.

**Fortaleza:** da un sentido visible al paso entre leer y escuchar y mantiene la procedencia del fragmento. **Punto de revisión:** a texto grande se apilan la cita y los controles, la pieza decorativa cede espacio y el texto de la hoja puede desplazarse. La hoja no replica el lector ni exige sincronía que el motor no proporcione.

## Contrato común por ruta

| Capacidad | Voz del iPhone desde aquí | Voz del iPhone para una selección | Deepgram para una selección |
| --- | --- | --- | --- |
| Inicio y alcance | Ancla de lectura y offset visible en Páginas cuando corresponde. Continúa por bloques narrables al terminar cada bloque. | Solo el texto elegido. | Solo el texto elegido. Si hay caché se prueba esa ruta; para enviar se pide confirmación específica. |
| Fuente que se muestra | «Voz del iPhone · Narración» | «Voz del iPhone · Fragmento» | «Deepgram · Fragmento» |
| Transporte | Pausar, Reanudar, Detener, Repetir al acabar desde el origen. | Pausar, Reanudar, Detener, Repetir el fragmento. | Pausar, Reanudar, Detener y Repetir el fragmento con las piezas decodificadas disponibles al finalizar. |
| Velocidad | 0,75×, 1×, 1,25× y 1,5×. | Las mismas velocidades. | Las mismas velocidades. |
| Tiempo | Transcurrido cuando se conoce. Sin duración de libro, restante, porcentaje, pista arrastrable ni saltos temporales. | Igual. | Tiempo transcurrido según el reproductor. El restante se conoce al reproducir la última pieza. Los saltos ±15 s operan dentro de la pieza decodificada actual y se habilitan según la posición de esa pieza. No hay pista arrastrable, salto de capítulo ni marcador temporal de libro. |
| Proyección en el texto | Los rangos del sintetizador se mapean al texto original en UTF-16. Con seguimiento activado, al comenzar un nuevo bloque audible el lector puede ajustarse a él. | Rango nativo dentro del fragmento seleccionado. | Resaltado del fragmento en reproducción. El MP3 de la aplicación carece de marcas temporales por palabra. |

**Voz y preparación.** En la ruta continua el origen se muestra como información. El motor local elige `es-ES` o `en-US` según el texto. El menú real «Voz del iPhone» / «Deepgram (nube)» pertenece a «Escuchar» sobre una selección. Si el concepto acerca ese menú al panel expandido, debe quedar acotado a esa acción y puede reiniciar el fragmento con la ruta elegida. «Audio del libro» conserva una hoja propia, con divulgación y autorización por documento para preparar piezas. Una pieza ya preparada puede servir a la reproducción de un fragmento. Preparar un libro no crea por sí mismo un transporte continuo de Deepgram.

**Preferencia y ancla.** «Seguir la narración en pantalla» está desactivado inicialmente, se guarda localmente y surte efecto al empezar un bloque nuevo de la narración continua. Abrir y cerrar el reproductor, cambiar velocidad y ver opciones no cambian posición por sí mismos. «Volver al texto» colapsa la hoja y devuelve el foco sin saltar. Ir expresamente al bloque audible fuera de pantalla requeriría un control y una validación propios. «Cerrar reproductor expandido» y «Detener audio» realizan acciones distintas.

## Estados y recuperación

- **Preparando audio.** Estado escrito y opción de detener, sin cronómetro inventado ni avance porcentual. No se ofrece Pausar hasta que el motor haya iniciado.
- **Reproduciendo.** Acción Pausar visible, fuente identificada y estado redactado según narración o fragmento. El tiempo es un valor de lectura, no una acción ni un anuncio constante.
- **En pausa.** Acción Reanudar, fuente y contexto conservados. También se puede llegar a pausa por una interrupción. El usuario decide cuándo reanudar.
- **Terminado.** Acción Repetir, con texto «Narración terminada» o «Fragmento terminado». Detener retira la sesión y su barra, conservando la lectura.
- **Error.** Breve explicación, «Reintentar» cuando existe solicitud recuperable y salida explícita. Si falta una pieza de caché, el reintento consulta la caché y solo puede enviar tras la confirmación correspondiente. Cancelar una solicitud externa regresa al documento sin enviarla. La voz local sigue disponible mediante su ruta vigente.
- **Texto grande y modo oscuro.** Priorizar estado, transporte y salida. Estado y fuente pueden tomar dos líneas o filas, la hoja permite desplazarse y Margi puede salir de la composición compacta. Fondo de papel efectivo para el lector, superficie opaca de contraste comprobable para controles cuando el material reduzca su legibilidad. Icono y texto comunican estados; la cubierta original conserva sus colores.

## Referencias y alcance

- **Storytel, captura entregada.** La marca «Storytel Original» se lee en la cubierta de *Becoming Sherlock*. Los tres paneles sitúan Listen, Sync y Read en contextos distintos; se observa cubierta dominante, transporte agrupado y fragmentos con resaltado. Para Margen se toma la separación por legibilidad y foco; las pestañas, duración, onda, resaltado y activos de la captura se quedan en su referencia. Storytel comunica su función de escucha sincronizada para títulos compatibles. [Storytel, ficha oficial](https://apps.apple.com/se/app/storytel-ljudb%C3%B6cker-e-b%C3%B6cker/id348177651) · [Storytel, presentación oficial con ejemplo](https://www.storytelgroup.com/sv/wp-content/uploads/sites/4/2026/02/Q4-Report-2025-Storytel-Presentation.pdf#page=13).
- **Storyteller, plataforma independiente.** Su documentación describe la alineación de un EPUB y un audiolibro previo mediante transcripción, rangos por frase y EPUB Media Overlays SMIL. Inspira el retorno entre audio y texto con una posición legible. Margen toma rangos del sintetizador local o una selección del documento. [Cómo funciona Storyteller](https://storyteller-platform.dev/docs/the-algorithm/).
- **Apple Books, Audible y Matter.** Apple Books muestra una relación clara entre cubierta, sección y botón principal, además del regreso desde el minirreproductor. Audible documenta el paso entre dos formatos con el lugar sincronizado y Matter presenta el regreso entre audio y texto dentro de la misma experiencia. Margen toma jerarquía y continuidad del contexto. El alcance de opciones se rige por la tabla anterior. [Apple Books en iPhone](https://support.apple.com/en-mide/guide/iphone/iphac1971248/ios) · [Audible Read & Listen](https://help.audible.com/s/article/listen-with-whispersync-for-voice?language=en_US) · [Matter](https://www.getmatter.com/).

**Fuera del diseño realizable con la lógica actual:** duración de libro, arrastre temporal, audio de capítulo continuo en la nube, alineación por palabra de Deepgram, medios superpuestos SMIL, voz de narrador elegible, temporizador, favoritos o marcadores temporales, transporte de la pantalla bloqueada y controles externos. Requieren decisión de producto y evidencias nuevas.

[Audio V8](v8-audio.md) · [Arquitectura del lector](v8-reader-architecture.md) · [Entrega nativa](v8-3-native-handoff.md) · [Movimiento](v8-3-motion.md)
