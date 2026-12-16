# Margen · Plan de migración a Storyboard

> La estructura actual en la rama V9 consolida las escenas en cinco Storyboards. Consulta [la guía V9](../docs/v9-academico.md). Las versiones y estados de entrega que siguen registran la etapa de integración anterior.

> **Cierre nativo de Cristopher, 2026-12-15:** suite XCTest 219/219 y galería actual 95/95 en iOS 27.2. El fixture integrado acota el TXT en memoria a un párrafo y la referencia visual de esa captura no es equivalente. Consulte la [validación nativa y sus límites](validacion-nativa-cristopher.md).

Este plan conserva las siete responsabilidades de cada integrante y aprovecha
los avances y borradores de Sebas. La revisión del 15 de diciembre de 2026 usa
`main` en `9a91be3` y los paquetes publicados en `db3cdfb`.

La [preparación y el plan de ejecución de Cristopher](plan-cristopher.md)
registran la base acordada y la extracción de nueve clases en el diff local.
La compilación, las pruebas y la revisión visual del candidato están cerradas según la validación enlazada arriba. La preparación no inició workers ni migró las cinco escenas pendientes. La
[etapa de ejecución autorizada](ejecucion-cristopher.md) amplía los contratos
y asigna los tres workers en full access.

La [entrega local de Cristopher](entrega-cristopher.md) registra las cinco
escenas integradas y los componentes del contenedor y lector. La validación
actual registra la suite XCTest completa y 95 PNG; cada comparación visual
se interpreta según la equivalencia del estado y contenido.

Seguimos usando UIKit, Swift e iOS 17+. Trasladamos la estructura visual estable
a escenas editables de Storyboard. Swift conserva datos, acciones, navegación,
estados y dibujo dinámico. Los XIB recuperados sirven como material para las
escenas y para componentes reutilizables.

## Base común y avance

La base de desarrollo es `9a91be3`, que contiene el PR #23 de Sebas y el plan
del PR #22. El código de la app coincide con `0a93584`. Los ZIP de `db3cdfb`
están publicados en su rama y todavía no están en `main`. Se pueden descargar
por los enlaces de [recuperación](recuperacion.md) sin cambiar la base.

| Responsable | Implementado en la base | Pendiente de migración | Responsabilidades |
| --- | --- | --- | --- |
| [Sebas](sebas.md) | Inicio, Biblioteca, Cuenta y Mi Repaso | Opciones, progreso y cuestionario | 7 |
| [Villa](villa.md) | Ninguna de sus escenas migrada | Notas, detalle, imagen, PDF, búsqueda, contenidos y narración | 7 |
| [Cristopher](cristopher.md) | Tab Bar y Navigation Controllers | Contenedor parcialmente resuelto y cinco herramientas centrales | 7 |

El total comprende 19 pantallas y 2 contenedores. Hay cinco responsabilidades
con implementación en Interface Builder, una parcialmente resuelta y quince
con borradores. Los acabados visuales y la aceptación de cada recorrido se
registran por separado. No reconstruir las cuatro escenas de Sebas ni el grafo
de `Main.storyboard`.

## Qué puede empezar cada uno

Cada integrante puede descargar su ZIP y revisar el diseño inmediatamente.
La separación inicial afecta a las clases compartidas, por eso se realiza
antes de integrar sus modificaciones Swift.

1. Cristopher prepara una entrega pequeña con la separación de clases, los
   nombres de archivos acordados y la compilación de la base resultante.
2. Sebas revisa sus cuatro escenas existentes y prepara la adaptación de
   importación y cuestionario en sus propios recursos. Tras la extracción,
   integra los cambios de Opciones en su clase asignada.
3. Villa revisa `NoteEditorView.xib` y `ReaderNoteDetailView.xib`, prepara
   `Notas.storyboard` y adapta los hunks a las clases extraídas cuando estén
   disponibles. Después sigue con imagen y PDF.
4. Cristopher conecta una escena de Notas desde el lector actual y comienza
   Ajustes y el lector usando sus borradores. Conserva Main y su inyección de
   dependencias.
5. Cada uno entrega escenas pequeñas con datos, acciones y evidencia del
   recorrido. Cristopher integra y registra recursos de forma centralizada.

## Secuencia de entregas

Las entregas coordinan dependencias sin cambiar el reparto de trabajo.

| Entrega | Sebas | Villa | Cristopher | Resultado que revisar |
| --- | --- | --- | --- | --- |
| 0. Base | Revisar las cuatro escenas integradas y su ZIP | Revisar el ZIP y preparar Notas | Separar clases y resolver rutas de recursos | Clases y archivos asignados, base que compila |
| 1. Primera escena | Opciones y progreso de importación | Editor y detalle | Conectar Notas y migrar Ajustes | Importar sin audio, guardar una nota, cambiar ajustes |
| 2. Lectura | Estados internos del cuestionario | Imagen y PDF | Lector y posición en ambos modos | Leer, ampliar imagen, abrir PDF y volver al punto |
| 3. Herramientas | Repaso desde pestaña y hoja | Buscar y Contenidos | Ayuda con IA | Cita vuelve al resultado, búsqueda localiza, ayuda respeta el fragmento |
| 4. Cierre | Acabados y errores de sus siete vistas | Narración | Audio, OCR y cierre del contenedor | Consentimientos, pausa, continuación, descarte y retorno |
| 5. Revisión conjunta | Importación y Repaso | Herramientas y notas | Integración y comparación visual | Recorridos y evidencia de entrega registrados |

El lector y el cuestionario son los frentes más complejos. Revisar sus
borradores desde la primera entrega aunque la integración llegue después.

## Guías de trabajo

Cada ficha conserva los datos, callbacks y criterios de sus siete vistas.
Los nombres propuestos se mantienen para que los módulos tengan referencias
estables. Acordar cualquier cambio de nombre con quien conecta la pantalla.

- [Sebas](sebas.md)
- [Villa](villa.md)
- [Cristopher](cristopher.md)
- [Preparación y plan de ejecución de Cristopher](plan-cristopher.md)
- [Ejecución detallada de Cristopher con tres workers](ejecucion-cristopher.md)
- [Entrega local y validación nativa de Cristopher](entrega-cristopher.md)
- [Borradores y evidencia revisada](recuperacion.md)
- [Separación, navegación e integración](integracion.md)

## Verificación y límites

Se confirmó el resultado completo de `0a93584` en iOS 26 con 216 pruebas iOS
y 72 del backend aprobadas. También existen ejecuciones fallidas que se
documentan en [recuperación](recuperacion.md#evidencia-de-ci). Los borradores
solo pasaron comprobaciones estáticas durante esta revisión. La fidelidad
visual y la apertura en Interface Builder siguen pendientes.

Linux puede ejecutar los agentes y revisar XML y parches. Xcode, simulador
y pruebas nativas se ejecutan en macOS local o GitHub Actions. Centralizar
esas compilaciones para evitar siete trabajos Xcode simultáneos en el Mac.
Este plan no inicia agentes ni cambia las reglas de ramas del repositorio.

## Contexto de producto

Preservar lectura local, texto original, posición y voz del iPhone sin red.
Mantener las tres pestañas y su navegación independiente. Pedir consentimiento
por acción para IA y audio, y por separado para Repaso y audio del libro.
Mantener Explícalo tú opcional. Las tarjetas, estados y celdas pertenecen
a su pantalla. Los selectores, alertas y hoja de compartir siguen usando iOS.

- [Comportamiento y privacidad](../docs/product.md)
- [Arquitectura y datos](../docs/architecture.md)
- [Preparar Xcode](../docs/development.md#run-locally)
- [Reglas del repositorio](../AGENTS.md)
