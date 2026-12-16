# Cristopher · Ejecución de la migración

Esta etapa implementa la migración local autorizada después de la
[preparación](plan-cristopher.md). Usa tres workers Codex `gpt-6-luna` en
`high` y `full-access`, coordinados por `gpt-6.1-sol` en `high`.
El acceso completo evita preguntas rutinarias de implementación. Los cambios
siguen limitados al alcance y a los archivos asignados.

## Base y material de trabajo

La base es `d3a3abad93c93ed1e93a2505f9d9fe3aa6144385` más el diff local de
preparación: nueve clases extraídas, fuentes registradas y documentación.
La nueva consulta a origin confirma que main no tiene commits entrantes.
Los workers usan el mismo checkout y no crean ramas ni worktrees.

Se conserva una copia de evidencia del estado anterior, huellas de los
archivos, el diff de preparación, un inventario de conexiones de los cinco
recursos de Cristopher y secciones del parche por archivo. Cada worker recibe
un contrato común y su especificación inmutable con rutas absolutas de esos
materiales, progreso e informe. La evidencia de coordinación se guarda fuera
del repositorio, separada de los cambios de producto.

Los borradores de `db3cdfb` se adaptan por clase. No se aplican completos y
no se copia su Main histórico. Las clases de Sebas y Villa conservan su
propiedad y sus rutas actuales hasta recibir sus propias entregas.

## Integración local en curso

El diff local ya incluye las siguientes entregas. Esta tabla describe
comprobaciones estáticas en Linux; ninguna fila acredita build, XCTest,
VoiceOver o comparación de capturas en iOS.

| Módulo | Estado local | Verificación disponible |
| --- | --- | --- |
| Contenedor y lanzamiento | Escena identificada en Main y LaunchOverlayView.xib | Nueve escenas anteriores, Tab Bar inicial, decode, suscripciones y opt-in de importación conservados |
| Lector | Factory y Lector.storyboard conectados; montaje legacy retirado | Siete XIB registrados, esquema reparado, 73 outlets resueltos, 22 cuerpos idénticos y dos con guardas antes de cargar outlets |
| Ajustes | Escena y celdas prototipo integradas | Outlets, acciones, recurso único y factories de pruebas comprobados |
| Audio del libro | Escena integrada y montaje legacy retirado | Proyección de estados idéntica a la base, seis acciones y recurso único |
| Selección de texto | SelectionActionsBar.xib conectado | Payload y proyección de selección conservados, siete outlets |
| Ayuda y OCR | Storyboards y factories integrados; montajes legacy retirados | Quince destinos de acción reparados, 18 cuerpos de métodos de lógica idénticos y pruebas adaptadas |

El primer intento de Lector dejó siete plantillas sin conectar. Una única
corrección añadió la carga de recursos; la revisión posterior detectó outlets
asignados a la raíz equivocada, jerarquías XML mal anidadas y diferencias de
restricciones. El orquestador corrigió esos defectos directamente, conservó
los resultados anteriores como evidencia y no abrió otra ronda de workers.

Las pruebas existentes de Main, lector, Ajustes y Audio se adaptaron a las
factories de producción. Una comparación con HEAD confirma que sus aserciones
no cambiaron. Los resultados históricos permanecen separados de esta entrega.

El [informe final local](entrega-cristopher.md) incluye también Ayuda y OCR,
la nueva prueba nativa de destinos de acción y la continuación en macOS.

## Distribución y exclusividad

La siguiente tabla fija los únicos escritores durante el trabajo paralelo.

| Dueño | Fuentes | Recursos finales |
| --- | --- | --- |
| Worker 1 | ReaderViewController.swift y clases internas actuales | Lector.storyboard y los siete XIB de componentes de la lista siguiente |
| Worker 2 | ReaderSettingsViewController.swift, BookAudioSheetViewController.swift | Ajustes.storyboard, Audio.storyboard |
| Worker 3 | ParagraphHelpViewController.swift, PDFSupportControllers.swift solo con OCR | AyudaIA.storyboard, OCR.storyboard |
| Orquestador | Arranque, navegación, tema compartido, registros, pruebas y documentación | Main.storyboard y estructura pendiente de lanzamiento y selección |

Los siete XIB permitidos al Worker 1 son `ReaderFooterView.xib`,
`ReaderBottomBarView.xib`, `ReaderFolioCompactView.xib`,
`ReaderSpeechErrorRow.xib`, `ReaderPlayerBarView.xib`,
`ReaderSelectedActionsRow.xib` y `ReaderPageIndicatorView.xib`.
Las pantallas se entregan en Storyboard; los XIB corresponden a componentes
reutilizados por el lector y Narración.

El orquestador controla `AppDelegate.swift`, `Main.storyboard`,
`project.pbxproj`, `Info.plist`, `AppNavigation.swift`, `AppTheme.swift`,
`LaunchView.swift`, el workflow, `ReaderSheets.swift`, `ReaderBlockViews.swift`
y los tests. No escribe `ReaderViewController.swift` mientras Worker 1 sea
su dueño. Las llamadas externas necesarias se informan y se conectan al
recibir la entrega, una escena a la vez.

## Construcción e inyección

Las cinco pantallas ofrecen `static instantiate(...)` con las entradas y
valores por defecto actuales. Cada factory usa
`instantiateViewController(identifier:creator:)` y un inicializador con coder
y dependencias. El Storyboard ID y Custom Class son el nombre de la clase,
con módulo Margen. Las hojas mantienen su navegación y detents en el caller.

| Storyboard e ID | Entradas | Salida o retorno |
| --- | --- | --- |
| Lector / ReaderViewController | documentID, initialParagraphID, client, showsRepasoShortcut, analytics, speech | Pila de origen; citas sin acceso recursivo a Repaso |
| Ajustes / ReaderSettingsViewController | settings, defaults | onChange con preferencias, cierre y ancla conservada |
| AyudaIA / ParagraphHelpViewController | paragraph, client, results, analytics, reduceMotionEnabled | onDisappearCallback, selección y foco conservados |
| Audio / BookAudioSheetViewController | documentID, context, client, preparation existente | Cierre de hoja y mismo documento |
| OCR / ScannedPagesViewController | documentID, pdfURL, pages, context | Descartar o guardar explícitamente y volver al documento |

Los inicializadores antiguos mantienen temporalmente un camino funcional
mientras tengan consumidores. Cada worker aísla e identifica el montaje
programático anterior. El orquestador convierte callers y tests y retira esa
ruta antes de aceptar la migración final. No se acepta un init que deja
outlets nil, un controlador que roba la vista de otro ni datos dummy
inyectados después de cargar la escena.

Main conserva sus relaciones actuales y su Tab Bar inicial.
`MainStoryboardDependencies` y `dependencies.decode` no se reemplazan por
otro mecanismo global. Lector y Ajustes pierden los selectores de relaciones
del borrador; su creación es explícita.

## Pasos y criterios por worker

Cada worker investiga su código, implementa sus recursos, comprueba XML y
conexiones, guarda checkpoints y entrega un informe estable. Ajustes/Audio y
Ayuda/OCR son tareas con dos etapas internas; no esperan aprobación humana
entre escenas. El orquestador revisa cada escena por separado después del
callback final.

### Worker 1: Lector y controles

Primero migra el contenedor, tabla, pager, error, dock de selección y barra
inferior. Conserva la cadena de restricciones desde la zona segura superior
hasta la inferior, incluido el alto cero del dock vacío. Se conectan los
items de navegación y cada acción una sola vez.

Después migra el pie, player, folio compacto, error de voz, acciones del bloque
e indicador a componentes editables. Sus APIs siguen sirviendo a Narración de
Villa. `PagedReaderView` y los UIView cargados por coder dejan de rechazar ese
camino; configuran outlets después de decodificar y no cargan sus XIB de forma
recursiva. Las celdas y páginas repetidas siguen componiéndose en Swift.

Mantiene las firmas de caché de layout, ventanas y anclas, selección/rangos,
marcas, guía, gestos, seguimiento, voz y contabilidad de actividad. La cita
en hoja conserva analytics nil y no ofrece Repaso de nuevo. Usa las factories
pactadas de las otras cuatro herramientas dentro de su archivo.

La aceptación nativa cubre apertura desde Inicio, Biblioteca y cita, cambio
scroll/páginas, cambio de tamaño, regreso de herramientas, reapertura en la
misma posición y sesión de narración. Se usan las pruebas existentes del
lector, geometría, herramientas y folio, además de capturas de ambos modos.

### Worker 2: Ajustes y Audio

Ajustes conserva seis secciones y las celdas prototipo del borrador para
preview, opciones, guía y almacenamiento. Los controles de colecciones pueden
ser dinámicos; la celda y los grupos estables son editables. Conserva fuente,
tamaño, interlineado, márgenes, tema, transición, guía y limpieza de ambos
almacenes de audio con reconciliación del manifiesto y confirmación actual.

Las opciones aplican y guardan una vez. Reuse no acumula handlers. Se mantienen
la muestra, los IDs accesibles, una columna para márgenes a 320 puntos y el
ajuste a texto accesible. El cambio no altera el ancla del lector.

Audio convierte el XIB de pantalla en una escena real. Conserva resumen,
cubierta, estado, progreso, divulgación y cinco acciones. Su servicio se
inyecta; abrir la hoja no comienza preparación. Mantiene los estados sin
manifest, opt-in previo, trabajo, pausa, continuación tras reapertura,
completo, error, borrado y cola de otro documento.

Los helpers privados que faltan en el parche se adaptan localmente dentro de
sus archivos, sin depender de Villa ni crear extensiones globales en paralelo.
La aceptación cubre ajustes persistidos y ancla, divulgación previa a Deepgram,
pausa/continuación/reintento/borrado y ausencia de solicitudes al abrir.

### Worker 3: Ayuda y OCR

Ayuda convierte File's Owner en un controlador de escena real y conserva
fragmento, selector de herramientas, secciones, editor y consentimiento.
Adapta `HelpSectionView`, `MargiSectionScene` y `ExplanationConsentSwitch`
sin romper sus constructores o consumidores existentes. Los resultados y el
cierre conservan los parámetros inyectados de los tests.

Mantiene Original/Claro, citas, alerta de números, estados de carga y error,
cancelación, límite de explicación y Explícalo tú opcional. No se envía texto
por escribir o abrir la hoja. El teclado, la altura de viewport y el scroll
del caret conservan un único conjunto de restricciones compatible.

OCR conserva sus cinco fases y los controles editables. Sustituye la referencia
inexistente `RepasoHeroCard` por una vista local o una adaptación de
`MargiSectionScene`, sin depender del cuestionario de Sebas. Mantiene el grupo
recibido, reconocimiento local, preview por página, páginas vacías, descarte,
guardado en el contexto actual, cancelación y errores.

Las filas OCR variables conservan orden y scroll vertical con Guardar
alcanzable. Las constraints por fase se activan con un ancestro común y se
retiran antes de cambiar de fase. La aceptación cubre todos los estados,
teclado/consentimiento en Ayuda y descarte/guardado explícito en OCR.

## Integración del orquestador

Los callbacks entregan un resultado a revisar, no una prueba de aceptación.

1. Identificar task, attempt e informe final. Comparar el resultado con las
   rutas autorizadas y el snapshot anterior; preservar cambios desconocidos.
2. Revisar factories, estados y XML de una escena. Registrar cada fuente y
   recurso una sola vez en el target y comprobar Custom Class/ID/outlets.
3. Tras liberar Worker 1 su archivo, conectar rutas pendientes, adaptar los
   constructores usados por tests y retirar el montaje legacy identificado.
   Mantener las aserciones y ejecutar las rutas de producción.
4. Completar la escena de contenedor en Main conservando su Tab Bar inicial:
   host de contenido, lanzamiento con marca y arte dinámico, y estado de error.
   SceneDelegate crea el contenedor con sus dependencias y una sola ventana.
5. Conservar observadores únicos, importador, contexto, cliente, auth, analytics,
   biblioteca por defecto y preparación de audio. No añadir un segundo arranque
   automático a Info.plist ni repetir importaciones.
6. Migrar la estructura pendiente de SelectionActionsBar si sigue programática,
   conservando sus callbacks y la selección exacta. No tocar el contenido
   dinámico de bloques ni los archivos que pertenecen a Villa y Sebas.
7. Corregir hallazgos pequeños directamente. Para una falla sustancial, usar
   como máximo una corrección consolidada y acotada por entrega; no abrir
   una cadena de agentes o relecturas sin un defecto concreto.

## Verificación, permisos y límites

En Linux se validan XML, IDs y destinos, conexión con símbolos Swift, coder de
vistas, recursos, registros únicos, cambios de lógica y diff. Los informes
separan implementación, comprobación estática y ejecución nativa.

Este Linux no tiene Xcode. Al terminar la integración se detectó el Mac de
Cristopher vinculado, alcanzable y con acceso `approval-required`. El traslado
del hilo permite continuar la validación nativa con ese permiso. Ningún worker
Linux compiló con Xcode, instaló un simulador ni llamó a proveedores. No se
promete igualdad visual por XML.

El integrador concentra macOS o Actions cuando exista acceso y autorización
aplicable. Usa las suites y modos existentes: lector/herramientas,
`reader-experience`, `ocr`, `visual` y finalmente `full`. Cada captura compara
mismo dispositivo, iOS, datos, tema, tamaño y estado. La elección automática
del workflow puede cambiar y no basta para comparar dos capturas.

La autorización de implementación y runtime full-access no publica el código.
Se conservan las reglas de AGENTS.md para commits, ramas, push y workflow.
No se han autorizado proveedores, nuevas cuentas ni cambios de infraestructura.

Cada entrega final identifica archivos, factory, navegación, recursos,
comprobaciones ejecutadas con exit codes, evidencia visual real o pendiente,
limitaciones y el SHA más cualquier diff local. Los 216 tests iOS y 72 backend
históricos no se atribuyen a estos cambios.
