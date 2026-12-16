# Villa · entrega de las siete herramientas del lector

> La estructura actual en la rama V9 consolida las escenas en cinco Storyboards. Consulta [la guía V9](../docs/v9-academico.md). Las versiones y estados de entrega que siguen registran la etapa de integración anterior.

[Plan general](README.md) · [Validación](villa-validacion.md) · [Fidelidad](villa-fidelidad.md) · [Guía de estudio](villa-estudio.md)

Las siete vistas están implementadas con UIKit y cinco Storyboards editables.
Se reutilizaron los borradores y se mantuvieron los contratos del lector.
La rama es `codex/villa-storyboards`; el [PR25](https://github.com/margen-app/margen/pull/25) permanece sin fusionar.

## Entrega por pantalla

El Storyboard ID y Custom Class coinciden con el nombre exacto del controlador;
el módulo es Margen. Las escenas se crean mediante fromStoryboard con sus
dependencias explícitas y super.init(coder:).

| Pantalla | Storyboard | Controlador | Implementación | Validación comprobada | Commit |
| --- | --- | --- | --- | --- | --- |
| Editor de notas | [Notas.storyboard](../Margen/Storyboards/Herramientas.storyboard) | [NoteEditorViewController](../Margen/Controladores/Herramientas/NoteEditorViewController.swift) | Implementada y conectada | 17/17 Villa y 44/44 enfocadas, iOS18.5 | 20ebcfd |
| Detalle de nota | [Notas.storyboard](../Margen/Storyboards/Herramientas.storyboard) | [ReaderNoteDetailViewController](../Margen/Controladores/Herramientas/ReaderNoteDetailViewController.swift) | Implementada y conectada | 17/17 Villa y 44/44 enfocadas, iOS18.5 | 20ebcfd |
| Vista previa de imagen | [Visualizadores.storyboard](../Margen/Storyboards/Herramientas.storyboard) | [ImagePreviewViewController](../Margen/Controladores/Herramientas/ImagePreviewViewController.swift) | Implementada y conectada | 17/17 Villa y 44/44 enfocadas, iOS18.5 | 20ebcfd |
| Página PDF | [Visualizadores.storyboard](../Margen/Storyboards/Herramientas.storyboard) | [PDFPageImageViewController](../Margen/Controladores/Herramientas/PDFPageImageViewController.swift) | Implementada y conectada | 17/17 Villa y 44/44 enfocadas, iOS18.5 | 20ebcfd |
| Buscar en el libro | [Busqueda.storyboard](../Margen/Storyboards/Herramientas.storyboard) | [BookSearchViewController](../Margen/Controladores/Herramientas/BookSearchViewController.swift) | Implementada y conectada | 17/17 Villa y 44/44 enfocadas, iOS18.5 | 20ebcfd |
| Contenidos y marcadores | [Contenidos.storyboard](../Margen/Storyboards/Herramientas.storyboard) | [ReaderContentsViewController](../Margen/Controladores/Herramientas/ReaderContentsViewController.swift) | Implementada y conectada | 17/17 Villa y 44/44 enfocadas, iOS18.5 | 20ebcfd |
| Narración | [Narracion.storyboard](../Margen/Storyboards/Herramientas.storyboard) | [ReaderFolioViewController](../Margen/Controladores/Herramientas/ReaderFolioViewController.swift) | Implementada y conectada | 17/17 Villa y 44/44 enfocadas, iOS18.5 | 20ebcfd |

## Dependencias y callbacks

- **Editor de notas:** note → onSave.
- **Detalle de nota:** note, quote, canLocateQuote → editar/eliminar/saltar.
- **Vista previa de imagen:** UIImage → cierre y zoom.
- **Página PDF:** url, pageIndex → PDFKit y zoom.
- **Buscar en el libro:** documentID, context, initialQuery → UUID y NSRange.
- **Contenidos y marcadores:** sections, currentIndex, bookmarks, annotations → selección/eliminación Bool.
- **Narración:** document, state → seguimiento y cierre.

El editor entrega el texto una vez; no hace otra escritura Core Data.
Cancelar conserva el contenido persistido. El detalle conserva la confirmación
de eliminación y bloquea un salto a una cita no localizable. Contenidos respeta
el Bool del borrado y actualiza su estado vacío al desaparecer la última nota.
Buscar consulta los párrafos reales del documento; no usa resultados simulados.
Narración mantiene el reproductor, los proveedores y la posición del lector.

## Integración con el equipo

La rama incorpora main `a43f007`, incluidas las entregas publicadas de Sebas y
Cristopher. Se conserva su separación de archivos y su registro de recursos.
En los archivos compartidos solo se cambian seis construcciones de destinos
de Villa en ReaderViewController y una en ReaderBlockViews a sus factories.
El proyecto suma los recursos de Villa una vez; conserva los recursos del equipo.

Se mantienen los inicializadores anteriores y sus XIB de compatibilidad; una
instancia utiliza un único recurso, no monta a la vez el XIB y el Storyboard.
Los controles estáticos y restricciones están en Interface Builder. El estilo
adaptativo, los estados, callbacks y componentes compartidos dinámicos permanecen
en Swift, sin recrear por completo las escenas.

Respecto a main integrado no se modifican Core Data, servicios, backend,
AppTheme, AppDelegate, Info.plist, Main.storyboard, OCR ni las pantallas de los
otros integrantes. No se ha fusionado esta rama en main.

## Evidencia y alcance

La [ejecución 49765217290](https://github.com/margen-app/margen/actions/runs/49765217290)
aprobó compilación y 44/44 pruebas en iPhone16Pro, iOS18.5 y Xcode16.4;
17/17 corresponden a Villa. La comprobación completa de `7ab0916`,
[49770300226](https://github.com/margen-app/margen/actions/runs/49770300226),
aprobó **240/240 iOS y 72/72 backend**, incluidas las 17 de Villa.
Se exportaron y examinaron 40 comparativas de diez estados, a 320/402 puntos,
claro y oscuro. Sus diferencias y límites se documentan en villa-validacion.md;
no se declara una identidad píxel a píxel de todos los estados.
En Xcode26.6/iOS26.5, la [ejecución 49773234297](https://github.com/margen-app/margen/actions/runs/49773234297)
aprobó **44/44**, incluidas **17/17 Villa**, y produjo otras 40 comparativas
que también se examinaron. Son 80 parejas entre ambas versiones del sistema.

La revisión estática se reproduce con `python scripts/check-villa-storyboards.py`.
El visor corrige un recorte geométrico presente también en el código original;
esa diferencia intencional se explica en villa-fidelidad.md.
La ejecución del simulador no acredita una prueba física con VoiceOver ni
una sesión de edición en la interfaz gráfica de Xcode.
