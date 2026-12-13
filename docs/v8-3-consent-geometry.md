# Geometría del consentimiento de Explícalo tú

El [build 79.1](https://github.com/margen-app/margen/actions/runs/49050460113) compiló `4740e04` en Xcode 16.4 y ejecutó 97 XCTest en iOS 18.5. La única aserción fallida fue la de visibilidad del marco completo del `UISwitch` tras llamar a `scrollRectToVisible` en `TabGeometryTests.swift:707`. La fila ya contenía el marco del interruptor. El registro no especificó el ancho, los insets ni los marcos que intervinieron. E10 pertenece al consentimiento independiente de Repaso y pasó esa ejecución.

## Diagnóstico y cobertura

- La prueba en ventana raíz conserva los tres tamaños de 320, 375 y 430 pt, sus categorías Dynamic Type y el desplazamiento original. Registra si la comparación inmediata histórica reproduce el fallo. Después materializa el layout pendiente, vuelve a convertir el marco y exige la misma contención con la tolerancia previa de 1 pt.
- Las líneas `[ConsentGeometry]` identifican los tamaños, la presentación, los detents, el teclado, el viewport, el offset y los marcos de fila e interruptor. Registran ambigüedad y número de restricciones requeridas que afectan el interruptor. Para restricciones insatisfechas se consulta también el diagnóstico nativo de Auto Layout. Se guardan claves y posiciones de animación relevantes, antes y después de desplazar.
- Una prueba adicional presenta el controlador como hoja UIKit con detents medio y grande en una escena activa. Comprueba el camino animado y el de Reducir movimiento mediante el mismo resolver de preferencias que usa el controlador. La prueba espera condiciones de geometría y teclado observables. Verifica texto de consentimiento completo, hit-testing de interruptor y botón, envío condicionado al borrador y consentimiento, revocación y conservación del borrador. Se comprueba la llegada al botón con el teclado abierto y cerrado. El hit-testing valida entrega de interacción en UIKit sin enviar una solicitud a un servicio.
- La activación y la acción de envío comparten la validación del borrador. El texto vacío o superior al límite existente de ReaderAPI no habilita el envío. La prueba usa una API sin configurar.

La coordinación de expansión de hoja y desplazamiento sigue siendo una hipótesis para el fallo histórico. La matriz incluye el mismo fixture en raíz y una hoja presentada para distinguir esos recorridos. El resultado y los marcos deben atribuirse al SHA y runtime efectivamente ejecutados.

[Pruebas UIKit](../MargenTests/TabGeometryTests.swift) · [Controlador](../Margen/Views/ParagraphHelpViewController.swift) · [Auditoría E01–E16](v8-issues.md)
