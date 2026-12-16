# Borradores y evidencia revisada

Esta revisión del 15 de diciembre de 2026 identifica el material publicado por
Sebas y cómo reutilizarlo. Los enlaces fijan el commit para que una actualización
posterior de la rama no cambie la referencia del equipo.

## Procedencia y descarga

La base de desarrollo sigue en `main` con `9a91be3`. El commit
[`db3cdfb`](https://github.com/margen-app/margen/commit/db3cdfbe87358cd338bee3b03697ecdef703ba68)
añade cinco archivos de transferencia en la rama
`feat/sebastian-margen-v8-experience`. No modifica el código de la app y aún
no está en `main` al momento de esta revisión.

| Integrante | Paquete publicado | Material visual recuperado |
| --- | --- | --- |
| Sebas | [Margen-Sebas-borradores.zip](https://github.com/margen-app/margen/blob/db3cdfbe87358cd338bee3b03697ecdef703ba68/borradores-refactorizacion/Margen-Sebas-borradores.zip) | 9 recursos de interfaz y 12 colores |
| Villa | [Margen-Villa-borradores.zip](https://github.com/margen-app/margen/blob/db3cdfbe87358cd338bee3b03697ecdef703ba68/borradores-refactorizacion/Margen-Villa-borradores.zip) | 8 XIB, incluyendo celda compartida |
| Cristopher | [Margen-Cristopher-borradores.zip](https://github.com/margen-app/margen/blob/db3cdfbe87358cd338bee3b03697ecdef703ba68/borradores-refactorizacion/Margen-Cristopher-borradores.zip) | 2 storyboards y 3 XIB, más referencia histórica de Main |

Leer el [acuerdo de transferencia](https://github.com/margen-app/margen/blob/db3cdfbe87358cd338bee3b03697ecdef703ba68/borradores-refactorizacion/Integracion-oficial.md)
y el [manifiesto de ZIP](https://github.com/margen-app/margen/blob/db3cdfbe87358cd338bee3b03697ecdef703ba68/borradores-refactorizacion/MANIFEST.json).
Cada paquete contiene `Abrir-primero.md`, `MANIFEST.json`, `Swift.patch` y
`Recursos/`. Para descargar desde GitHub, abrir el ZIP y usar la descarga del
archivo original.

Los manifiestos fijan la base del parche en `0a93584`, la fuente Swift en
`a353d23` y los recursos en `dc80e45`, asociados a la etiqueta
`margen-cibertec-wip-recuperado-20261215`.

## Mapa de adaptación

Los archivos recuperados proporcionan la jerarquía, restricciones y conexiones
a evaluar. Las escenas finales conservan los nombres del plan oficial.

| Dueño | Borrador | Destino previsto |
| --- | --- | --- |
| Sebas | ImportOptionsView.xib, ImportProgressView.xib | Dos escenas de Importacion.storyboard |
| Sebas | RepasoFlujo.storyboard | Añadir RepasoViewController a Repaso.storyboard, conservando Mi Repaso |
| Sebas | RepasoConsentimiento, RepasoGenerando, RepasoCuestionario y RepasoResultados.xib | Estados del cuestionario |
| Sebas | RepasoPregunta.xib, RepasoRespuesta.xib | Revisar clases y conexiones de componentes antes de registrar |
| Villa | NoteEditorView.xib, ReaderNoteDetailView.xib | Notas.storyboard |
| Villa | ImagePreviewView.xib, PDFPageImageView.xib | Visualizadores.storyboard |
| Villa | BookSearchView.xib | Busqueda.storyboard |
| Villa | ReaderContentsView.xib | Contenidos.storyboard |
| Villa | ReaderFolioView.xib | Narracion.storyboard |
| Villa | ReaderTextCell.xib | Celda compartida de Buscar y Contenidos |
| Cristopher | Lector.storyboard | Lector.storyboard |
| Cristopher | AjustesLector.storyboard | Ajustes.storyboard, actualizando llamadas |
| Cristopher | Entender.xib | AyudaIA.storyboard |
| Cristopher | BookAudioSheetView.xib | Audio.storyboard |
| Cristopher | ScannedPagesView.xib | OCR.storyboard |

El material de Cristopher incluye `Referencia-validada/Main.storyboard`
y `Arranque.patch` para consulta histórica. Conservar el Main actual.
El borrador antiguo usa selectores para inyectar datos en relaciones de
storyboard. Revisar y adaptar ese mecanismo para lector y Ajustes, conservando
el push en la pila de origen y los datos explícitos. La referencia histórica
no se aplica encima del arranque ya integrado.

## Cómo incorporar un borrador

La separación de clases y la revisión de cada hunk evitan cruzar el trabajo
de los tres integrantes.

1. Descomprimir el paquete fuera del árbol de fuentes. Leer sus instrucciones
   y manifiesto antes de copiar recursos.
2. Consultar `Swift.patch` junto con la clase actual. Después de separar los
   archivos, trasladar los cambios de la clase al archivo nuevo.
3. Mantener los auxiliares privados necesarios. Villa y Sebas coordinan con
   Cristopher cualquier uso de tipos compartidos.
4. Copiar la interfaz acordada y adaptar Storyboard IDs, nombres de archivo,
   propietarios de XIB, outlets y puntos de creación.
5. Cristopher registra cada recurso y clase una sola vez en Xcode y conecta
   la presentación. Verificar una escena antes de pasar a la siguiente.

Los tres parches afectan `ReaderSheets.swift`. Los paquetes de Villa y
Cristopher afectan además `ReaderBlockViews.swift` o
`PDFSupportControllers.swift`. El paquete de Cristopher también cambia tres
archivos de pruebas. Revisar si esos cambios preservan las comprobaciones
originales al adaptar constructores.

## Comprobaciones de esta revisión

Se inspeccionó el contenido de los tres ZIP directamente desde Git. Se
comprobaron sus tres huellas SHA-256 contra el manifiesto publicado y se
analizaron los 22 XML de interfaz dentro de `Recursos/` sin errores de
sintaxis. Los tres `Swift.patch` pasaron `git apply --check` individualmente
sobre `9a91be3`.

Estas comprobaciones no aplicaron parches ni compilaron los borradores.
Comprobar un parche individual no demuestra que los tres se puedan aplicar
juntos, ni que sigan correspondiendo después de extraer clases. Quedan
pendientes compilación con Interface Builder, conexiones en ejecución,
comportamiento y comparación visual.

## Evidencia de CI

Las ejecuciones siguientes se consultaron en GitHub. No se ejecutaron pruebas
nuevas para actualizar este plan.

| Commit | Ejecución | Resultado y alcance |
| --- | --- | --- |
| 1ee8795 | [49605023348](https://github.com/margen-app/margen/actions/runs/49605023348) | Respaldo histórico de navegación, 215 pruebas iOS y 72 backend aprobadas |
| 0a93584 | [49611558086](https://github.com/margen-app/margen/actions/runs/49611558086) | reader-experience aprobado, 103 pruebas iOS |
| 0a93584 | [49613737978](https://github.com/margen-app/margen/actions/runs/49613737978) | full aprobado, 216 pruebas iOS y 72 backend, Xcode 26.6 con SDK iOS 26.5 |
| 0a93584 | [49612935275](https://github.com/margen-app/margen/actions/runs/49612935275) | Ejecución de PR fallida en el trabajo iOS, backend aprobado |
| db3cdfb | [49616839205](https://github.com/margen-app/margen/actions/runs/49616839205) | Fallida, registra fallos de IntegratedOfflineCaptureTests |

Conservar el resultado aprobado junto con sus límites. El código de la app
no cambia entre `0a93584`, el merge `9a91be3` y la publicación documental
`db3cdfb`. La causa de las ejecuciones fallidas no se ha resuelto en esta
revisión. Revisar sus diagnósticos antes de declarar cerrada la validación
visual o la compatibilidad del entorno que falló.

Para nuevas entregas, usar los modos existentes del
[workflow](../.github/workflows/ios.yml), registrar dispositivo, versión de
iOS, tema y tamaño de texto. Comparar antes y después con los mismos datos y
entorno. Revisar las capturas y la navegación además del resultado de XCTest.
La aprobación de pruebas no acredita igualdad visual de las 21 escenas.

## Nueva preparación local de Cristopher

La [preparación sobre d3a3aba](plan-cristopher.md) recuperó los tres ZIP fuera
del árbol de fuentes. Se comprobaron sus tres SHA-256, los 34 recursos de los
manifiestos internos y los 22 XML de interfaz. Los tres parches pasaron
individualmente `git apply --check` antes de extraer clases; no se aplicaron.

La separación posterior conserva los cuerpos de nueve clases y los puntos de
presentación. Las fuentes están registradas una vez. La comprobación estática
no resuelve los fallos históricos de CI ni verifica los borradores en ejecución.
No se ejecutaron compilaciones, XCTest, capturas ni GitHub Actions en esta
entrega. El diff sigue local, sin commit ni publicación.
