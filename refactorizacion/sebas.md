# Sebas · Inicio, Biblioteca, importación, cuenta y Repaso

[Plan general](README.md) · [Preparación y entrega](integracion.md)

Inicio, Biblioteca, Cuenta y Mi Repaso se conservan desde el PR #23.
Cuestionario ahora usa las escenas declaradas en [Repaso.storyboard](../Margen/Views/Repaso.storyboard).
[Importacion.storyboard](../Margen/Views/Importacion.storyboard) contiene las
escenas de Opciones y Progreso. El PR #27 de Cristopher separó la clase de
Opciones y registró su fuente. Los originales recuperados siguen disponibles
en el [paquete de Sebas](recuperacion.md#procedencia-y-descarga).

## Material y primera entrega

Biblioteca llama los métodos de creación de Opciones y Progreso con sus
dependencias. Ambos cargarán sus escenas cuando `Importacion.storyboardc`
esté en el bundle. Hasta el registro, las dos rutas conservan su layout UIKit.
La prueba de Opciones cubre el interruptor apagado al abrir y un solo callback
al confirmar con ambos valores o al cancelar.

| Responsabilidad | Estado en la base | Trabajo concreto |
| --- | --- | --- |
| Inicio | Implementada | Revisar el canvas, los estados vacíos y la racha con datos reales |
| Biblioteca | Implementada, LibraryDocumentCell.xib registrada | Revisar el canvas del XIB y la importación |
| Opciones | Escena y controlador extraído conectados desde Biblioteca | Registrar el storyboard y verificar las dos decisiones de audio y la cancelación desde la escena |
| Progreso | Escena, controlador y llamada implementados | Registrar el storyboard y probar recuperación y apertura por UUID desde la hoja nueva |
| Cuenta | Implementada | Revisar el canvas y probar sesión con configuración de equipo |
| Mi Repaso | Implementada | Revisar el canvas y reabrir un intento guardado |
| Cuestionario | Selección, consentimiento, generación, preguntas, error y resultados declarados | Validar ejecución, capturas y canvas |

Las vistas reutilizables de pregunta y resultado proceden de los XIB
recuperados y están declaradas como escenas reutilizables en el storyboard
que ya se copia al target. Las siete casillas marcan la aceptación completa,
incluida la revisión gráfica.

## Orden de trabajo

El nombre de cada clase es también el Storyboard ID propuesto. Los enlaces apuntan al código de partida.

- [ ] **1. Inicio** en `Inicio.storyboard` · [`HomeViewController`](../Margen/Views/HomeViewController.swift)

  Revisar el scroll, encabezado, Margi, tarjeta de lectura o biblioteca vacía, accesos rápidos, aviso de importación y [racha](../Margen/Views/StreakCardView.swift). Conservar contexto, importador, racha y acciones para abrir Biblioteca, lector, Repaso, cuenta e importación. Probar con y sin documento reciente.

- [ ] **2. Biblioteca** en `Biblioteca.storyboard` · [`LibraryViewController`](../Margen/Views/LibraryViewController.swift)

  Revisar la tabla, encabezado, resumen, importación, estado vacío y celdas de lista y estantería existentes. Revisar portadas, menú, reanudación y eliminación. Mantener contexto, importador, cliente y onOpenReader con el ID elegido. Comprobar que la última fila no queda tapada por las pestañas.

- [ ] **3. Opciones de importación** en `Importacion.storyboard` · [`ImportOptionsViewController`](../Margen/Views/ImportOptionsViewController.swift)

  Usar la clase extraída. Recibir fileName después del selector de iOS. Mostrar la explicación del audio del libro y el interruptor apagado. onCancel descarta y onConfirm devuelve wantsBookAudio. Comprobar que rechazar audio permite importar.

- [ ] **4. Progreso** en `Importacion.storyboard` · [`ImportProgressViewController`](../Margen/Views/LibraryViewController.swift)

  Conservar importer, context, consumeFirstAnimation y onOpen. Representar avance, interrupción, recuperación y finalización. Abrir el documento correcto sin iniciar otra importación al volver.

- [ ] **5. Cuenta** en `Cuenta.storyboard` · [`AccountViewController`](../Margen/Views/AccountViewController.swift)

  Recibir auth y analytics del contenedor. Conservar acceso, registro, sesión, gestión de cuenta y consentimiento de estadísticas. Revisar errores y teclado. Cerrar sin iniciar sesión debe permitir seguir leyendo.

- [ ] **6. Mi Repaso** en `Repaso.storyboard` · [`RepasoHomeViewController`](../Margen/Views/RepasoHomeView.swift)

  Usar context, onOpenLibrary, onOpenRepaso y onOpenReader. Mostrar documento reciente, selección, intentos guardados y estado vacío. Distinguir iniciar un repaso de reabrir una sesión existente.

- [ ] **7. Cuestionario** en `Repaso.storyboard` · [`RepasoViewController`](../Margen/Views/RepasoView.swift)

  Diseñar selección, consentimiento, generación, preguntas, error y resultados dentro de la escena. Conservar context, documentID, client, currentParagraphID, initialSessionID, analytics y onOpenCitation. Respetar showsCloseButton y usesCompanionResults según la entrada. Mantener la validación de citas y el puntaje local.

## Integración con Cristopher

- El [parche de registro](sebas-registro-importacion.patch) añade `Margen/Views/Importacion.storyboard` a Copy Bundle Resources. En esta base, comprueba el parche con `git apply --check --unidiff-zero refactorizacion/sebas-registro-importacion.patch` y revisa las cuatro altas antes de aplicarlo. Sus IDs y clases son `ImportOptionsViewController` e `ImportProgressViewController`. Opciones recibe `fileName` y expone `onCancel` y `onConfirm(Bool)`. Progreso usa el importador y contexto vigentes y devuelve el UUID del documento. El PR #27 ya registra el Swift de Opciones.
- El cuestionario ofrece `RepasoViewController.instantiate(context:documentID:client:currentParagraphID:initialSessionID:showsCloseButton:usesCompanionResults:analytics:onOpenCitation:)`. Los puntos de entrada actuales conservan sus inicializadores y cargan la misma selección declarada. Cristopher puede conectar la factory en la pestaña y en la hoja. Al abrir una cita, devuelve el UUID de párrafo al flujo que conserva el documento. Atrás recupera el resultado anterior.

Referencias de comportamiento en [importación](../MargenTests/ImportAndMigrationTests.swift), [eliminación](../MargenTests/LibraryDeletionTests.swift) y [Repaso](../MargenTests/RepasoViewTests.swift).

## Registro de entrega

| Escena | Revisión Git y entorno | Recorrido | Resultado y evidencia |
| --- | --- | --- | --- |
| Inicio, Biblioteca, Cuenta y Mi Repaso | `0a93584` · Xcode 26.6, iPhone 17 Pro, iOS 26.5 | Arranque, navegación, Cuenta, estados vacíos y texto grande | 216 XCTest y 72 pruebas de backend aprobadas. Canvas pendiente. [Full de referencia](https://github.com/margen-app/margen/actions/runs/49613737978) |
| Opciones y Progreso | Base del PR #27 incorporada al PR #26 | Dos escenas y rutas conectadas. Prueba de confirmación y cancelación de Opciones. | Pendientes el registro y la ejecución de ambas escenas desde el bundle. |
| Cuestionario | `a833511` · Xcode 16.4, iOS 18.5 | Selección, cambio de fase y consentimiento | Compiló y ejecutó 216 XCTest. Se reprodujo un exceso del marco del interruptor por redondeo y se detectó que la selección anterior seguía montada al mostrar Consentimiento. La revisión posterior corrige ambos puntos y mantiene las aserciones. [Ejecución](https://github.com/margen-app/margen/actions/runs/49664782246) |
| Cuestionario | `cfe4b80` · Xcode 16.4, iOS 18.5 y Xcode 26.6, iOS 26.5 | Selección, consentimiento, preguntas, resultado y retorno desde cita | 216/216 en iOS 18.5. En iOS 26 pasó Repaso y hubo un caso fallido en la guía de línea del lector. La galería permitió detectar un símbolo ausente en la tarjeta de cita y corregirlo en una revisión posterior. [iOS 18.5](https://github.com/margen-app/margen/actions/runs/49666931947) · [iOS 26](https://github.com/margen-app/margen/actions/runs/49670528646) |
| Cinco vistas activas de Sebas | `ebc6dbe` · Xcode 26.6, iOS 26.5 | Repaso, símbolo de cita, Inicio, Biblioteca, Cuenta y Mi Repaso | 216 XCTest, 72 pruebas backend y 95 capturas. También aprobó la captura de la guía de línea. [Full iOS 26](https://github.com/margen-app/margen/actions/runs/49707966282) |

## Sustentación individual

1. Abre los cinco Storyboards en Xcode y usa Document Outline y Connections Inspector para señalar el controlador, los outlets, las acciones, el arte y las restricciones. En Biblioteca abre también el XIB de la celda y señala el identificador de reutilización.
2. Explica que Inicio obtiene la última lectura y la racha de datos locales. Biblioteca usa el contexto de Core Data para mantener tabla, selección y apertura por UUID. En Cuenta muestra el formulario y la validación de los campos con y sin sesión.
3. En Importación, señala el interruptor de audio apagado, el `Bool` del callback y el UUID que devuelve Progreso. El controlador observa la tarea existente y decide el estado, el mensaje y la acción disponible.
4. En Repaso, muestra documento e intentos guardados, las escenas del cuestionario y las filas reutilizables. Explica que el consentimiento se pide para la sección alcanzada, el servicio devuelve las preguntas y el modelo calcula y guarda localmente el resultado con la validación de citas.
5. Para el cotejo, usa iPhone 17 Pro con iOS 26.5 y el mismo tema, categoría de texto, documento y estado que la galería de referencia. Captura Interface Builder desde Xcode y el recorrido desde el simulador. Prueba modo oscuro, texto grande y retorno con la misma posición. [Galería de referencia](https://github.com/margen-app/margen/actions/runs/49613737978/artifacts/16916146596)
