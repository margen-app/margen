---
name: margen-character-design
description: Diseña y audita la identidad visual de Margi, sus poses oficiales, tamaños de uso, transparencia y papel en los estados reales de Margen.
---

# Diseño de Margi

Parte de la referencia oficial de la [Character Bible](../../../docs/v8-2-margi-character-bible.md) y verifica el inventario y las huellas en [Recursos de Margi](../../../docs/v8-2-margi-assets.md). Usa Figma para comprobar composición y compara alfa, perfil y dimensiones con Pillow o ImageMagick. Si el encargo requiere una variante nueva, usa ImageGen con permiso aplicable y la referencia oficial directa.

1. Vincula cada pose a un estado real. Revisa Reading y las trece poses disponibles antes de generar. Para recuperar una pose histórica, identifica la captura, el SHA y el recurso que la produjo. La dirección aprobada de V8.3 usa Reading en Inicio con y sin posición guardada.
2. Compara figura completa, versión compacta para marca y símbolo simplificado en sus tamaños de destino. Conserva los rasgos de la Character Bible y revisa el borde y la sombra sobre crema y negro. Respeta las proporciones y la apariencia original. Un concepto para cabecera no autoriza reemplazar el AppIcon ni un recurso de producción.
3. Evalúa Listening dentro de los reproductores compacto y expandido. Verifica primero si ayuda a reconocer la experiencia y si permanece legible. Conserva jerarquía, texto, consentimiento y área táctil. Si compite con controles o contenido, compara una variante compacta sin ilustración. En otros flujos, la pose acompaña una acción o un resultado comprobable.

**Evidencia.** Entrega una matriz pose–estado–recurso, comparaciones a tamaño real en ambos modos y una hoja de contacto. Para recursos nuevos, registra procedencia, huellas, formato y perfil de color. Usa `docs/v8-3-margi-system.md` para el sistema de V8.3.

La [coordinadora](../margen-product-design/SKILL.md) fija el alcance de las exploraciones. Consulta [dirección artística](../margen-art-direction/SKILL.md) para integrar el personaje y [accesibilidad](../margen-accessibility-review/SKILL.md) para su tratamiento semántico.

## Poses y gestos de Villa

Distingue el personaje completo, el rostro compacto, el símbolo simplificado y los estudios separados de AppIcon. Reutiliza Reading y las trece poses inventariadas. Busca llamadas reales a `MargiView` y distingue una pose funcional de una reservada como Sleeping. Evalúa el papel de Margi en Inicio, Biblioteca, Importación, Narración, Entender, Repaso, OCR y recuperación según el valor de cada escena y su espacio.

Compara Reading y las poses existentes con Saludo, Hojeando, Celebración de racha, Pensando y Escuchando. Conserva el ZIP, los originales y las maestras. Comprueba iluminación, proporciones, volumen, punto de apoyo, bordes y sombras a tamaño lógico sobre crema y negro. Conserva la pose que informa del estado durante toda la interacción. Una reacción decorativa breve puede devolver al mismo personaje o vivir junto a la escena sin interrumpir la acción.

Consulta la [matriz de personaje y eventos](../../../docs/v8-3-margi-animation-system.md) para recuperar el caso de uso, tamaño, fuente y alternativa accesible antes de generar recursos.

## Identidad y poses en producción

Conserva el rostro compacto en la cabecera con nombre textual Margen y deja Signature para destinos. En Inicio mantén Reading en claro y oscuro. Reserva Resume, Resting y Sleeping hasta que exista el contexto correspondiente. Usa el recurso original, callbacks reales y prioridad de lectura. La evaluación de un PNG o la maqueta no reemplaza la captura UIKit del SHA candidato.
