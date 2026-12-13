---
name: margen-accessibility-review
description: Revisa el acceso visual, táctil y semántico en Margen. Úsala para VoiceOver, Dynamic Type, teclado, contraste, áreas táctiles y preferencias del sistema.
---

# Accesibilidad de Margen

Usa las [guías de Apple](https://developer.apple.com/design/human-interface-guidelines/accessibility) y la [matriz de Margen](../../../docs/v8-2-verification.md). En diseño inspecciona tamaños, fondos, estados y secuencia de foco prevista. Usa Accessibility Inspector y VoiceOver en el entorno Apple disponible para comprobar su comportamiento. Las comprobaciones con Playwright cubren el prototipo web que se ejecutó.

1. Recorre tareas completas. Comprueba nombre, valor, estado, acción, orden y retorno del foco. En UIKit, verifica que VoiceOver alcance y accione el control expuesto por la jerarquía. Una propiedad de la vista, una etiqueta y un hit-test describen aspectos distintos. [Caso de Explícalo tú](../../../docs/v8-3-consent-geometry.md) Conserva consentimiento explícito y sus instrucciones. Excluye a Margi de VoiceOver cuando sea decorativo y expresa con texto la información que comunique un estado.
2. Examina 320, 375, 390, 393, 402 y 430 pt según el recorrido, categorías de accesibilidad, paisaje y teclado cuando correspondan. Verifica que el texto envuelva, que se pueda desplazar hasta los controles y que los objetivos táctiles relevantes alcancen 44 × 44 pt. Permite composición vertical cuando preserve mejor lectura y operación.
3. Mide contraste sobre el fondo efectivo, también con contenido bajo superficies translúcidas. Usa 4,5:1 para texto común y 3:1 en los casos aplicables de texto grande o señales funcionales. Comprueba Claro, Oscuro y Sepia donde toque, Contraste alto, Reducir transparencia y Reducir movimiento. Incluye etiquetas, iconos o forma para comunicar selección y error junto con el color. [Contraste de texto](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html) · [Contraste no textual](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html)

**Evidencia.** Entrega la matriz tarea–entorno–preferencia–resultado con evidencia y pasos de repetición. Distingue inspección de Figma, contraste calculado, comprobación con VoiceOver o teclado y funciones pendientes de prueba nativa. Adjunta ratios y colores efectivos cuando mida contraste.

Comparte con [diseño nativo](../margen-native-ios-design/SKILL.md) los cambios de layout o semántica y con [movimiento](../margen-motion-design/SKILL.md) sus alternativas, siguiendo la revisión previa de la [coordinadora](../margen-product-design/SKILL.md).

## Interruptores nativos en una fila agrupada

Distingue la propiedad de la vista, la lista de elementos accesibles que expone la fila y el foco que recibe VoiceOver. Registra nombre completo, rol, cambio de valor, acción y orden entre controles. Para agrandar el área táctil sin escalar el switch, comprueba el hit-test del margen y prueba la activación asistida por separado. La aceptación con VoiceOver se registra en Apple. [Caso documentado](../../../docs/v8-3-consent-geometry.md#accesibilidad-y-consentimiento)
