---
name: margen-visual-qa
description: Audita de forma independiente pantallas y comparativas de Margen. Úsala para detectar defectos de composición, recortes, contraste visual y discrepancias de evidencia.
---

# Auditoría visual de Margen

Usa [Criterios y evidencia](../margen-product-design/references/criterios-y-evidencia.md) como protocolo compartido y [la matriz de verificación](../../../docs/v8-2-verification.md) para recuperar fuentes, builds y estados. Usa Pillow o ImageMagick para hojas de contacto, recortes y comprobación gráfica. Consulta las herramientas y sus límites en [infraestructura de diseño](../../../docs/v8-3-design-infrastructure.md).

1. Emite una primera crítica con la especificación, el recorrido y sus archivos originales. Confronta piezas en el mismo estado, contenido, ancho y apariencia. Conserva el original para revisar al 100 % y normaliza perfil de color en copias solo cuando la comparación lo requiera. Anota diferencias de encuadre, escala y fuente.
2. Identifica problemas concretos de lectura o uso. Revisa jerarquía, personalidad por pantalla, posición del personaje, familia de iconos, material, legibilidad y recortes. Describe qué elemento falla, en qué condición y qué cambiaría el resultado. Usa la prueba de retirar elementos decorativos para detectar tarjetas o capas que compiten con el texto.
3. Devuelve una lista priorizada con reproducción y criterio de cierre. Contrasta la corrección con la misma muestra. Resume lo comprobado y lo pendiente según la evidencia disponible. Un prototipo obtiene revisión de diseño. Para aprobar visualmente una implementación hacen falta revisión humana y capturas del SHA candidato.

**Evidencia.** Registra hallazgo, impacto, severidad, origen, estado, ancho y apariencia, PNG original y recorte anotado. Incluye build, SHA, SDK y runtime si es nativo. Comprueba el manifiesto y el artefacto. El total previsto y los PNG recuperados pueden diferir. Usa la evidencia ya obtenida para el mismo SHA, entorno y recorrido antes de programar otra ejecución. Etiqueta si la muestra es concepto, prototipo, fixture, captura nativa archivada o evidencia candidata. Usa `docs/v8-3-visual-review.md` para la auditoría V8.3.

Reporta criterio y evidencia a la [coordinadora](../margen-product-design/SKILL.md). Deriva impacto semántico y táctil a [accesibilidad](../margen-accessibility-review/SKILL.md) y dudas de material a [diseño nativo](../margen-native-ios-design/SKILL.md).

Para un defecto de scroll en una hoja, registra el ancho real medido y el montaje que generó la evidencia. Identifica la ventana raíz sintética, la hoja directa o la hoja con navegación. Registra por separado contención con insets, hit-testing y comprobación de VoiceOver. [Ejemplo de matriz](../../../docs/v8-3-consent-geometry.md#cobertura-y-comprobación-pendiente)
