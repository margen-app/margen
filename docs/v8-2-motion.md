# Movimiento de Reading Companion: Alive

| Evento real | Tratamiento | Alternativa y coste |
| --- | --- | --- |
| El almacenamiento termina de abrir | El overlay de la app desaparece en 160 ms sobre Inicio ya disponible. El launch screen de iOS sigue estático. | Con Reducir movimiento se retira de inmediato. El overlay no intercepta toques. No se añade espera ni se sustituye la animación de Villa. |
| Cambia el contexto de Margi | Disolvencia de 240 ms dentro del mismo UIImageView cuando cambia el recurso. | Asignación directa cuando la vista queda fuera de ventana, la app no está activa o Reducir movimiento está activado. Una pose por vista. |
| Se alcanzó un hito real de racha | Confirmación local discreta cerca de la racha. | El texto conserva el resultado. Se respeta la preferencia del sistema. No hay bucles decorativos ni confeti en pantalla completa. |
| El usuario cambia de destino | UIKit controla la transición en iOS 26 y el fallback actualiza una única selección en 17/18. | Contraste alto y Reducir transparencia refuerzan material y selección. El scroll y la lectura mantienen su posición. |
| Preparar, reconocer o reproducir | Indicador ligado al progreso real, ícono y texto de estado. | Cancelación, error y reanudación conservan sus controles. No se añaden tiempos ni progreso ficticios. |

Medir cambio de destino sobre listas largas, arranque frío y caliente y memoria de imágenes en iPhone. Los signposts de [V8](v8-performance.md) se conservan. Verificar que salida a segundo plano, gesto atrás, Dynamic Type y Reducir movimiento no dejen estados intermedios. Linux no mide UIKit ni audio en dispositivo.
