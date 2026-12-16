# Validación nativa de Cristopher · 2026-12-15

## Resultado actual

**Suite XCTest completa: 219/219 aprobadas; galería actual: 95/95 PNG.** El
candidato local se ejecutó sin firma ni configuración de API o cuenta, en
iPhone 17 Pro Simulator con iOS 27.2, SDK 27.2 y Xcode 27.2 (27B52), arm64.
Se reutilizó DerivedData. El resultado, log, adjuntos y mapa de entradas están
en `/Users/cristopherarias/Documents/Dev/margen-validacion-cristopher-20261215/worker-coordination/finish-resume-01/`.

La prueba de captura recorre Inicio → Continuar → Lector desde una posición
guardada en un almacén aislado. Su fixture en memoria reduce el TXT de prueba a
un párrafo para controlar el primer cuadro y las acciones; no representa una
comparación de fidelidad de libro largo. El PNG de scroll contiene el texto y
no está vacío. En la captura de `drawHierarchy` se aprecia un posible recorte
de los últimos caracteres en algunos finales de línea; por ello se conserva
como evidencia de fixture, no como aprobación de composición para documentos
largos. La captura independiente de Main → Inicio → Lector, y la captura del
candidato ya instalado con un pasaje real de Don Quijote, muestran texto
legible. La identidad de binarios del último registro de app corresponde al
candidato compilado en ese momento; no sustituye las capturas del XCTest final.

El conjunto completo incluye las pruebas actuales de importación EPUB, PDF y
TXT, documentos largos, páginas, anclas, posición y navegación. Se ejecutaron
sin cambios ni exclusiones. El resumen de `02-full.xcresult` informa 219
aprobadas, 0 fallidas y 0 omitidas. Los modos de scroll y páginas están en la
galería. La suite emitió además una advertencia del runtime sobre inversión de
prioridad de hilos; no produjo fallos.

## Evidencia

| Comprobación | Resultado y límite |
| --- | --- |
| Main → Inicio → Lector | Pasó; el primer PNG contiene texto y mantiene el retorno de navegación. |
| Inicio → Continuar → Lector integrado | Pasó con primer párrafo visible, ancla guardada, selección, acciones y modos. Fixture TXT acotado en el almacén temporal del test. |
| Formatos y documento extenso | Pasaron en la suite completa: EPUB, PDF digital, TXT, páginas y posición. |
| Suite actual | 219/219; `02-full.xcresult`, salida `02-full.log`. |
| Galería | 95/95 PNG exportados del mismo resultado; ver `02-gallery/MANIFEST.json`. |
| Storyboards y XIB | 10 + 10 parseados como XML; no se encontraron IDs duplicados ni destinos de conexión ausentes. |
| Cambios posteriores al inicio de esta continuación | Ninguno en las 178 entradas del mapa de entrada; documentación y manifiesto nuevos se añadieron tras XCTest. |

Se revisaron a tamaño nativo Inicio, Biblioteca, Lector, Ajustes, Ayuda,
Audio, OCR, Repaso y controles de selección. Los PNG coincidentes de escenas
sin cambio visual son byte a byte iguales a la referencia `d3a3aba`, incluidos
Inicio oscuro vacío, páginas, guía de línea y Ayuda sin enviar. La galería
conserva esa comparación en `/Users/cristopherarias/Documents/Dev/margen-validacion-cristopher-20261215/reference-original/`.
La captura integrada usa ahora un TXT de un párrafo, mientras la imagen de
referencia proviene de otro estado de lectura; esa pareja no se presenta como
comparación equivalente. La fila de selección tiene su propia captura y
conserva el fragmento. El estado OCR es una fixture anterior al reconocimiento;
no acredita OCR ejecutado.

El mapa de hashes SHA-256 de las entradas compiladas está en
`candidate-inputs.sha256.json`; el registro de ejecución es
`report.json`. El simulador y el directorio DerivedData no se borraron. No se
modificaron datos personales ni se hizo commit, push o cambio remoto.

## Revisión visual resumida

- Inicio y Biblioteca mantienen títulos, portadas, acciones y jerarquía; el
  botón Continuar cabe en las escenas de 402 pt revisadas.
- Lector conserva contraste y controles nativos de navegación. La captura
  acotada de scroll muestra el texto, pero el borde de algunos renglones en
  `drawHierarchy` merece una captura humana del mismo contenido antes de usarla
  como aprobación de composición.
- Ayuda conserva visible el fragmento original y deja `Explícalo tú` opcional.
  Audio explica el envío antes de ofrecer preparación. OCR muestra el paso
  local antes de reconocer. Repaso vacío orienta a abrir un texto.
- Los estados oscuros y la guía de línea revisados coinciden exactamente con
  la referencia. Esta revisión es técnica y visual acotada, no aprobación
  humana de diseño.

## Límites de verificación

No se comprobó iPhone físico, VoiceOver, Reducir movimiento con hardware,
audio audible, proveedores reales ni runtimes iOS 17, 18 o 26. La captura
archivada de la app instalada muestra el candidato de esa instalación y un
pasaje de lectura normal; no se repitió su instalación durante este cierre.
La prueba de lectura digital PDF no acredita OCR de páginas escaneadas. No se
infiere funcionamiento de red a partir de fixtures offline.

La identidad validada del candidato se define por el mapa SHA-256
`candidate-inputs.sha256.json` (168 entradas) sobre `d3a3abad93c93ed1e93a2505f9d9fe3aa6144385`.
Ese contenido se publicó después de la validación en la rama
`codex/cristopher-storyboards` y el PR #27, sin cambios de código entre la
medición y el commit. `candidato-cristopher.json` es una instantánea anterior
del candidato y no describe el árbol fusionado.

## Publicación

La validación se hizo sobre el árbol local sin commit. Después se agrupó el
mismo contenido en commits por propósito y se publicó en el PR #27. Un commit
posterior solo añade esta nota; no modifica fuentes, recursos ni pruebas.
