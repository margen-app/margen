# Margen V5.2

## Base e integración

La rama `feat/sebastian-margen-v5-2` parte de `b725694a1f2ac1787945ed29375d29234894f26d`. V5.1 compiló en el build 49.2 y aprobó 166 XCTest, 49 pruebas backend y 44 capturas. El registro identifica Xcode 16.4 (16F6), iPhone 16 Pro con iOS 18.5 y simulador ARM64. [Ejecución 49.2](https://github.com/margen-app/margen/actions/runs/48602636029/attempts/2)

La integración local `ad9ce79` incorpora `origin/main` en `788c06a45a682d3dedce6049d200dafea944658b`, verificado nuevamente con el remoto. Incluye el cierre del PR de Supabase, el encabezado de autenticación corregido, la configuración pública del proyecto, las migraciones automáticas del servidor, la moderación de cuentas y la resolución de dependencias Swift. El conflicto estuvo en `backend/test/postgres.integration.test.mjs`. La resolución conservó las expectativas estrictas de V5.1 sobre revocaciones concurrentes, además de las nuevas pruebas de moderación. Las 71 pruebas de backend pasaron con PostgreSQL 17.12 efímero en loopback.

## Identidad y materiales

`ReadingArtwork.xcassets/MargiOfficial.imageset` conserva el JPEG RGB de 1254 × 1254 recibido de Emanuel, byte por byte. En apertura aparece con su fondo original y el wordmark Plus Jakarta Sans. La vista se retira cuando las pestañas están listas y la transición deja pasar interacciones inmediatamente. Reduce Motion retira la vista sin animación. El recurso permanece estático y las cabeceras pequeñas mantienen la marca compacta que ya era legible. La decisión sobre AppIcon queda con el equipo.

`LaunchOverlayView.init(frame:artwork:)` acepta una vista visual de Margi y mantiene el mismo layout de la apertura. Villa puede entregar una secuencia breve para `UIImageView` con dimensiones y peso acordados o una composición nativa de Core Animation. La vista de arte puede iniciar y detenerse al entrar o salir de la ventana. Conserva un fotograma estático para Reducir movimiento. El lanzamiento del sistema continúa con la configuración nativa de `Info.plist`.

El marco de navegación ocupa el 88 % del ancho útil hasta 484 pt. Su altura normal es 60 pt y en altura compacta es 50 pt. La burbuja activa ocupa casi todo el ancho de su segmento. Las vistas decorativas se montan dentro del `UITabBar` y se ocultan con él al entrar al lector. Las raíces reservan el espacio de la parte flotante que sobresale. El material usa `UIBlurEffect(.systemChromeMaterial)`, un tinte adaptativo y borde discreto. Reduce Transparency desactiva el desenfoque y conserva una superficie opaca. La prueba de iOS debe confirmar alineación con los elementos nativos, contraste sobre tarjetas y seguridad de márgenes en rotación.

El SDK de Xcode 16.4 requiere esta alternativa. Para evaluar `UIGlassEffect`, usar una ejecución separada con Xcode 26, SDK y runtime de iOS 26 y disponibilidad comprobada, manteniendo el deployment target. Validar el binario ARM64 y Appetize por separado antes de cambiar el workflow habitual. [UIKit y Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/284/)

## Rendimiento y Escuchar

El registro histórico corresponde a una suite de capturas y sus mensajes pueden volcarse en lotes. Sirve para confirmar el entorno y el recorrido, sin separar tiempos de importación, render ni inicio audible. En V5.2 la medición en terminal se limita a pruebas de backend y validación estática.

| Ruta | Recorrido inspeccionado | Métrica o hipótesis |
| --- | --- | --- |
| Apertura e importación | `RootContainerViewController` muestra la identidad durante la apertura del almacén. Las pestañas se montan antes de iniciar la importación de la biblioteca predeterminada. | Los intervalos `Root to tabs ready` y `Bundled library import` quedan separados en Instruments. Se retiró la espera fija de la apertura previa. |
| Pestañas, carga y texto | `MargenTabBarController.layoutCapsule()` conserva el ancho nativo mientras no cambie. `ReaderViewController.viewDidLoad()` rodea la construcción y carga inicial con `Reader setup`. | Registrar tiempo al primer texto visible, desplazamiento en Scroll y coste de layout y memoria en Páginas. `Reading mode changed` marca el inicio del cambio. |
| Selección, hojas y guía | La guía reutiliza constraint y geometría; la búsqueda de la vista de texto se detiene en la primera coincidencia visible. La selección mantiene los rangos de UIKit. | Comparar Time Profiler y Core Animation durante selección, scroll con guía y presentación de hojas. |
| Voz del iPhone | `ReaderViewController.playBlockOnDevice` guarda la posición. `ParagraphSpeech.playOnDevice` configura `AVAudioSession`, construye la voz y llama a `speak`. | Medir en frío y caliente el guardado, la activación de audio y el sonido efectivo. El signpost cierra en el estado de reproducción/error de la interfaz, que puede preceder al sonido. |
| Deepgram por fragmento | `requestCloudSpeech` detecta idioma, divide y consulta la caché en MainActor antes de pedir consentimiento. Después `ParagraphSpeech.playDeepgram` comprueba caché y puede esperar al servidor. | `Audio cache preflight` mide la comprobación. `Audio command to playback state` comienza después del consentimiento. Separar servidor, red, decodificación y arranque audible. |
| Audio ya preparado | La ruta local inspecciona el caché y abre el primer chunk con `AVAudioPlayer`. La lectura y preparación de ese primer chunk pueden consumir tiempo de MainActor. | Comparar la primera reproducción en frío y repetición con red desactivada. |

La interfaz agrupa las publicaciones de audio de un ciclo de main, reconstruye controles solo al cambiar su estado y refresca los tiempos en sitio. Los signposts llevan etiquetas fijas, sin contenido de lectura, identificadores, credenciales ni valores privados.

**Para Emanuel.** `cloudPassageNeedsNetwork` y `ParagraphSpeech.playDeepgram` repiten idioma, segmentación y búsqueda de caché para una misma selección. `playOnDevice` activa la sesión de audio y `playDeepgram` carga datos y prepara el reproductor en MainActor. Son hipótesis sustentadas por el recorrido del código. Si Instruments confirma un coste relevante, conviene evaluar una representación de chunks reutilizable y trabajo de caché/decodificación fuera de main preservando cancelación, invalidez de caché, aislamiento y consentimiento. Pruebas sugeridas: caché completa sin red, falta de un chunk con consentimiento obligatorio, cancelación antes de audio, cambio de fragmento en curso y mismo resaltado al reproducir. La rama solo modifica el ciclo de actualización visual y la instrumentación.

En un iPhone o simulador autorizado, ejecutar Time Profiler, Points of Interest y Allocations con el mismo documento de ejemplo para V5.1 y V5.2. Repetir en frío y caliente y anotar mediana y p95 por recorrido. Registrar por separado primera respuesta visual, estado de reproducción y primer sonido audible. Medir Appetize por separado.

## Matriz funcional

| Flujo | Validación local o fixture | Prueba real pendiente |
| --- | --- | --- |
| Escuchar con voz del iPhone | Pruebas existentes de lector, controles y caché; dos capturas de estados mediante fixtures declarados. | En iPhone, oír inicio, pausar, reanudar, cambiar velocidad, detener y comprobar resaltado por palabra. Probar cambio de fragmento, error y recuperación. |
| Escuchar con Deepgram y audio del libro | Las pruebas backend interceptan solicitudes y validan el fragmento consentido. La galería offline muestra la pantalla y estados reproducibles. | En entorno autorizado, aceptar y rechazar el consentimiento, comprobar arranque, descarga, caché, errores y reintento. Preparar un libro y comprobar recuperación sin red. |
| Entender | La galería monta el lector y la selección y conserva las pruebas offline de geometría y respuestas simuladas. | Abrir Pista y Claro desde una selección real, cancelar o consentir, comparar original y Claro. En Explícalo tú, comprobar teclado, cita verificable, reintento y cancelación después del envío. |
| Repaso | La galería usa un intento guardado de prueba, con sección real, citas verificables y puntuación calculada. | Abrir documento y sección elegible, consentir, generar tres preguntas con el servicio, responder, revisar puntuación y citas, volver al fragmento y recuperar el intento guardado. |
| Cuenta y moderación | 71 pruebas backend, incluidas las transacciones de PostgreSQL y el rechazo de credenciales de aplicación en moderación. | Usar exclusivamente una cuenta de ensayo para inicio de sesión, revocación, estadísticas y moderación autorizada. |
| Accesibilidad | Comprobaciones XCTest previstas de Reduce Transparency, geometría con Dynamic Type y guía ajustable. | Revisar en un iPhone iOS 17.2 o posterior, con VoiceOver, rotación, Reduce Motion, selección nativa, teclado y contraste sobre contenido detrás de las pestañas. |

## Seguridad y evidencias

El encabezado Supabase conserva la clave publicable exclusivamente en `apikey`. El encabezado `Authorization` utiliza un token de sesión del usuario cuando corresponde. La configuración del backend de aplicación heredada de V5.1 debe revisarse con Emanuel antes de cualquier distribución conectada. El workflow offline vacía los cuatro ajustes de servicios y verifica el contenido del bundle. Moderación exige credenciales exclusivas del servidor.

Para la verificación conectada, Emanuel debe autorizar un proyecto y cuentas de ensayo, un backend HTTPS con acceso limitado y ámbitos de proveedores desechables. Guardar las credenciales privadas en ese entorno, aplicar migraciones únicamente en su base de ensayo y utilizar lecturas no privadas. Las capturas públicas y los artifacts permanecen offline.

| Modo | V5.1 | V5.2 previsto |
| --- | ---: | ---: |
| `ocr` | 1 PNG | 1 PNG |
| `visual` | 35 PNG | 43 PNG |
| `full` | 44 PNG | 52 PNG |
| `inspect` | Histórico | Extrae evidencias V5.2 cuando estén disponibles |

Las capturas de apertura, Inicio, Biblioteca, Repaso y los dos modos del lector conservan sus nombres. Las ocho incorporaciones cubren selección de Repaso, material opaco, Dynamic Type, Sepia, guía, selección contextual y los dos estados de audio de fixture. El menú nativo de selección y la latencia audible se validan en un dispositivo. Conserva `Margen-Appetize`, `Margen-Visual`, `Margen-XCTest`, el manifiesto y `BUILD-INFO.json`.

Tras autorización para publicar, ejecutar en el repositorio:

```bash
git push --no-follow-tags --set-upstream origin feat/sebastian-margen-v5-2
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v5-2 -f mode=visual
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v5-2 -f mode=full
```

Revisar primero el SHA y las capturas de `visual`. Ejecutar `full` sobre ese mismo SHA para obtener la suite y Appetize. Los modos `ocr` e `inspect` conservan el mismo nombre de workflow, e `inspect` requiere `-f source_run=<id>`.
