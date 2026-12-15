# Cristopher · Integración, lector y servicios de lectura

[Plan general](README.md) · [Preparación y entrega](integracion.md)

Conserva el Tab Bar y los Navigation Controllers de
[Main.storyboard](../Margen/Views/Main.storyboard), ya integrados en
`9a91be3`. El contenedor y lanzamiento siguen parcialmente programáticos.
Hay borradores para tus otras cinco pantallas en el
[paquete de Cristopher](recuperacion.md#procedencia-y-descarga).

## Material y primera entrega

Completa primero la [separación de archivos](integracion.md#preparación-a-cargo-de-cristopher)
y comunica a los otros dos integrantes las rutas que pueden editar. Conserva
el arranque y `MainStoryboardDependencies` actuales, incluido su ámbito de
decodificación para cargar referencias entre storyboards.

| Responsabilidad | Estado en la base | Trabajo concreto |
| --- | --- | --- |
| Contenedor y lanzamiento | Parcial | Mantener su funcionamiento y decidir el traslado de su estructura visual al cerrar la integración |
| Tab Bar y Navigation Controllers | Implementados | Conservar Main y revisar regresiones de navegación |
| Lector | Lector.storyboard recuperado | Revisar constructores, páginas, selección y persistencia |
| Ajustes | AjustesLector.storyboard recuperado | Adaptar a Ajustes.storyboard y revisar inyección |
| Ayuda | Entender.xib recuperado | Adaptar a AyudaIA.storyboard y preservar estados |
| Audio | BookAudioSheetView.xib recuperado | Adaptar a Audio.storyboard en la clase extraída |
| OCR | ScannedPagesView.xib recuperado | Adaptar a OCR.storyboard y conservar previsualización |

`Referencia-validada/Arranque.patch` es histórico. Conservar el Main de la
base y adaptar los puntos de creación del lector y Ajustes, evitando copiar
la antigua estrategia de selectores de relaciones. El parche también afecta
tres pruebas. Revisar sus adaptaciones de constructores sin perder sus
comprobaciones.

Tu primera entrega separa las clases y conecta Notas desde el lector actual.
Luego migra Ajustes como primera pantalla propia y trabaja el lector en
paralelo con los módulos del equipo. Las casillas de abajo representan el
cierre completo, incluida la revisión de las escenas ya implementadas.

## Orden de trabajo

El nombre de cada clase es también el Storyboard ID propuesto. Los enlaces apuntan al código de partida.

- [ ] **1. Contenedor y lanzamiento** en `Main.storyboard` · [`RootContainerViewController`](../Margen/App/AppDelegate.swift)

  Revisar la estructura visual pendiente del contenedor conservando la creación de la ventana en SceneDelegate y sus dependencias. Evitar un segundo arranque automático desde Info.plist. Conservar persistence, importer, client, defaultLibrary, auth y analytics. Mostrar [lanzamiento](../Margen/Views/LaunchView.swift), error de apertura y contenido cuando haya contexto. Evitar duplicar observadores e importaciones.

- [ ] **2. Pestañas** en `Main.storyboard` · [`MargenTabBarController`](../Margen/App/AppDelegate.swift)

  Conservar [orden y rutas](../Margen/App/AppNavigation.swift) de Inicio, Biblioteca y Repaso con un UINavigationController independiente por pestaña. Conservar las referencias a las raíces de Sebas y MainStoryboardDependencies con sus dependencias. Verificar selección, retorno y ocultación de la barra al leer.

- [ ] **3. Lector** en `Lector.storyboard` · [`ReaderViewController`](../Margen/Views/ReaderViewController.swift)

  Recibir documentID, initialParagraphID, client, showsRepasoShortcut, analytics y speech. Migrar primero contenedor, tabla y barras, luego páginas, indicador, pie, acciones de selección, guía y reproductor. Mantener composición dinámica, rangos, bloque activo y posición persistida. Para citas, desactivar el acceso recursivo a Repaso. Conectar las escenas de Villa.

- [ ] **4. Temas y ajustes** en `Ajustes.storyboard` · [`ReaderSettingsViewController`](../Margen/Views/ReaderSettingsViewController.swift)

  Conservar settings, defaults y onChange. Revisar tipografía, tamaño, espaciado, márgenes, tema, transición y limpieza de caché. Cambiar el tamaño debe mantener el ancla de lectura.

- [ ] **5. Ayuda del fragmento** en `AyudaIA.storyboard` · [`ParagraphHelpViewController`](../Margen/Views/ParagraphHelpViewController.swift)

  Recibir paragraph, client y analytics. Diseñar hoja compacta y expandida, original, Pista, Claro, editor opcional, consentimiento, carga, respuesta y error. Preservar alertas de números y citas. Enviar solo el fragmento elegido y, cuando corresponda, la explicación autorizada.

- [ ] **6. Audio del libro** en `Audio.storyboard` · [`BookAudioSheetViewController`](../Margen/Views/ReaderSheets.swift)

  Conservar documentID, context, client y preparation. Mostrar consentimiento, avance, pausa, continuación, reintento y borrado. La preparación completa requiere autorización independiente de la voz de un fragmento. Mantener la voz local disponible sin red.

- [ ] **7. Páginas escaneadas** en `OCR.storyboard` · [`ScannedPagesViewController`](../Margen/Views/PDFSupportControllers.swift)

  Recibir documentID, pdfURL, pages y context. Representar preparación, trabajo, vista previa, guardado y fallo. Conservar reconocimiento local acotado y la opción de descartar. Coordinar con Villa el retorno a la página original.

## Cierre técnico

Revisar [bloques](../Margen/Views/ReaderBlockViews.swift), [composición de páginas](../Margen/Views/ReaderPageLayout.swift), [guía de línea](../Margen/Views/LineGuideView.swift) y [modelo del lector](../Margen/Views/ReaderViewModel.swift). Comprobar que los nuevos inicializadores respetan las dependencias de las pruebas y que AppServices conserva el mismo contexto, importador y preparación de audio.

Consultar [primer diseño del lector](../MargenTests/ReaderInitialLayoutTests.swift), [paginación](../MargenTests/ReaderPageLayoutTests.swift) y [flujo de lectura](../MargenTests/ReaderFlowTests.swift). Coordinar los [recorridos conjuntos](integracion.md#recorridos-conjuntos-pendientes) y actualizar el estado de la documentación cuando se integren las escenas.

## Registro de entrega

Navegación implementada, contenedor parcial y cinco borradores disponibles. Registrar por separado código integrado y revisión visual.

| Escena | Revisión Git y entorno | Recorrido | Resultado y evidencia |
| --- | --- | --- | --- |
