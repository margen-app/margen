---
name: margen-motion-design
description: Especifica y revisa movimiento de Margen en transiciones, gestos, cambios de estado y entradas de Margi, con alternativas accesibles y evidencia temporal.
---

# Movimiento de Margen

Parte del [sistema Alive](../../../docs/v8-2-motion.md), de los [signposts de rendimiento](../../../docs/v8-performance.md) y de las [guías de Apple sobre movimiento](https://developer.apple.com/design/human-interface-guidelines/motion). Usa el prototipo autorizado de Figma para iterar. Playwright puede comprobar un prototipo web y FFmpeg permite extraer fotogramas con su tiempo. Usa UIKit en entorno Apple para verificar transición y coste de la implementación cuando corresponda.

1. Para cada evento registra desencadenante, estado inicial y final, elementos, duración propuesta, curva, posibilidad de interrumpir o invertir y respuesta con Reducir movimiento. Acota la transición al elemento que cambió. El resultado y los controles deben estar disponibles aunque se interrumpa el movimiento.
2. Conserva gestos nativos, navegación, selección, foco, posición de lectura y señales de audio. Prueba repetición rápida, gesto atrás, salida a segundo plano y cambios de apariencia. Vincula preparación, carga y avance al evento real. Evita bucles decorativos, esperas añadidas y animación de personaje articulada que el recurso disponible no pueda sostener. Respeta la animación oficial de Villa.
3. Compara la variación propuesta con su alternativa inmediata o con disolvencia breve, según el caso. Mide arranque y desplazamiento, FPS o memoria solo cuando la plataforma y el caso permitan obtenerlos. Vincula el dato al método y al entorno.

**Evidencia.** Entrega guion por interacción, vínculo de prototipo, secuencia de fotogramas con marcas de tiempo y sus alternativas de accesibilidad. En V8.3, documenta la especificación y las mediciones pendientes en `docs/v8-3-motion.md`.

La [coordinadora](../margen-product-design/SKILL.md) valida el alcance. Contrasta implementación con [diseño nativo](../margen-native-ios-design/SKILL.md) y los resultados con [auditoría visual](../margen-visual-qa/SKILL.md).

## Activación y duración de los gestos oficiales

- Saludo una vez por sesión visible de Inicio. Reading conserva su lugar y vuelve al concluir.
- Hojeando acompaña la preparación visible de un documento durante una importación real, una vez por trabajo. Cede si llegan resultados, termina o se cancela el trabajo. Un libro listo abre por la ruta inmediata y Curl sigue el gesto de lectura.
- Celebración responde a un hito confirmado y deduplicado por el servicio de racha. El historial y el progreso están disponibles inmediatamente.
- Pensando se activa cuando comienza una solicitud de Pista con consentimiento. Fin, error y cancelación mandan sobre el gesto. La pose Thinking y el estado textual continúan si queda trabajo pendiente.
- Escuchando empieza con el inicio efectivo del motor de voz. Gestiona pausa, error, fin y cambio de escena. Conserva Listening estático y las áreas táctiles del compacto.

Prueba archivos de Villa originales en claro y oscuro, sin rediseñarlos para cuadrar una transición. Mantén una pasada y una capa decorativa activa como máximo por escena. Detén y libera reproductor, buffers y reloj al perder la escena o activar Reducir movimiento. La alternativa accesible conserva pose, texto y controles y no añade anuncios a VoiceOver. Elige un formato de distribución por gesto. Ajusta tamaño de archivos y cantidad de superficies decodificadas antes de perfilar en iPhone. Documenta runtime, RAM, latencia y coste de abrir, importar, paginar, hacer scroll y reproducir audio. Consulta el [plan de integración](../../../docs/v8-3-animation-integration-plan.md).

## Gestos nativos de Villa

Verifica el hash de las maestras antes de derivar recursos y registra fotogramas, cadencia, tamaño y formato. Con ImageIO, decodifica por índices fuera del actor principal, limita las superficies residentes y conserva la pose estática en la cancelación. Espera a que la escena esté activa. Prioriza el hito confirmado cuando coincide con el saludo y deduplica por sesión o trabajo según su evento. Comprueba Reducir movimiento, segundo plano y regreso, y perfila scroll y apertura en dispositivo. Consulta [la matriz nativa](../../../docs/v8-3-native-implementation.md).
