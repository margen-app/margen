# Margen · Migración a Storyboard

El objetivo es que las 21 escenas propias de Margen se puedan abrir y editar en Interface Builder. Seguimos usando UIKit, Swift e iOS 17+. La composición visual estable pasa a Storyboard. Swift conserva datos, navegación, acciones, estados y dibujo dinámico.

**Punto de partida en `939ef59`** — 19 controladores se crean por código y 2 tienen escenas parciales. El total incluye 19 pantallas y 2 contenedores. Inicio y Biblioteca siguen pendientes de revisión visual. Los 16 storyboards de este plan incluyen los dos existentes. Los nombres restantes son propuestas. Este directorio documenta el trabajo pendiente.

## Por dónde empezar

1. Lee la [guía de integración](integracion.md) y abre tu ficha. Cada ficha es la lista de seguimiento de sus siete escenas.
2. Cristopher prepara los archivos compartidos. Mientras tanto, Sebas puede reparar Inicio y Biblioteca. Villa puede diseñar las escenas de Notas en su archivo propio y consultar los inicializadores actuales.
3. Después de la separación, sincronizar antes de editar clases extraídas. Integrar una escena pequeña de cada módulo primero para comprobar el paso de datos.
4. Marcar cada casilla solo después de completar la [revisión de entrega](integracion.md#entrega). Anotar evidencia o bloqueos en la ficha.

| Responsable | Recorrido | Archivos storyboard previstos | Escenas |
| --- | --- | --- | --- |
| [Sebas](sebas.md) | Inicio, Biblioteca, importación, cuenta y Repaso | Inicio, Biblioteca, Importacion, Cuenta, Repaso | 7 |
| [Villa](villa.md) | Notas, imágenes, PDF, búsqueda, contenidos y narración | Notas, Visualizadores, Busqueda, Contenidos, Narracion | 7 |
| [Cristopher](cristopher.md) | Arranque, pestañas, lector, ajustes, ayuda, audio y OCR | Main, Lector, Ajustes, AyudaIA, Audio, OCR | 7 |

## Orden de trabajo en paralelo

| Etapa | Sebas | Villa | Cristopher | Condición para avanzar |
| --- | --- | --- | --- | --- |
| 0. Preparación | Revisar las dos escenas existentes | Revisar entradas y salidas de Notas | Separar clases y registrar recursos | Cada archivo tiene un único responsable |
| 1. Primera conexión | Inicio y Biblioteca | Editor y detalle de nota | Contenedor y pestañas | Se abren las tres pestañas y se puede abrir y guardar una nota desde el lector actual |
| 2. Documentos | Opciones y progreso de importación | Imagen y página PDF | Lector y sus dos modos | Importar, abrir y volver al mismo punto funciona |
| 3. Herramientas | Cuenta y Mi Repaso | Búsqueda y Contenidos | Ajustes y ayuda | Buscar, abrir una nota y pedir ayuda conserva el texto seleccionado |
| 4. Cierre de escenas | Cuestionario | Narración | Audio del libro y OCR | Se puede volver de cada pantalla manteniendo el estado |
| 5. Integración | Importación y citas | Herramientas y retornos | Navegación y revisión conjunta | Los recorridos de entrega quedan documentados |

Las etapas ordenan las dependencias. Cada integrante puede seguir con su siguiente escena mientras otro termina la suya. El lector y Repaso concentran más estados internos. Conviene reservar tiempo para ambos desde el primer día.

## Alcance y referencias

Las tarjetas, celdas, barras, vistas de carga, errores y estados vacíos pertenecen a su escena. Los selectores de archivos, alertas, menús y la hoja de compartir de iOS se conservan como controles del sistema. Los nombres y rutas de las fichas corresponden a la base inicial. Quien mueva un archivo debe actualizar su enlace.

- [Comportamiento y privacidad](../docs/product.md)
- [Arquitectura y datos](../docs/architecture.md)
- [Preparar Xcode y el entorno local](../docs/development.md#run-locally)
- [Reglas del repositorio](../AGENTS.md)
