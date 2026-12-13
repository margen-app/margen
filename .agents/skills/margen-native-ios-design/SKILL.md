---
name: margen-native-ios-design
description: Especifica componentes editables y recorridos de Margen que se puedan implementar en UIKit. Úsala para navegación, Liquid Glass, lector, reproductores y entrega nativa.
---

# Diseño nativo iOS de Margen

Parte de la [guía de navegación](../../../docs/v8-2-liquid-glass.md), la [arquitectura del lector](../../../docs/v8-reader-architecture.md) y las [guías de Apple para Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass). Usa las herramientas y skills oficiales de Figma en el archivo autorizado. Contrasta cada control con el código y los contratos de Margen antes de describirlo como implementable.

1. Modela cada recorrido con componentes editables, Auto Layout, variables y estados de contenido y error. Especifica jerarquía de UIKit, restricciones, área segura y respuesta a cambios de tamaño. Conserva Storyboards, las pilas existentes, el deployment target iOS 17.0 y los contratos que registra la [coordinadora](../margen-product-design/SKILL.md).
2. Especifica tab bar y selección de UIKit en iOS 26 con SDK 26. En iOS 17/18 usa una sola selección y el material de compatibilidad. Prueba el contenido bajo la barra, el último elemento y el retorno al libro. Etiqueta como aproximación cualquier representación de Liquid Glass en Figma y reserva la aceptación óptica para UIKit en iOS 26.
3. En Narración, revisa el [contrato de audio](../../../docs/v8-audio.md) y sus implementaciones. Distingue voz local continua, audio del fragmento y preparación del documento con su propio permiso. Usa tiempos y búsqueda solo donde estén disponibles. Conserva el alcance del consentimiento, la preferencia de seguimiento, el ancla y el regreso al texto. Marca expresamente cualquier función futura.

**Evidencia.** Entrega componentes y estados editables, un mapa componente → clase o API y una matriz de controles por proveedor y plataforma. Anota la verificación en macOS para comportamiento, SDK y runtime. Ante una diferencia de geometría, registra montaje, insets, marcos convertidos y estado del layout. Contrasta la ventana raíz con una hoja UIKit y separa hit-testing de foco VoiceOver. Usa `docs/v8-3-native-handoff.md`, `docs/v8-3-design-system.md` y `docs/v8-3-narration-design.md` según el alcance. El [protocolo de verificación](../../../docs/v8-2-verification.md) orienta la comprobación nativa.

Consulta la dirección aprobada y el [estado del candidato](../../../docs/v8-3-native-implementation.md#estado-del-candidato) antes de implementar o validar. Pasa los estados a [accesibilidad](../margen-accessibility-review/SKILL.md) y los prototipos de transición a [movimiento](../margen-motion-design/SKILL.md).

## Hojas y desplazamiento del editor

Distingue el controlador que se presentó de los objetos de presentación que UIKit permite configurar. `animateChanges` resuelve el layout de la hoja y sus subvistas antes de retornar. El delegate del detent solo informa cambios iniciados por el usuario. Para aislar desplazamientos competidores, registra `isScrollAnimating` desde iOS 17.4 junto a insets, altura de contenido y marcos en coordenadas del viewport. [Caso documentado](../../../docs/v8-3-consent-geometry.md#desplazamiento-y-presentación)
