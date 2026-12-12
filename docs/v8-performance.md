# Rendimiento de Margen V8

## Trabajo que cambió

| Ruta | Evidencia en el código base | V8 y límite de la corrección |
| --- | --- | --- |
| Apertura y portada | La importación de la biblioteca empaquetada ya es asíncrona. Las cubiertas usan una caché de 8 MiB y generación local fuera del hilo principal. | Se conservó esa ruta. Las figuras del lector tienen un límite de 32 imágenes y 24 MiB. Las imágenes mayores se muestran sin entrar en esa caché. La lectura del encabezado de imagen y las medidas UIKit siguen en el hilo principal. |
| Primera lectura | El lector aplanaba repetidamente la ventana de párrafos en cada consulta y hacía una consulta inicial duplicada sin ancla. Las notificaciones de Core Data podían recargar por operaciones de otros documentos. | Se reutiliza la lista plana hasta que cambie la ventana, se carga el inicio una vez y se acotan las recargas al documento leído. Las publicaciones consecutivas se agrupan en la siguiente vuelta del hilo principal. El contenedor de la app usa la fusión automática configurada en Core Data; antes observaba todos los guardados y volvía a fusionarlos. El almacenamiento de la posición conserva el comportamiento existente. |
| Páginas y cambio de modo | Cada recomposición creaba el contenido visual de todas las páginas residentes, invalidaba por el mero cambio de modo y usaba retardos fijos para asentar Saltar/Páginas. | Se conserva la composición por ventana, preferencias y tamaño. Se montan como máximo cinco páginas de texto alrededor del viewport. Los saltos validan la tabla montada y el paginador aplica un destino sin publicar progreso durante el montaje. TextKit sigue en el hilo principal para medir tipografía real. |
| Importación y EPUB | Buscar un registro por identidad recorría entradas repetidamente. La extracción y el guardado por lotes ya usan los mecanismos del importador. | Se reutiliza un índice de identidad para las tandas. Los encabezados de EPUB usan una inspección XHTML adicional solo para capítulos acotados por tamaño, con caída a la clasificación anterior. Un cambio de tipo de documento, PDF escaneado o un EPUB fijo requiere una medición por separado. |
| Eliminación | El guardado de Core Data y el borrado de archivos/caché podían competir con la UI; además, una importación podía seguir escribiendo para el libro. | Se reserva el documento, se espera su importación y se confirma el borrado en una cola privada. La eliminación de archivos y la reconciliación de audio pasan fuera de main. Las operaciones en otros documentos conservan su disponibilidad. |
| Audio | El resaltado reemplazaba todo el texto atribuido en cada callback. En Deepgram se repetían segmentación, detección, preflight y consultas de disco. | Se actualizan solo atributos del rango anterior y el nuevo. Planificación y consulta de caché por pasaje tienen trabajo acotado fuera de la interfaz. La narración solicita el siguiente bloque al terminar y conserva hasta 40 bloques fuera de la ventana visual. |

## Eventos para capturar

| Tramo | Eventos y verificación |
| --- | --- |
| Apertura | Intervalo `Root to tabs ready`, comenzando desde lanzamiento frío de proceso. Separar la primera importación con `Bundled library import`. |
| Documento | `Reader setup` mide preparación síncrona. `First reading content laid out` indica layout con texto/página en la ventana. Verificar el primer cuadro que lo muestra con grabación de UI. |
| Importar | `Import document`, `Resume import`, `Save import batch` y `First import content saved`. La primera tanda puede contener una figura. |
| Página o modo | Intervalos `Compose visible reading window` y `Reading mode transition`. Este último incluye la transición visual cuando se permite movimiento. Anotar si se partió de una composición caliente y cuántas páginas se crearon. |
| Eliminar | Registrar interacción a «Eliminando…», desaparición de la fila tras confirmar Core Data y término de limpieza de archivos. Usar `Document deletion commit` y `Document deletion cleanup` junto al perfil de Core Data. |
| Audio | `Reader audio controls ready`, `Audio cache preflight`, `Audio command to playback state` y `Reader audio playing state`. Medir aparte el primer sonido audible con una grabación de pantalla y pista de audio o un micrófono externo sincronizado. Registrar permiso y tiempo de red por separado. |

## Metodología y presupuestos iniciales

Usar Instruments con Points of Interest, Time Profiler, Core Data Fetches, Allocations y Animation Hitches. Comparar V7 `f31f43e` y el SHA V8 en el mismo iPhone, iOS, categoría tipográfica, modo, batería y ruta de audio. Repetir luego en el iPhone más antiguo disponible y en el simulador ARM64 para comprobar geometría. Fijar tamaño y huella de cada archivo y conservar las dos configuraciones de caché por separado. Usar TXT corto y largo, EPUB propio o de dominio público y PDF digital. Añadir PDF grande y PDF escaneado como pruebas de estrés separadas. Ejecutar un mínimo de 20 muestras por combinación principal e informar p50, p95, peor caso y pasos que bloquearon main.

| Métrica | Objetivo inicial para contrastar en iPhone |
| --- | --- |
| Respuesta visual a toque | p95 ≤ 100 ms, incluyendo Escuchar y solicitar eliminación. |
| Inicio frío a pestañas interactivas | p95 ≤ 1.5 s sin contar disponibilidad de bibliotecas externas. Medir instalación nueva aparte. |
| Tap en documento importado a primera página | p95 ≤ 400 ms en caché caliente para documento corto, ≤ 900 ms en caché fría o documento largo ya importado. Medir la importación de archivos por separado. |
| Cambio Scroll/Páginas con ventana ya residente | p95 ≤ 300 ms caliente, ≤ 650 ms si se recompone. Informar el intervalo con y sin Reducir movimiento. |
| Confirmación de borrado a desaparición de fila | p95 ≤ 500 ms para un documento inactivo. Registrar la espera de cancelación y limpieza por separado para documentos activos o con mucho audio. |
| Primer audio audible | Medir Voz del iPhone fría y caliente, y archivo preparado en caché por separado. Objetivo p95 ≤ 800 ms para voz local caliente y ≤ 500 ms para un archivo local caliente. En Deepgram medir red, primer MP3 y primer audio con el entorno de ensayo y sin un objetivo fijo antes de la línea base. |
| Scroll y paso de página | Con desplazamiento y lectura simultáneos, buscar ausencia de hitches visibles y p95 de fotogramas ≤ 16.7 ms en dispositivo de 60 Hz. Registrar degradaciones por tema, tamaño y documento. |
| Memoria | Comparar pico y residente tras abrir/cerrar el mismo y distintos documentos 1, 5 y 10 veces. Objetivo inicial de crecimiento residual ≤ 20 MiB entre ciclos 5 y 10, sin atribuir a V8 cambios de memoria hasta comprobarlos. |

Linux verificó estructura del código, workflow y backend. Las mediciones cuantitativas antes/después, el audio audible, la contención y los hitches quedan pendientes de una ejecución en Apple. Las capturas nativas de V7 describen geometría y estados de prueba.
