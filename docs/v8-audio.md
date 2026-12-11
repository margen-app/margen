# Narración de Margen V8

En el menú del lector, **Escuchar desde aquí** usa Voz del iPhone a partir de la posición actual. En una página que empieza a mitad de bloque, usa su rango visible. **Seguir la narración en pantalla** se guarda como preferencia y comienza desactivado. La selección nativa de texto, el párrafo elegido explícitamente y sus acciones **Escuchar** y **Entender** conservan su alcance. El audio o la apertura de Ayuda no escriben por su cuenta en la posición de lectura.

## Transporte y sincronización

| Ruta | Estado y alcance |
| --- | --- |
| Voz del iPhone | `AVSpeechSynthesizer` marca reproducción en `didStart`. Sus rangos UTF-16 se proyectan al texto original. Pausa, velocidad, cancelación y reanudación mantienen límites de carácter compuesto. Una interrupción deja la oportunidad de reanudar. |
| Narración continua | Solo se resuelve el siguiente bloque después de la finalización real del actual. Se omiten figuras y bloques vacíos. Cada avance es cancelable. Con seguimiento activado, se mueve el lector cuando se inicia efectivamente el siguiente bloque. Para volver a oír la narración al finalizar, se usa el ancla inicial de esa narración. |
| Deepgram | La selección explícita muestra el alcance del fragmento antes de enviarlo. Cuando el audio ya está en caché, el reproductor permite únicamente la ruta local. Si la caché desaparece entre comprobar y leer, ofrece recuperación sin ampliar el permiso. Se resalta el fragmento durante su audio decodificado. El contrato actual entrega MP3 sin marcas temporales por palabra. |
| Tiempos y saltos | La voz local muestra tiempo transcurrido cuando lo conoce y prescinde de saltos temporales. Deepgram permite ±15 s en una porción decodificada si hay una posición disponible. La duración restante se muestra cuando es conocida. No se deriva un porcentaje de todo el libro. |

El reproductor pertenece a un lector activo. Stop, salida de la pila y reemplazo de una reproducción invalidan los trabajos pendientes y los callbacks anteriores. Un fallo deja una ruta de reintento. El archivo de audio preparado por consentimiento de documento conserva su flujo existente. V8 no prepara automáticamente el capítulo siguiente mediante Deepgram ni añade reproducción en segundo plano como compromiso de producto.

Storyteller alinea un audiolibro y un EPUB ya disponibles mediante transcripción, etiquetas de frase y SMIL. Margen usa eventos del motor de voz para texto en vivo y conserva los localizadores existentes. Apple Books orienta las acciones explícitas de selección y la separación entre controles del audio y texto. Matter aporta la referencia de cambiar entre voz y lectura en la misma experiencia. Importación de Media Overlays y síntesis continua conectada quedan como evolución si existen fuentes, alcance de consentimiento y pruebas suficientes. [Storyteller](https://storyteller-platform.dev/docs/the-algorithm/) · [Apple Books: lectura](https://support.apple.com/en-ca/guide/iphone/iphc1af7c57/ios) · [Apple Books: audio](https://support.apple.com/en-qa/guide/iphone/iphac1971248/ios) · [Matter](https://www.getmatter.com/) · [AVSpeechSynthesizerDelegate](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizerdelegate)

## Demostración y aceptación

1. En iPhone real sin red, abrir un TXT con tildes, emoji, párrafo que cruza dos páginas y al menos una figura o separación. Iniciar «Escuchar desde aquí» y grabar el toque, el estado visual y el primer sonido audible. Confirmar que los eventos corresponden a palabras realmente oídas.
2. Repetir en Scroll y Páginas con seguimiento desactivado. Cambiar de página, seleccionar texto, abrir Ayuda, ajustar un tema y volver. Comprobar que no se pierde la posición sin acción explícita. Activar seguimiento y comprobar la transición al siguiente bloque audible.
3. Pausar, reanudar, cambiar velocidades, detener durante preparación, interrumpir el audio y volver. Repetir al final, salir del lector y abrir otro libro. Registrar proveedor, ruta de audio y errores.
4. Con el entorno de ensayo autorizado, repetir con una selección exacta en Deepgram. Cancelar el consentimiento y confirmar cero peticiones. Aceptar, medir desde petición hasta audio, repetir desde caché offline y probar una pérdida de caché antes de reproducir.
5. Repetir con texto grande, tema Claro, Oscuro y Sepia. Comparar la selección manual con las palabras resaltadas y el espacio del lector reservado para el reproductor.

Las pruebas modelan límites Unicode, avance fuera de la ventana, geometría, persistencia y pérdida de caché. Una captura de un fixture de reproducción muestra el estado de UIKit. La salida audible, las rutas de audio y el entorno de ensayo siguen pendientes.
