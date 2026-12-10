# Margen V5.3

## Base y alcance

La rama `feat/sebastian-margen-v5-2` parte de `53e0250da3a867ab590a3cfc46cfcd73f99e05e9`. El build 51.1 de V5.2 aprobó 168 XCTest y 71 pruebas de backend, exportó 52 PNG y generó el ZIP ARM64 para Appetize. El artefacto visual incluye SHA, rama, número de build y manifiesto completo. El XCResult está archivado en el artefacto de XCTest y requiere las herramientas de Xcode para consultar sus resultados. [Build 51.1](https://github.com/margen-app/margen/actions/runs/48630490579/attempts/1)

La consulta de referencias remotas confirmó que `main` seguía en `788c06a45a682d3dedce6049d200dafea944658b`, ya incluido en la base, y que la rama remota seguía en el commit de 51.1.

## Correcciones

| Área | Hallazgo y corrección | Comprobación |
| --- | --- | --- |
| Escuchar | Los tiempos estaban en un stack horizontal con ambos labels fijados a su ancho intrínseco. El ancho de ese stack determinaba la anchura de la columna de estado. El botón de velocidad absorbía el ancho libre y la etiqueta multilínea acababa cortando palabras. Ahora un espaciador absorbe el sobrante, la velocidad usa su ancho propio y el estado dispone del resto de la fila. En tamaños de accesibilidad, el estado ocupa el ancho completo y los tiempos se apilan. El estado de error reserva un ancho explícito para el icono y apila las acciones cuando crece el texto. | Preparación, reproducción, pausa y error en 320, 375, 393, 402, 430 y 700 pt con tamaño normal y máximo de accesibilidad. Se comprueban anchos para palabras y tiempos, altura del texto, objetivos de 44 pt, posición de velocidad y área restante del lector. |
| Guía de línea | La búsqueda de V5.2 requería que el centro de la vista cayera dentro de un bloque de texto. Al caer en un hueco el camino alternativo pintaba un velo negro del 45 % sobre toda la página y un contorno sin relación con el texto. El EPUB del fixture expuso un defecto reproducible con cualquier hueco entre bloques. Ahora la guía busca el caret de una línea visible, convierte su rectángulo al sistema de coordenadas del lector y respeta los recortes de los ancestros. La franja activa conserva el papel y el resto del texto recibe un velo del 28 % del mismo color del tema. Solo el margen recibe los gestos de la guía. VoiceOver mantiene su control ajustable de 44 pt. | El XCTest monta bloques de texto reales y compara la franja con las líneas renderizadas después de desplazar, redimensionar y variar fuente e interlineado. La captura se valida en Claro, Oscuro y Sepia. |
| Margi | El blanco de la apertura oscura venía del JPEG oficial. `MargiPresentation` deriva de ese archivo mediante una máscara alfa y descontaminación del borde. El PNG conserva la composición y la sombra suave y va a 552 × 552 para el tamaño de presentación de 184 pt a 3×. `MargiOfficial` conserva su SHA-256 `80aa1ae57f74d33f9da975efe6f1ba197cda05d332e107d8fffd03919d440f83`. El inicializador que admite el arte animado de Villa sigue disponible. | Comparación del PNG sobre fondo claro y near-black. XCTest comprueba transparencia en una esquina y opacidad en el personaje. La galería conserva apertura clara y oscura. |
| Navegación | Las capturas de 51.1 muestran una cápsula legible con material y con Reducir transparencia. La reserva de Safe Area y el recorte del scroll mantienen el contenido encima de la cápsula en Inicio y Biblioteca. En estos recorridos el desenfoque se compone sobre el fondo visible. Se conserva una sola vista de efecto y su superficie opaca opcional. | XCTest comprueba la presencia del efecto y el modo opaco junto a la geometría, rotación y ocultación al abrir el lector. La comprobación interactiva incluye desplazar hasta la última tarjeta y alternar Reducir transparencia. |

## Medición en iPhone

Usar la misma versión de iOS, un iPhone físico, salida por altavoz a volumen fijo y documentos de la biblioteca predeterminada. Comparar el build 51.1 con el commit final V5.3. Repetir en frío después de cerrar el proceso y en caliente dentro de la misma sesión. Registrar el número de muestras, mediana, p95, pico de memoria y memoria después de cerrar el lector. Identificar siempre la ruta de voz y la presencia previa de caché.

1. Con App Launch, Points of Interest, Time Profiler y Allocations, registrar apertura hasta pestañas utilizables y hasta texto visible al abrir *Don Quijote*. Correlacionar con `Root to tabs ready`, `Bundled library import` y `Reader setup`.
2. Medir desde el gesto hasta una página estable en Páginas, y desde el toque hasta que Ajustes, Índice, Audio y Ayuda estén operables. Usar `Reading mode changed` si se alterna el modo. Registrar memoria antes de abrir, después de diez cambios de página y tras volver a la biblioteca. Repetir el scroll con la guía activa en los tres temas, girar el dispositivo y cambiar tamaño e interlineado.
3. Para Escuchar registrar toque hasta menú, elección del proveedor hasta primera respuesta visual, consentimiento si corresponde, preparación, estado «Reproduciendo» y primer sonido audible. Correlacionar `Audio cache preflight` y `Audio command to playback state` con un vídeo externo del toque, la pantalla y el altavoz. Medir por separado pausa y reanudación. Repetir con voz del iPhone, Deepgram sin caché y el mismo fragmento de Deepgram con caché y red desactivada.
4. En Inicio y Biblioteca, desplazar de principio a fin en ambos modos de transparencia y comprobar legibilidad, margen del último elemento y selección nativa de los tres destinos. En el lector comprobar selección, scroll y arrastre desde el margen con la guía activa. Repetir con VoiceOver.

El estado de reproducción y el primer sonido son métricas distintas. [Auditoría de V5.2](v5-2-verification.md)

**Para Emanuel.** El preflight de Deepgram y el reproductor pueden repetir detección de idioma, segmentación y consultas de caché. La activación de la sesión y la preparación pueden ocupar el actor principal. Confirmar el coste con la medición y pedir aprobación antes de mover trabajo fuera de MainActor o reutilizar un plan de segmentos. Cualquier cambio futuro debe conservar consentimiento, invalidez de caché, resaltado y cancelación.

## Validación de recorridos

| Cobertura | Pasos y criterio |
| --- | --- |
| Automatizada | Ejecutar la suite completa de XCTest y las del backend. La galería integrada monta la UI con documentos reales y usa estados declarados como fixtures para las cuatro variantes de Escuchar. El estado visible, los botones y los tiempos se validan independientemente de la salida sonora. |
| Escuchar offline interactivo | En iPhone, seleccionar un fragmento, elegir Voz del iPhone y confirmar sonido y resaltado. Pausar a mitad de frase, reanudar, cambiar velocidad y detener. Usar el tiempo audible de inicio, pausa y reanudación del protocolo. Comprobar que los saltos se habilitan solo en la ruta compatible. |
| OCR offline interactivo | Importar un PDF escaneado de texto conocido. Pulsar Reconocer texto, revisar la transcripción y guardar. Cerrar y reabrir el documento para comprobar que el texto se recupera y que el PDF original continúa disponible. |
| Escuchar conectado | Con Deepgram de ensayo, rechazar y aceptar el consentimiento en sesiones separadas. Medir el primer sonido, pausa, reanudación, velocidad, resaltado y detención. Preparar audio de libro y volver al mismo pasaje sin red para comprobar la caché. Provocar un error de conexión en ensayo y comprobar reintento. |
| Entender conectado | Seleccionar texto y probar Pista y Claro con consentimiento nuevo. Rechazarlo primero y comprobar que puede reintentarse. Comparar original y respuesta y abrir una cita, si la respuesta la incluye. Abrir Explícalo tú, escribir con el teclado visible, comprobar desplazamiento, enviar, cancelar una petición y recuperar el flujo con un reintento. |
| Repaso conectado | Leer una sección elegible, comprobar rechazo y aceptación de consentimiento, generar tres preguntas, responder y verificar puntuación y citas. Volver a un fragmento citado y reabrir el intento guardado. |

Los recorridos conectados requieren autorización de Emanuel, backend HTTPS de ensayo, cuentas de prueba y ámbitos de proveedor de ensayo. Usar documentos sin datos privados. Los valores de acceso se mantienen en el entorno autorizado, separados de los ZIP públicos, logs y artefactos. La salida audible, el guardado efectivo de OCR y las respuestas reales de proveedores quedan pendientes de esas ejecuciones interactivas.

## Evidencias y compilación

| Modo | V5.2 | V5.3 previsto |
| --- | ---: | ---: |
| `ocr` | 1 | 1 |
| `visual` | 43 | 47 |
| `full` | 52 | 56 |
| `inspect` | Resultado histórico | Admite los nombres de V5.3 presentes en el XCResult histórico |

Se preservan los 52 nombres anteriores. Se suman `MargenOffline-lector-guia-linea-claro`, `MargenOffline-lector-guia-linea-oscuro`, `MargenOffline-escuchar-pausa-fixture` y `MargenOffline-escuchar-error-fixture`. El total previsto es de 171 pruebas UIKit y 71 backend. En Arch Linux se comprobaron 71/71 pruebas backend con PostgreSQL 17.12 efímero y los formatos del código, recursos y CI. La compilación con Xcode y las capturas de V5.3 están pendientes.

Desde macOS ARM64 con Xcode 16.4 y un simulador iPhone disponible:

```bash
xcrun simctl list devices booted
SIMULATOR_UDID='<UDID del iPhone arrancado>'
xcodebuild test -project Margen.xcodeproj -scheme Margen -configuration Debug \
  -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
  -parallel-testing-enabled NO \
  -only-testing:MargenTests/TabGeometryTests/testSpeechPlayerKeepsStatusTimesAndControlsReadable \
  -only-testing:MargenTests/ReaderExperienceCorrectionsTests/testLineGuideSnapsToRenderedRowsAcrossGapsScrollAndResize \
  -only-testing:MargenTests/TabGeometryTests/testLaunchUsesTransparentMargiAndKeepsTheOfficialSource \
  CODE_SIGNING_ALLOWED=NO MARGEN_API_BASE_URL= MARGEN_API_TOKEN= \
  MARGEN_SUPABASE_URL= MARGEN_SUPABASE_ANON_KEY=
```

Cuando esté autorizado publicar la rama, ejecutar `visual` para revisar las correcciones, y luego `full` sobre el mismo SHA para obtener las pruebas, `Margen-Visual`, `Margen-XCTest` y el ZIP de Appetize:

```bash
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v5-2 -f mode=visual
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v5-2 -f mode=full
```
