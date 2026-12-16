# Cristopher · Integración, lector y servicios de lectura

> La estructura actual en la rama V9 consolida las escenas en cinco Storyboards. Consulta [la guía V9](../docs/v9-academico.md). Las versiones y estados de entrega que siguen registran la etapa de integración anterior.

> Estado al 2026-12-15: suite XCTest actual 219/219 y galería 95/95. La captura integrada usa un párrafo TXT acotado en memoria; su comparación con la referencia no es equivalente. Ver [validación nativa y límites](validacion-nativa-cristopher.md).

[Plan general](README.md) · [Preparación y entrega](integracion.md)

Conserva el Tab Bar y los Navigation Controllers de
[Main.storyboard](../Margen/Storyboards/Main.storyboard), ya integrados en
`9a91be3`. El diff local sobre `d3a3aba` integra ahora contenedor, lanzamiento,
Lector, Ajustes, Ayuda, Audio y OCR. La validación nativa y sus límites están en la [entrega de integración](entrega-cristopher.md).
Las referencias de los borradores están en el
[paquete de Cristopher](recuperacion.md#procedencia-y-descarga).

El [plan de ejecución](plan-cristopher.md) registra la inspección de `d3a3aba`,
la preparación local de la separación y el reparto previsto de tres workers.
La [etapa de ejecución autorizada](ejecucion-cristopher.md) concreta sus
especificaciones en full access. Las comprobaciones estáticas de la preparación
están hechas; el estado de compilación, pruebas y revisión visual está registrado
en la validación nativa enlazada arriba.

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

La preparación actual separa las clases sin cambiar las rutas existentes.
El reparto siguiente comienza con Lector, Ajustes y Ayuda en archivos
independientes; Audio sigue a Ajustes y OCR sigue a Ayuda. Conecta Notas
cuando Villa entregue su escena. Las casillas de abajo representan el cierre
completo, incluida la revisión de las escenas ya implementadas.

## Orden de trabajo

El nombre de cada clase es también el Storyboard ID propuesto. Los enlaces apuntan al código de partida.

- [ ] **1. Contenedor y lanzamiento** en `Main.storyboard` · [`RootContainerViewController`](../Margen/AppDelegate.swift)

  Revisar la estructura visual pendiente del contenedor conservando la creación de la ventana en SceneDelegate y sus dependencias. Evitar un segundo arranque automático desde Info.plist. Conservar persistence, importer, client, defaultLibrary, auth y analytics. Mostrar [lanzamiento](../Margen/Componentes/LaunchView.swift), error de apertura y contenido cuando haya contexto. Evitar duplicar observadores e importaciones.

- [ ] **2. Pestañas** en `Main.storyboard` · [`MargenTabBarController`](../Margen/AppDelegate.swift)

  Conservar [orden y rutas](../Margen/Modelos/AppNavigation.swift) de Inicio, Biblioteca y Repaso con un UINavigationController independiente por pestaña. Conservar las referencias a las raíces de Sebas y MainStoryboardDependencies con sus dependencias. Verificar selección, retorno y ocultación de la barra al leer.

- [ ] **3. Lector** en `Lector.storyboard` · [`ReaderViewController`](../Margen/Controladores/Lector/ReaderViewController.swift)

  Recibir documentID, initialParagraphID, client, showsRepasoShortcut, analytics y speech. Migrar primero contenedor, tabla y barras, luego páginas, indicador, pie, acciones de selección, guía y reproductor. Mantener composición dinámica, rangos, bloque activo y posición persistida. Para citas, desactivar el acceso recursivo a Repaso. Conectar las escenas de Villa.

- [ ] **4. Temas y ajustes** en `Ajustes.storyboard` · [`ReaderSettingsViewController`](../Margen/Controladores/Lector/ReaderSettingsViewController.swift)

  Conservar settings, defaults y onChange. Revisar tipografía, tamaño, espaciado, márgenes, tema, transición y limpieza de caché. Cambiar el tamaño debe mantener el ancla de lectura.

- [ ] **5. Ayuda del fragmento** en `AyudaIA.storyboard` · [`ParagraphHelpViewController`](../Margen/Controladores/Lector/ParagraphHelpViewController.swift)

  Recibir paragraph, client y analytics. Diseñar hoja compacta y expandida, original, Pista, Claro, editor opcional, consentimiento, carga, respuesta y error. Preservar alertas de números y citas. Enviar solo el fragmento elegido y, cuando corresponda, la explicación autorizada.

- [ ] **6. Audio del libro** en `Audio.storyboard` · [`BookAudioSheetViewController`](../Margen/Controladores/Lector/BookAudioSheetViewController.swift)

  Conservar documentID, context, client y preparation. Mostrar consentimiento, avance, pausa, continuación, reintento y borrado. La preparación completa requiere autorización independiente de la voz de un fragmento. Mantener la voz local disponible sin red.

- [ ] **7. Páginas escaneadas** en `OCR.storyboard` · [`ScannedPagesViewController`](../Margen/Controladores/Lector/PDFSupportControllers.swift)

  Recibir documentID, pdfURL, pages y context. Representar preparación, trabajo, vista previa, guardado y fallo. Conservar reconocimiento local acotado y la opción de descartar. Coordinar con Villa el retorno a la página original.

## Cierre técnico

Revisar [bloques](../Margen/Componentes/ReaderBlockViews.swift), [composición de páginas](../Margen/Modelos/ReaderPageLayout.swift), [guía de línea](../Margen/Componentes/LineGuideView.swift) y [modelo del lector](../Margen/Modelos/ReaderViewModel.swift). Comprobar que los nuevos inicializadores respetan las dependencias de las pruebas y que AppServices conserva el mismo contexto, importador y preparación de audio.

Consultar [primer diseño del lector](../MargenTests/ReaderInitialLayoutTests.swift), [paginación](../MargenTests/ReaderPageLayoutTests.swift) y [flujo de lectura](../MargenTests/ReaderFlowTests.swift). Coordinar los [recorridos conjuntos](integracion.md#recorridos-conjuntos-pendientes) y actualizar el estado de la documentación cuando se integren las escenas.

## Registro de entrega

La integración local se registra por escena. El cierre nativo actual ejecutó
la suite completa en iOS 27.2 y exportó la galería de 95 PNG. Las casillas
manuales siguientes siguen abiertas cuando requieren voz audible, hardware,
VoiceOver o aprobación humana de diseño.

La extracción local de nueve clases conserva sus cuerpos y el registro único
de fuentes. El código compila y las pruebas de integración actuales pasaron;
la entrega permanece sin commit.

| Escena | Revisión Git y entorno | Recorrido | Resultado y evidencia |
| --- | --- | --- | --- |
| Contenedor y lanzamiento | `d3a3aba` + diff local, Linux | SceneDelegate → contenedor con dependencias → Main actual | Escena añadida conservando las nueve escenas anteriores y el Tab Bar inicial. LaunchOverlayView.xib conectado; Main y suite completa pasaron en iOS 27.2 |
| Lector y componentes | `d3a3aba` + diff local, Linux | Factory → lector → herramientas y retorno | Storyboard y siete XIB registrados; 73 outlets comprobados. Montaje legacy retirado; pruebas de layout, modos, posición y navegación pasaron. Galería revisada; el fixture integrado usa un párrafo TXT en memoria |
| Ajustes | `d3a3aba` + diff local, Linux | Lector → preferencias → onChange | Storyboard y celdas conectados; ruta duplicada retirada. Pruebas de ajustes y geometría pasaron en suite completa |
| Audio del libro | `d3a3aba` + diff local, Linux | Divulgación → acciones explícitas y cierre | Storyboard registrado y seis acciones conectadas. Pruebas offline y captura de divulgación pasaron; no se llamó a proveedores |
| Ayuda IA | `d3a3aba` + diff local, Linux | Fragmento → herramienta → consentimiento → respuesta | Storyboard registrado; acciones conectadas al controlador real y un solo registro de consentimiento. Pruebas de dispatch y captura offline pasaron |
| OCR | `d3a3aba` + diff local, Linux | Grupo acotado → reconocer → revisar → guardar o descartar | Storyboard registrado, cinco fases y acciones conectadas; el estado previo al reconocimiento se capturó. No se infiere OCR Vision completado |
