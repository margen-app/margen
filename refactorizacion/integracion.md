# Integración de las escenas

> **Actualización 2026-12-15:** suite XCTest actual 219/219 y galería 95/95 en iOS 27.2. La captura integrada usa un fixture TXT acotado en memoria; la comparación de lectura no se trata como equivalente. Ver [validación y límites](validacion-nativa-cristopher.md).

[Plan general](README.md) · [Sebas](sebas.md) · [Villa](villa.md) · [Cristopher](cristopher.md)

El acuerdo inicial usa `9a91be3`. Preservar las cuatro escenas de Sebas,
`Main.storyboard`, `LibraryDocumentCell.xib` y el icono integrado. Consultar
[recuperación](recuperacion.md) para los ZIP de `db3cdfb`.

La [preparación de Cristopher](plan-cristopher.md#entrega-0-separación-realizada)
contiene la extracción local sobre `d3a3aba`. El estado y los límites actuales
están en la validación enlazada arriba. Usar esas rutas para las próximas
adaptaciones; no repetir la extracción ni aplicar los parches completos sobre
los archivos originales.

## Preparación a cargo de Cristopher

Trabajar sobre la base acordada del repositorio. Revisar `git status -sb`, ejecutar `git fetch origin`, revisar los commits entrantes y actualizar por avance rápido cuando corresponda. Preservar cambios locales. Seguir las [reglas de Git](../AGENTS.md) para ramas y publicación.

1. Registrar las rutas actuales y capturar una referencia visual de cada flujo antes de mover sus controles. En Inicio y Biblioteca registrar también los defectos observados.
2. Leer los tres Swift.patch y separar las clases de la tabla sin cambiar su comportamiento. Anotar los hunks que corresponden a cada clase antes de moverla. Conservar imports, extensiones, tipos anidados, delegados y auxiliares privados. Revisar accesos `private` y `fileprivate` al mover código. Evitar duplicar tipos o cambiar la visibilidad de todo el archivo.
3. Registrar los nuevos Swift en Compile Sources y los storyboards en Copy Bundle Resources del target Margen, una sola vez. Mantener las cinco referencias storyboard existentes y LibraryDocumentCell.xib. Acordar rutas antes de crear archivos. Solo Cristopher edita [project.pbxproj](../Margen.xcodeproj/project.pbxproj), [Info.plist](../Margen/App/Info.plist) y el arranque.
4. Comprobar que la separación compila y compartir la revisión base con el equipo por el flujo autorizado. Hasta entonces, nadie más edita los originales compartidos. Si se trabaja en un mismo checkout, coordinar el momento de guardar cambios del proyecto en Xcode.

| Origen actual | Separación propuesta |
| --- | --- |
| [ReaderSheets.swift](../Margen/Views/ReaderSheets.swift) | Villa recibe Contenidos, Buscar, Editor, Detalle y Narración. Sebas recibe ImportOptionsViewController. Cristopher conserva BookAudioSheetViewController, SelectionActions y SelectionActionsBar. |
| [ReaderBlockViews.swift](../Margen/Views/ReaderBlockViews.swift) | Extraer ImagePreviewViewController para Villa. Cristopher conserva el punto de presentación, caché, imagen almacenada, texto y bloques. |
| [PDFSupportControllers.swift](../Margen/Views/PDFSupportControllers.swift) | Extraer PDFPageImageViewController para Villa. Cristopher conserva ScannedPagesViewController. |
| [AppDelegate.swift](../Margen/App/AppDelegate.swift) | Cristopher controla SceneDelegate, RootContainerViewController y MargenTabBarController. Separarlos si facilita la integración. |
| [LibraryViewController.swift](../Margen/Views/LibraryViewController.swift) | Sebas controla la pantalla, las celdas y el progreso. Puede extraer ImportProgressViewController dentro de su módulo. |

## Construir una escena

1. Usar el nombre de storyboard de la ficha. Asignar **Custom Class** y **Storyboard ID** iguales al nombre exacto del controlador y módulo Margen. Conectar la vista raíz, sus controles y restricciones a la zona segura. Los contenedores de contenido variable deben tener tamaño y posición definidos.
2. Main ya carga las raíces mediante referencias y MainStoryboardDependencies dentro de dependencies.decode en [AppDelegate](../Margen/App/AppDelegate.swift). Conservar ese mecanismo. Para nuevas pantallas con dependencias obligatorias, usar un creador explícito con `UIStoryboard(name:bundle:)` e `instantiateViewController(identifier:creator:)`. El creador llama a un inicializador que recibe el coder y las dependencias, y este llama a `super.init(coder:)`. Revisar los inicializadores actuales que rechazan el coder. Una transición automática hacia esos controladores puede terminar en un error fatal.
3. El dueño de la escena prepara su creación y comunica nombre, ID, entradas y callbacks. El dueño del punto de presentación conecta la llamada. Mantener el inicializador anterior mientras lo usen otras rutas o pruebas. Configurar outlets después de cargar la vista y evitar registrar dos acciones para el mismo toque.
4. Retirar el montaje duplicado en Swift de las vistas migradas. Conservar la actualización de contenido y los estados condicionales. Una escena vacía que recrea toda la pantalla en Swift queda pendiente. En celdas prototipo revisar el identificador y evitar registrar otra clase sobre el mismo identificador.
5. Mantener la navegación actual durante la migración. Evitar combinar un segue y un push o present manual para la misma acción. Respetar el tamaño de las hojas, cierre, teclado y retorno.

## Archivos y entregas que se comparten

La extracción es la primera entrega de código. Mantener los archivos nuevos
en `Margen/Views/` durante esta etapa reduce movimientos de rutas. No hace
falta reorganizar toda la estructura para empezar la migración.

| Archivo nuevo preparado localmente | Dueño después de extraer |
| --- | --- |
| ReaderContentsViewController.swift, BookSearchViewController.swift | Villa |
| NoteEditorViewController.swift, ReaderNoteDetailViewController.swift | Villa |
| ReaderFolioViewController.swift, ImagePreviewViewController.swift | Villa |
| PDFPageImageViewController.swift | Villa |
| ImportOptionsViewController.swift | Sebas |
| BookAudioSheetViewController.swift | Cristopher |

Registrar las rutas finales al entregar la extracción. Antes de aplicar
modificaciones posteriores, cada integrante sincroniza esa base. Los parches
recuperados requieren adaptación por clase después de la separación.

Sebas sigue editando sus escenas existentes. Villa puede crear los recursos de
su módulo antes de recibir la extracción. Main, AppDelegate, Info.plist,
AppTheme y project.pbxproj mantienen a Cristopher como responsable de
integración. Los cambios compartidos se comunican indicando archivo, clase,
entrada y salida que se necesitan.

## Quién conecta cada recorrido

| Origen | Destino y datos | Responsable de conectar |
| --- | --- | --- |
| Arranque y pestañas | Inicio, Biblioteca y Mi Repaso con contexto y callbacks | Cristopher con Sebas |
| Inicio | Cuenta, Biblioteca, importación y lector | Sebas mantiene botones y Cristopher conecta rutas del contenedor |
| Biblioteca | Opciones, progreso y apertura por ID | Sebas conecta importación y entrega el ID a Cristopher |
| Lector y bloques | Siete escenas de Villa con las entradas de su ficha | Cristopher conecta llamadas y Villa devuelve acciones |
| Pestaña Repaso y hoja del lector | Mismo cuestionario y cita con documento y párrafo | Sebas entrega el cuestionario y Cristopher conecta ambas entradas |

Mantener una única instancia de los servicios actuales. Conservar [AppTheme](../Margen/App/AppTheme.swift), [Margi y portadas](../Margen/Views/CompanionDocumentArtworkView.swift) y [gestos](../Margen/Views/MargiGesture.swift) compartidos. Coordinar cambios comunes con Cristopher. No incluir claves de proveedores ni modificar Core Data, API o consentimientos como parte de la migración visual.

## Verificación distribuida

El orquestador y los agentes pueden editar en Linux. Las compilaciones y
capturas se concentran en macOS o GitHub Actions, con un único responsable de
integración. La decisión de ejecutar siete agentes no cambia los siete
entregables personales ni autoriza ramas o publicaciones adicionales.

Usar la base aprobada para capturar referencias con datos de ejemplo antes de
la primera migración. Revisar los fallos de CI documentados en
[recuperación](recuperacion.md#evidencia-de-ci). Cada comparación debe usar el
mismo dispositivo, iOS, tema, tamaño de texto, documento y estado. El porcentaje
de píxeles distintos sirve como diagnóstico. Revisar controles, texto,
recortes y navegación para aceptar la escena.

Durante el desarrollo, comprobar XML y recursos en Linux y hacer una
compilación integrada por entrega. Ejecutar pruebas enfocadas al módulo,
después los modos visuales y full del workflow al cerrar la integración.
Comprobar en Xcode que el storyboard se puede abrir y editar. Las capturas
pueden obtenerse de la infraestructura actual sin depender de fotos manuales.

## Entrega

Antes de marcar una escena, revisar en Interface Builder controles visibles, conexiones, identificadores, Auto Layout y ausencia de referencias rotas. Abrirla desde la app con datos reales. Revisar pantalla pequeña, texto grande, modo oscuro, VoiceOver y Reducir movimiento. Comprobar el teclado, estados vacíos y errores donde apliquen. Verificar que cada acción ocurre una vez y volver conserva el estado.

### Recorridos conjuntos pendientes

- [ ] Arranque → tres pestañas → cambiar de pestaña y recuperar su navegación. Comprobar también un fallo al abrir la biblioteca.
- [ ] Inicio → importar TXT, EPUB y PDF → cancelar o confirmar → leer → cerrar y reabrir sin red ni cuenta. Recuperar posición y comprobar la racha.
- [ ] Lector → cambiar entre desplazamiento y páginas → buscar → guardar nota → localizar, editar y eliminar desde Contenidos. Probar imagen EPUB y PDF original.
- [ ] Lector → seleccionar un fragmento → Pista, Claro o Explícalo tú → cancelar, reintentar y volver al original. Probar voz local sin red y consentimiento independiente para audio en la nube.
- [ ] Repaso desde pestaña y desde lector → elegir sección → consentimiento → tres preguntas → resultado → cita → volver al mismo intento. Reabrir un intento guardado sin red.
- [ ] Importación sin audio por defecto → activar preparación de forma explícita → pausar, reanudar y borrar. Revisar OCR local con vista previa, descarte y guardado.

Usar los [comandos del proyecto](../docs/development.md#automated-checks) y las [comprobaciones manuales](../docs/development.md#smoke-checks). Registrar en cada ficha la escena, revisión Git, Xcode, dispositivo o simulador, iOS, recorrido, resultado y evidencia. Distinguir pendiente, bloqueado y verificado. Evitar capturas con documentos personales.
