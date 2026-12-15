# Validación del módulo de Villa

## Alcance

Se migraron editor y detalle de nota, visor de imagen, página PDF, búsqueda,
contenidos y narración. El lector abre sus escenas mediante creadores tipados.
Los inicializadores anteriores siguen disponibles para las rutas de prueba.

## Evidencia ejecutada

| Commit | Entorno y ejecución | Resultado |
| --- | --- | --- |
| c6898a7 | Xcode 16.4, iPhone 16 Pro, iOS 18.5. [Full del PR](https://github.com/margen-app/margen/actions/runs/49639808243) | Compilación aprobada. Las 8 pruebas nuevas de Villa pasaron. Batería global de 223/224, con fallo en IntegratedOfflineCaptureTests.testCaptureRepaso, TabGeometryTests.swift:2707. Se generaron 95/95 capturas. |
| c6898a7 | Node y PostgreSQL en la misma ejecución | 72/72 aprobadas, cero omitidas. |
| 50af294 | Xcode 26.6, SDK/iOS 26.5, iPhone 17 Pro. [Reader experience](https://github.com/margen-app/margen/actions/runs/49643135205) | Compilación aprobada. Las 8 pruebas de Villa pasaron. Total 110/111, con fallo en RepasoViewTests.testRepasoGenerationFailureLeavesARetryAction, línea 290. Las referencias nuevas de símbolos no generaron los avisos anteriores. |
| 1eb65e7 | [Validación final de Villa](https://github.com/margen-app/margen/actions/runs/49645717226) | Aprobada. Compilación y 36/36 pruebas, incluidas 9/9 de Villa, además de navegación, anotaciones y Folio. iPhone 17 Pro, Xcode 26.6, iOS 26.5. Artefacto 16929472272. |

Los dos fallos de Repaso proceden de pruebas y pantallas que no se modificaron
en esta entrega. No se afirma que sean fallos preexistentes sin reproducir
la base. Se conservan para diagnóstico conjunto y no se alteran las pruebas
para hacer pasar el PR.

## Correcciones realizadas

- Guardar desactiva el botón y bloquea una segunda devolución del texto.
- El detalle comprueba canLocateQuote antes de devolver el salto.
- Los creadores proporcionan las dependencias al inicializador coder.
- La última nota eliminada actualiza también el estado vacío de Contenidos.
- Las imágenes de los símbolos de búsqueda y lista declaran el catálogo del sistema.
- Los controles de cierre se declaran en Interface Builder.

## Revisión visual

Se descargó el artefacto 16927312984 del primer full, build 107.1, para inspeccionar
nota, búsqueda oscura, índice, PDF original y Folio. Las capturas corresponden a
fixtures de XCTest en iOS 18.5. La galería completa no acredita una comparación
píxel a píxel ni una aprobación de todos los estados.

## Pendiente para aceptación conjunta

Abrir y editar los cinco Storyboards en Interface Builder. Completar los
recorridos manuales de guardar, cancelar y eliminar con el teclado visible.
Revisar VoiceOver en dispositivo y los estados a texto grande. Comprobar el
resultado del modo full antes de fusionar. La entrega permanece en el PR #25
en borrador. No se modificaron servicios, Core Data, OCR ni proveedores.
