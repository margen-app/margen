# Sebas · Inicio, Biblioteca, importación, cuenta y Repaso

[Plan general](README.md) · [Preparación y entrega](integracion.md)

Empieza por [Inicio](../Margen/Views/Inicio.storyboard) y [Biblioteca](../Margen/Views/Biblioteca.storyboard). Las dos escenas ya se cargan desde [AppDelegate](../Margen/App/AppDelegate.swift). Revisa qué controles están conectados y qué jerarquía se vuelve a montar en Swift antes de mover restricciones. Los puntos de revisión visual se deben confirmar en Xcode.

## Orden de trabajo

El nombre de cada clase es también el Storyboard ID propuesto. Los enlaces apuntan al código de partida.

- [ ] **1. Inicio** en `Inicio.storyboard` · [`HomeViewController`](../Margen/Views/HomeViewController.swift)

  Revisar el scroll, encabezado, Margi, tarjeta de lectura o biblioteca vacía, accesos rápidos, aviso de importación y [racha](../Margen/Views/StreakCardView.swift). Conservar contexto, importador, racha y acciones para abrir Biblioteca, lector, Repaso, cuenta e importación. Probar con y sin documento reciente.

- [ ] **2. Biblioteca** en `Biblioteca.storyboard` · [`LibraryViewController`](../Margen/Views/LibraryViewController.swift)

  Completar tabla, encabezado, resumen, importación, estado vacío y celdas de lista y estantería. Revisar portadas, menú, reanudación y eliminación. Mantener contexto, importador, cliente y onOpenReader con el ID elegido. Comprobar que la última fila no queda tapada por las pestañas.

- [ ] **3. Opciones de importación** en `Importacion.storyboard` · [`ImportOptionsViewController`](../Margen/Views/ReaderSheets.swift)

  Esperar la extracción de esta clase. Recibir fileName después del selector de iOS. Mostrar la explicación del audio del libro y el interruptor apagado. onCancel descarta y onConfirm devuelve wantsBookAudio. Comprobar que rechazar audio permite importar.

- [ ] **4. Progreso** en `Importacion.storyboard` · [`ImportProgressViewController`](../Margen/Views/LibraryViewController.swift)

  Conservar importer, context, consumeFirstAnimation y onOpen. Representar avance, interrupción, recuperación y finalización. Abrir el documento correcto sin iniciar otra importación al volver.

- [ ] **5. Cuenta** en `Cuenta.storyboard` · [`AccountViewController`](../Margen/Views/AccountViewController.swift)

  Recibir auth y analytics del contenedor. Conservar acceso, registro, sesión, gestión de cuenta y consentimiento de estadísticas. Revisar errores y teclado. Cerrar sin iniciar sesión debe permitir seguir leyendo.

- [ ] **6. Mi Repaso** en `Repaso.storyboard` · [`RepasoHomeViewController`](../Margen/Views/RepasoHomeView.swift)

  Usar context, onOpenLibrary, onOpenRepaso y onOpenReader. Mostrar documento reciente, selección, intentos guardados y estado vacío. Distinguir iniciar un repaso de reabrir una sesión existente.

- [ ] **7. Cuestionario** en `Repaso.storyboard` · [`RepasoViewController`](../Margen/Views/RepasoView.swift)

  Diseñar selección, consentimiento, generación, preguntas, error y resultados dentro de la escena. Conservar context, documentID, client, currentParagraphID, initialSessionID, analytics y onOpenCitation. Respetar showsCloseButton y usesCompanionResults según la entrada. Mantener la validación de citas y el puntaje local.

## Integración con Cristopher

Entregar los identificadores y los inicializadores de las pantallas raíz. Cristopher conecta la pestaña y la hoja de Repaso. Probar ambas entradas con el mismo documento. Al tocar una cita, devolver el ID de párrafo al flujo que conserva el documento. Atrás debe recuperar el resultado anterior. El consentimiento de Repaso cubre únicamente una sección acotada ya alcanzada.

Referencias de comportamiento en [importación](../MargenTests/ImportAndMigrationTests.swift), [eliminación](../MargenTests/LibraryDeletionTests.swift) y [Repaso](../MargenTests/RepasoViewTests.swift).

## Registro de entrega

Pendiente de implementación y revisión. Añadir una fila por escena o bloqueo.

| Escena | Revisión Git y entorno | Recorrido | Resultado y evidencia |
| --- | --- | --- | --- |
