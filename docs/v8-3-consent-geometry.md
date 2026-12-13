# Geometría del consentimiento de Explícalo tú

El [build 79.1](https://github.com/margen-app/margen/actions/runs/49050460113) compiló `4740e04` en Xcode 16.4 y ejecutó 97 XCTest en iOS 18.5. La única aserción fallida fue la de visibilidad del marco completo del `UISwitch` tras llamar a `scrollRectToVisible` en `TabGeometryTests.swift:707`. La fila ya contenía el marco del interruptor. El registro no especificó el ancho, los insets ni los marcos que intervinieron. E10 pertenece al consentimiento independiente de Repaso y pasó esa ejecución.

## Diagnóstico y cobertura

- La prueba en ventana raíz conserva los tres tamaños de 320, 375 y 430 pt, sus categorías Dynamic Type y el desplazamiento original. Registra si la comparación inmediata histórica reproduce el fallo. Después materializa el layout pendiente, vuelve a convertir el marco y exige la misma contención con la tolerancia previa de 1 pt.
- Las líneas `[ConsentGeometry]` identifican los tamaños, la presentación, los detents, el teclado, el viewport, el offset y los marcos de fila e interruptor. Registran ambigüedad y número de restricciones requeridas que afectan el interruptor. Para restricciones insatisfechas se consulta también el diagnóstico nativo de Auto Layout. Se guardan claves y posiciones de animación relevantes, antes y después de desplazar.
- Una prueba adicional presenta el controlador como hoja UIKit con detents medio y grande en una escena activa. Comprueba el camino animado y el de Reducir movimiento mediante el mismo resolver de preferencias que usa el controlador. La prueba espera condiciones de geometría y teclado observables. Verifica texto de consentimiento completo, hit-testing de interruptor y botón, envío condicionado al borrador y consentimiento, revocación y conservación del borrador. Se comprueba la llegada al botón con el teclado abierto y cerrado. El hit-testing valida entrega de interacción en UIKit sin enviar una solicitud a un servicio.
- La activación y la acción de envío comparten la validación del borrador. El texto vacío o superior al límite existente de ReaderAPI no habilita el envío. La prueba usa una API sin configurar.

La coordinación de expansión de hoja y desplazamiento sigue siendo una hipótesis para el fallo histórico. La matriz incluye el mismo fixture en raíz y una hoja presentada para distinguir esos recorridos. El resultado y los marcos deben atribuirse al SHA y runtime efectivamente ejecutados.

## Resultado del build 80.1

[Reader Experience](https://github.com/margen-app/margen/actions/runs/49053564741) compiló `1cc30d185089ddf3ac74e9d3f20ecee2b102b76d` con Xcode 16.4 y ejecutó 98 métodos en un iPhone 16 Pro simulado con iOS 18.5. Aprobó 96. Los dos métodos fallidos de `TabGeometryTests` acumularon siete aserciones. `testExplanationConsentFitsAtCompactAndAccessibleWidths` registró cinco y `testExplanationConsentIsReachableInPresentedSheetWithAndWithoutKeyboard` registró dos.

| Montaje y Dynamic Type | Viewport | Resultado de desplazamiento |
| --- | --- | --- |
| Raíz · 320 pt · `large` | 320 × 798 pt | Interruptor completo inmediatamente y tras el layout. |
| Raíz · 375 pt · `large` | 375 × 798 pt | Interruptor completo inmediatamente y tras el layout. |
| Raíz · 430 pt · `accessibilityExtraExtraExtraLarge` | 430 × 798 pt | `scrollRectToVisible` dejó `contentOffset.y = 0`. El marco del switch ocupa y = 1444–1475 pt de un contenido de 1600 pt. Hace falta un offset de al menos 677 pt, dentro del rango disponible hasta 802 pt. La visibilidad y el hit-test fallaron tras materializar el layout y reconvertir el marco. |
| Hoja real · 402 pt · `large` y tamaño máximo con Reducir movimiento | 402 × 768 pt sin teclado, 402 × 466 pt con teclado | Detent medio al presentar y grande al seleccionar la herramienta. El switch y Enviar superaron hit-testing de UIKit con el teclado abierto y cerrado. También pasaron el consentimiento desactivado inicialmente, la validación del borrador, la revocación y la conservación del texto. |

La traza de 430 pt muestra insets en cero, fila `(20, 1208, 390, 267)` y switch `(22, 1444, 51, 31)` en coordenadas del scroll. No registró ambigüedad ni animaciones activas en esa muestra. La etiqueta de accesibilidad estaba presente. La aserción nueva sobre `UISwitch.isAccessibilityElement` devolvió `false` en las cinco configuraciones, incluidas las dos modales. Hace falta comprobar el árbol de accesibilidad y el foco de VoiceOver. La hoja real se probó a 402 pt. Sigue por aislar la causa de que el fixture raíz a 430 pt no aplique el desplazamiento y por reproducir ese ancho en una hoja presentada.

El diagnóstico descargado confirma cero XCTest omitidos dentro de esta selección. E10 de Repaso y E12 de márgenes aprobaron. El modo no exigía PNG, omitió el backend y no exportó Appetize. La hoja a 402 pt acredita geometría en ese montaje. Quedan por comprobar el alcance semántico del control, VoiceOver y el desplazamiento modal a 430 pt. [Artefactos del build 80.1](https://github.com/margen-app/margen/actions/runs/49053564741#artifacts) · [Orden de validación](v8-3-native-implementation.md#orden-de-validación-pendiente)

[Pruebas UIKit](../MargenTests/TabGeometryTests.swift) · [Controlador](../Margen/Views/ParagraphHelpViewController.swift) · [Auditoría E01–E16](v8-issues.md)
