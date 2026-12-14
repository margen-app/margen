# Margi · sistema de personaje y movimiento

> Especificación histórica con la matriz del prototipo y la referencia V8.2.1. Las columnas de disponibilidad se refieren a esa etapa. La matriz de usos en producción, el rostro compacto y los cinco APNG están en el informe de implementación. [Dirección aprobada V8.3.2](v8-3-2-art-direction.md) · [Estado y validación del candidato UIKit](v8-3-native-implementation.md#estado-del-candidato)

V8.3.1 · Propuesta y prototipo web para revisión. Referencia UIKit en `53d28be4a0735d23a37adbb8e4c9826d52e52b3a`. Las capturas y los recorridos del anexo proceden del prototipo local. Los controles de demostración simulan eventos de la app, con datos fijos y sin audio ni servicios.

## Identidad, estado y gesto

- **Personaje completo.** Reading es la imagen transparente histórica de Margi y la figura de Inicio Personal Ritual. Conserva la hoja crema, el doblez superior derecho, el marcador naranja, los rasgos ciruela, las mejillas rosas, los pies lavanda y el libro morado. Mantén portada, saludo, Continuar, racha, historial, importación, Repaso y Cuenta disponibles durante el gesto.
- **Rostro compacto.** El recorte V8.3 funciona entre 32 y 44 pt donde una postura completa perdería detalle. El símbolo simplificado de hoja, cara y marcador funciona entre 20 y 28 pt y se usa en la cabecera de la maqueta. Ambos conservan el carácter de Margi a escalas distintas.
- **AppIcon.** Los dos estudios claro y oscuro son composiciones de identidad. La aprobación y sustitución del icono de producción pertenecen a una decisión independiente del equipo.
- **Poses.** Mantienen una escena comprensible durante todo el estado. **Gestos.** Reaccionan a un solo evento verificable. Si el evento funcional acaba antes, la interfaz presenta su nuevo estado de inmediato. La escena conserva texto, progreso y controles desde el primer fotograma.

## Inventario y procedencia

| Recurso | Producción o archivo | Evidencia en UIKit de referencia |
| --- | --- | --- |
| Reading | `MargiPresentation`, PNG transparente añadido en `a1641c4`. `MargiOfficial` es el JPEG aprobado de `9393586`. | `LaunchView` pide `.reading`. En `b22cd65`, Inicio usaba `Companion.margi()`, que cargaba `MargiPresentation`. |
| Welcome | `MargiWelcome` | `HomeViewController.updateWelcomePose` sin posición guardada. |
| Resume | `MargiResume` | El mismo controlador con una posición guardada. |
| Library | `MargiLibrary` | `LibraryViewController` al montar el estado vacío y al terminar la importación si sigue vacío. |
| Importing | `MargiImporting` | Inicio y Biblioteca durante importación, y la hoja de preparación de `ReaderSheets`. |
| Listening | `MargiListening` | Hoja de narración en `ReaderSheets`. El compacto web es propuesta. |
| Thinking | `MargiThinking` | `.hint` y la vista de herramienta de `ParagraphHelpViewController`. |
| Curious | `MargiCurious` | `.clarity` al seleccionar Claro en Entender. |
| Studying | `MargiStudying` | Entender `.selfExplanation`; también preparación de Repaso y sus estados de entrada. |
| Celebrating | `MargiCelebrating` | Resultado de Repaso sin errores y celebración de hito en `StreakCardView`. |
| Encouraging | `MargiEncouraging` | Resultado de Repaso con errores; el uso web en recuperaciones de importación y voz es propuesta. |
| Sleeping | `MargiSleeping` | Imageset y caso `.nightWelcome` declarados. La búsqueda en Swift solo encontró su declaración y mapeo; está reservado. |
| Scanning | `MargiScanning` | `PDFSupportControllers` monta la imagen en la vista previa al OCR. El uso web durante preparación es propuesta. |
| Resting | `MargiResting` | `RepasoHomeView` en su estado tranquilo; el historial web explora otro uso afín. |
| Rostro compacto | `assets/Compact.png` en la maqueta. Maestra de diseño conservada fuera del repositorio con SHA-256 `7746431dddf099baf025931def4c7f49c3681fa6d63e92ae59d80abf05967698`. | Concepto V8.3, fuera del catálogo. |
| Símbolo y AppIcon | `mascotMark()` y estudios de `brandPanel()` en el prototipo. | Conceptos fuera del catálogo. |

Los trece imagesets incorporados en `dc234ba` y limpiados en `048c8e4` siguen en `Margen/Views/ReadingArtwork.xcassets`. Se localizaron las trece maestras de 1254 px fuera del catálogo, con coincidencia de SHA-256 con el inventario publicado. La primera Resting descartada sigue en los materiales de exploración con SHA-256 `9b34a68efb90e16656ee0573973a444ba875bff495571e694346782452b14886`. La referencia adjunta está en Git y se distingue del JPEG oficial y del PNG transparente. [Referencia original](../design/v8-2/margi-referencia.png) · [Huellas V8.2](v8-2-margi-assets.md) · [Guía oficial del personaje](v8-2-margi-character-bible.md) · [Identidad V8.3](v8-3-margi-system.md)

Villa aportó los cinco gestos en el ZIP `margi-animaciones.zip`, SHA-256 `7630574a940089c61ffa022d241d0d8e36e073a720376779a7ddee50c945c556`. El manifiesto `evidencias-margi/originales.sha256` registra las 14 entradas, incluidos `LEEME.md`, `index.html`, `margi.js`, el MP4 y los dos formatos. La galería, su fuente Canvas 2D y su vídeo conservan sus bytes en `galeria-original/`. El prototipo emplea copias exactas de los cinco WebP. El ZIP de origen conserva ambas familias de archivos.

## Matriz de eventos y recursos

Los tamaños son espacios visuales aproximados en pt para el diseño futuro. La maqueta usa px CSS. **C/O** indica revisión sobre crema o negro/grafito con las sombras y alfa originales. La comparación usa fondos reales de la interfaz. **Estática decorativa** significa que el texto funcional mantiene su semántica y la imagen queda fuera de VoiceOver. Para los gestos esta es también la alternativa inmediata con Reducir movimiento.

| Recurso | Pantalla y estado | Evento y frecuencia | Tamaño | Duración | Claro / oscuro | Antes → después | Cancelación u ocultación | Alternativa accesible | Disponibilidad |
| --- | --- | --- | ---: | --- | --- | --- | --- | --- | --- |
| Reading | Inicio Personal Ritual y apertura | Primera composición o retorno, por pantalla | 170–225 | Persistente | C/O, escenario cálido en ambas | Marco → Reading → siguiente pantalla | Cambiar escena | Saludo y Continuar en texto | UIKit en apertura; protagonista de Inicio web |
| Welcome | Bienvenida alternativa | Entrada sin posición guardada | 110–150 | Persistente | C/O | Sin posición → bienvenida → primera lectura | Abrir o importar | Instrucción textual | UIKit en Inicio; estudio web |
| Resume | Lectura pendiente, estudio | Posición guardada, entrada | 110–150 | Persistente | C/O | Posición restaurable → portada y Continuar | Abrir o importar | Título y posición | UIKit en Inicio; estudio web |
| Library | Biblioteca vacía y selector de Repaso | Sin documentos o selección; por estado | 110–177 | Persistente | C/O | Biblioteca → vacío → selección o importación | Al obtener datos | Acción Importar o elección | UIKit vacío; ambos en web |
| Importing | Importación o preparación de lectura | Estado de trabajo confirmado; por operación | 140–188 | Mientras prepara | C/O | Archivo elegido → preparación → lector o recuperación | Listo, error o cancelar | Progreso textual | UIKit y web, preparación web simulada |
| Listening | Narración compacta y Folio 2.0 | Presencia del reproductor, por sesión | 34–48 / 122–167 | Mientras visible | Grafito o crema en compacto; escena cálida del folio | Preparando → reproduciendo o pausa → retirada al salir | Error cambia a Encouraging; salir retira | Estado y controles accesibles | UIKit hoja de audio; ambas composiciones web |
| Thinking | Entender · Pista | Seleccionar Pista; por estado | 105–135 | Persistente | C/O | Fragmento → Pista → Original / resultado | Cambiar modo o cerrar | Carga y respuesta en texto | UIKit y web |
| Curious | Entender · Claro | Seleccionar Claro; por estado | 105–135 | Persistente | C/O | Fragmento → explicación → original | Cambiar modo o cerrar | Respuesta y origen | UIKit y web |
| Studying | Explícalo tú y Repaso | Abrir editor o vista de preparación | 105–135 | Persistente | C/O | Fragmento → escritura o selección → respuesta | Salir o cancelar | Editor, instrucciones y progreso | UIKit y web |
| Celebrating | Racha y resultado de Repaso | Hito nuevo o todas correctas; una vez por evento | 60 / 120 | Visible con resultado | C/O | Progreso → hito/resultado → historial | Salir de la vista | Texto de hito o marcador | UIKit y web; resultados web de muestra |
| Encouraging | Error recuperable o Repaso con errores | Error o resultado con puntos pendientes | 62–177 | Hasta resolver | C/O | Fallo → recuperación → restauración | Reintentar o salir | Error, posición preservada y acción | UIKit resultado; errores de importación y voz web |
| Sleeping | Reserva, estudio de reposo | Sin evento funcional | 105–135 en estudio | Persistente en estudio | C/O | Lámina conceptual → Inicio | Cerrar estudio | Leyenda de reserva | Solo assets en UIKit; estudio web |
| Scanning | OCR | PDF requiere reconocimiento; por documento | 105–135 | Según fase | C/O | PDF → opción OCR → progreso o vista previa | Listo, cancelar o fallo | Fase y progreso, OCR opcional | UIKit antes de OCR; web también preparando |
| Resting | Repaso tranquilo e historial | Estado sin acción inmediata o entrar a historial | 105–135 | Persistente | C/O | Mi repaso → historial → intento | Volver o elegir intento | Lista de intentos | UIKit estado tranquilo; historial web |
| Rostro compacto | Identidad en cabecera o ficha | Entrada a superficie de marca | 32–44 | Persistente | C/O | Cabecera → navegación | Ocultar solo si el espacio lo exige | Marca textual Margen | Estudio web |
| Símbolo y estudios AppIcon | Cabecera y ficha de marca | Aplicar jerarquía de identidad; sin evento de reproducción | 20–28 / 50 en ficha | Persistente | Tintas crema, lavanda y ciruela | Marca → navegación | Salir de ficha | Marca textual | Símbolo web; AppIcon conceptual |
| Saludo | Inicio Personal Ritual | Primera entrada visible, una vez por sesión | 170–225 | 1,60 s | C/O, mismo escenario que Reading | Reading → saludo → Reading | Navegar, ocultar escena o reducir movimiento | Reading, saludo textual y Continuar | Web |
| Hojeando | Preparación de lectura | Operación pendiente y pantalla visible; una vez por documento y apertura | 140–188 | Hasta 1,84 s | C/O | Importing → hojeando → Importing o lector | Montaje listo, cancelar, error o salida | Importing con estado y control | Web por evento simulado |
| Celebración de racha | Tu semana | Hito nuevo confirmado; una vez por hito | 60–76 | 1,76 s | C/O, oliva en el progreso | Dos días → hito de ejemplo de tres días → celebración estática e historial | Navegar, ocultar o reducir | Marcador e historial inmediatamente | Web por confirmación de muestra; hito UIKit ya existente con otro tratamiento |
| Pensando | Entender · solicitud Pista | Solicitud en curso tras consentimiento; una pasada por petición | 105–135 | Hasta 1,72 s | C/O, bombilla y acento lavanda de Entender | Thinking → pensando → Thinking, respuesta o recuperación | Respuesta, error, cancelar, cambio de modo o salida | Pose Thinking y estado de solicitud | Web por evento simulado |
| Escuchando | Narración compacta y expandida | Inicio efectivo de una reproducción; por arranque confirmado | 34–48 / 122–167 | Hasta 1,56 s | C/O, el texto de estado sigue visible | Listening → ondas → Listening; pausa/fin/error resuelven al instante | Pausa, error, cambiar superficie, detener o salir | Pose Listening y estado legible | Web por confirmación de muestra |

## Comparativa artística y transiciones

| Enfoque | Qué ocurre en la composición | Uso |
| --- | --- | --- |
| Fundido breve | Alinea ambos apoyos al suelo y conserva el espacio. La cabeza sube en Saludo porque la silueta se pone de pie. | Saludo y Narración, aproximadamente 120 ms, respetando el fundido de alfa del recurso. |
| Sustitución contextual | El usuario ve el nuevo contenido en cuanto cambia el estado. | Documento listo, respuesta temprana, pausa y fallo. Cambio inmediato. |
| Transición entre ilustraciones | Un cambio de pose de estado puede disolver ambas imágenes. Una interpolación de formas obligaría a inventar fotogramas y deforma el marcador o el libro. | Disolvencia corta solo mientras ambas ilustraciones mantienen un apoyo visual similar. |
| Gesto independiente | El movimiento ocupa un espacio reservado y permite leer la figura estable del resto de la escena. | Racha junto al registro, apertura fuera del texto y de Curl. |
| Entrada y retirada sin reemplazar el personaje principal | Como el primer y último fotograma son transparentes, la pose queda montada y vuelve a ocupar el mismo espacio. | Inicio conserva Reading y la portada. Narración conserva el título, la cubierta y los controles. |

Reading y las poses V8.2 modelan el papel con más volumen, sombras ambientales más extendidas y un libro más ancho. Los gestos de Villa presentan un trazo más limpio, luces directas, un doblez más definido y extremidades más pequeñas respecto a la hoja. Saludo, y en parte Pensando, separan las manos del libro o prescinden de él por la actuación. Escuchando usa el gesto de la mano y las ondas; Listening estático se reconoce por los auriculares. La diferencia se entiende al ver la cubierta fija y el estado de voz a su lado. En crema se aprecia la transición de sombras y en negro destacan mejor la bombilla, las ondas y el confeti. El prototipo ajusta la escala en el espacio y la opacidad de las capas sin tocar el arte de origen.

Las hojas `contextos-claro.jpg` y `contextos-oscuro.jpg` muestran los quince recursos dentro de sus pantallas o fichas. Las tiras `cuadros-*.png` conservan el principio, los cuartos, el centro y el final sobre crema y negro. Las capturas de Inicio muestran antes, durante y después. Los vídeos leen los eventos reales de la maqueta. [Estrategia de UIKit y verificación](v8-3-animation-integration-plan.md)
