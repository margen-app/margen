# Margen V9 · proyecto académico

Abre `Margen.xcodeproj` y elige el esquema Margen. `Storyboards` contiene las cinco entradas visuales. `Controladores` reúne los controladores por responsabilidad. `Modelos`, `Servicios` y `CoreData` conservan las responsabilidades de datos y negocio. `Componentes` contiene las vistas auxiliares y sus XIB reutilizables. `Recursos` contiene libros de ejemplo, tipografías y animaciones. `Assets.xcassets` conserva los colores y las imágenes originales.

| Storyboard | Escenas |
| --- | --- |
| `Main` | Contenedor y lanzamiento, Tab Bar, Navigation Controllers, Inicio, Biblioteca, Mi Repaso y Cuenta |
| `Importacion` | Opciones y progreso, con estados de avance, interrupción y cierre |
| `Repaso` | Selección dentro del controlador real, consentimiento, generación, cuestionario y resultados. Las filas reutilizables se colocan debajo. |
| `Lector` | Lector, ajustes, ayuda del fragmento, audio del libro y OCR |
| `Herramientas` | Editor y detalle de notas, imagen, PDF, búsqueda, contenidos y Folio |

Las relaciones de `Main` muestran las tres pilas de navegación y el segue `MostrarCuenta`. Importación, Repaso y las herramientas de lectura reciben sus dependencias al crear la escena por identificador. El progreso de importación y las fases de Repaso responden a sus estados en Swift. Todos los caminos normales de la vista de cuestionario crean el controlador desde `Repaso.storyboard`.

En el canvas de `Main`, Inicio queda en la primera fila con el arranque y las pestañas a su izquierda. Biblioteca, Mi Repaso y Cuenta tienen cada una su fila. El arranque declara la imagen original de Margi y el nombre de la app en su propia escena. El controlador sigue retirando esa vista cuando la biblioteca termina de cargar.

## Referencias de clase aplicadas

- **PromedioApp y ComprasApp.** Los formularios conectan controles e IBAction a un controlador. En Margen, Opciones y Cuenta exponen las acciones reales desde la escena y mantienen la validación en sus controladores.
- **Recetas y MisTareasApp SCD.** Recetas usa segues de botón y código con un objeto seleccionado en `prepare`. MisTareas combina tabla, selección, edición y delegado. El `MostrarCuenta` existente sigue visible en Main. La apertura de documentos conserva el UUID y el contexto del lector.
- **TareasAppCCD.** La tabla reutiliza `TareaCell` y guarda con `viewContext`. Biblioteca usa la celda reutilizable de su XIB, `NSFetchedResultsController<ReadingDocument>` y el contexto real. El modelo activo de Margen se construye en Swift y conserva versiones, relaciones y migraciones. Un `.xcdatamodeld` activo requiere paridad comprobada en Apple de hashes y apertura de bases existentes.
- **T2 de Sebastian.** `AlumnosViewController` configura `AlumnoCell` y abre `mostrarDetalleAlumno` con el `AlumnoEntity` seleccionado en `prepare(for:sender:)`. Sus protocolos devuelven altas y ediciones. Margen conserva las relaciones de navegación en `Main` y abre cada lectura con el UUID que identifica el documento en Core Data. El T2 carga una entidad desde su `.xcdatamodeld`. Margen conserva su modelo activo y las pruebas de migración de almacenes.
- **ViajesApp.** Su Tab Bar define relaciones nativas a pilas independientes. `Main.storyboard` reúne ahora las tres raíces y Cuenta. El trabajo bloqueante y la actualización visual se mantienen separados al importar.
- **ClimaFavoritos.** Open-Meteo usa `URLComponents`, `URLSession` y modelos JSON. Margen mantiene `ReaderAPI` separado de las vistas y los consentimientos. Los datos locales siguen disponibles al faltar configuración de red.

Comprueba las referencias y el registro con `python3 scripts/check-v9-storyboards.py` y `python3 scripts/check-villa-storyboards.py`. Xcode y XCTest verifican el bundle y la ejecución. Revisa aparte Document Outline, Connections Inspector y el canvas desde una Mac.
