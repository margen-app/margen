# Margen V6.1 · Reading Companion

La revisión parte de `21a59028dda128c4ef678f2e6a1c6074e95523f7` en `feat/sebastian-margen-v6-companion`. El [build 55.1](https://github.com/margen-app/margen/actions/runs/48679033930) compiló en Xcode 16.4, exportó 63 PNG y el ZIP ARM64, y ejecutó 71 pruebas de backend y 175 de iOS. El backend pasó. XCTest registró 54 aserciones fallidas en dos métodos. Las observaciones visuales de esta revisión corresponden a esas capturas nativas del build 55.1.

## Comparación de composición

| Pantalla | Build 55.1 | Composición de V6.1 |
| --- | --- | --- |
| Inicio | La bienvenida queda dentro de un rectángulo lila. La cubierta es pequeña, el botón se separa de la obra y los accesos inferiores repiten destinos. | El saludo ocupa el lienzo. Margi se apoya en una forma lila asimétrica. Cubierta, título, posición y acción forman una sola unidad. «Elegir otro texto» pertenece a la obra, «Repasar lo leído» al final del ritual e «Importar un texto» conserva su acción directa. |
| Racha | La cuadrícula histórica lleva todo el peso visual del calendario. | El registro de los últimos siete días abre el diario con marcas y trazos. Las 13 semanas siguen debajo y usan los mismos registros locales. El texto accesible resume los días con registro. |
| Biblioteca | La obra destacada y las demás se leen como variaciones de una misma fila. | La obra actual abre la colección con cubierta de 101 × 134 pt. Las demás se muestran en un estante de dos columnas a partir de 390 pt de viewport, o en una columna en pantallas más estrechas y con tamaños de accesibilidad. Los títulos y acciones pertenecen a cada obra. Las cubiertas tipográficas de respaldo llevan la firma de Margen. |
| Mi repaso | Una tarjeta lila anuncia la obra, luego aparece la lista de textos y parte del historial queda bajo la cápsula. | La sección guardada, cuando se puede resolver, domina una ficha de cuaderno con una regla oliva. La obra y las acciones quedan debajo. Los repasos guardados forman un registro en lila y su último intento debe quedar sobre la cápsula. |

La posición de Don Quijote se conserva. Inicio muestra los títulos en mayúsculas sostenidas con una caja más legible y limita el metadato a dos líneas en tamaños normales. VoiceOver recibe la referencia original completa y el tamaño accesible permite que ocupe más líneas. El flujo de Repaso sigue siendo la fuente de elegibilidad y de validación del material de una sección. Cuenta ya aparecía en la captura integrada. El fixture específico de Inicio ahora instala el callback de Cuenta y comprueba su presencia.

## Referencias observadas

| Referencia | Decisión aplicada |
| --- | --- |
| Finch | Los fondos curvos dejan espacio al personaje y lo vinculan al hábito. Margi acompaña la bienvenida sobre una superficie independiente, con su recurso oficial. [App Store](https://apps.apple.com/us/app/finch-self-care-pet/id1528595748) |
| Headspace | Las siluetas redondeadas y las áreas abiertas sostienen el descanso visual. Se usan en la escena de Margi y se deja el título sobre el lienzo. [App Store](https://apps.apple.com/us/app/headspace-sleep-meditation/id493145008) |
| Headway | La separación entre continuar y explorar da más escala a las cubiertas. Biblioteca aplica esa diferencia entre la obra actual y el estante. [App Store](https://apps.apple.com/us/app/headway-daily-micro-learning/id1457185832) |
| Duolingo | Las marcas visibles comunican avance sin depender del color. El ritual semanal diferencia registros con un signo y Mi repaso mantiene el reconocimiento de Margi tras una finalización real. [App Store](https://apps.apple.com/us/app/duolingo-language-lessons/id570060128) |
| Apple Books | Una cubierta y un título pueden encabezar por sí solos una zona de lectura. Se conserva el paso nativo al lector y el regreso a su pila. [App Store](https://apps.apple.com/us/app/apple-books/id364709193) |
| Matter | El hábito se entiende mejor al mostrar un periodo breve antes del historial. La racha muestra los siete días recientes y mantiene las 13 semanas al desplazar. [App Store](https://apps.apple.com/us/app/matter-reading-app/id1501592184) |

Las láminas sirven para evaluar composición estática. El feedback al continuar es háptico y la transición al lector sigue siendo la de UIKit, con una presentación inmediata si se activa Reducir movimiento. La selección de pestañas y el reconocimiento de Margi conservan sus alternativas sin movimiento. La transición de portada compartida y las animaciones definitivas de Villa quedan para revisión en dispositivo.

## Regresiones del build 55.1

- **Escuchar.** Con Dynamic Type máximo, la fila asignaba al botón de velocidad ancho sobrante y comprimía el grupo de tiempos. La etiqueta de tiempo transcurrido llegó a 1 pt frente a 94,316 pt necesarios y «Reproduciendo» tuvo 261 pt frente a 288,61 pt. La columna fija de tiempos y los márgenes aumentaban la altura a 262–290,33 pt. El reproductor reserva el ancho intrínseco del botón, mide los tiempos y redistribuye velocidad y transporte según el espacio. El límite de 250 pt y las comprobaciones de texto, controles y superficie de lectura se conservan.
- **Guía de línea.** Las tres diferencias entre el centro de la guía y el primer caret fueron exactamente 335, 235 y 325 pt. Coinciden con los tres orígenes verticales del segundo bloque. El error se reprodujo en la medición inicial del fixture, mientras las comprobaciones después del desplazamiento pasaron. La referencia ahora usa las filas renderizadas por TextKit, convertidas al viewport, y comprueba además la altura y posición del caret dentro de esa fila. La guía de producción permanece como en V5.3. La confirmación del fixture revisado requiere simulador.

## Evidencias y comprobaciones

Se conservan los 63 nombres del build 55.1. El manifiesto espera **65 PNG en `full`**, **56 en `visual`**, **1 en `ocr`** y **27 mínimos en `inspect`**. Las dos evidencias nuevas son `MargenOffline-v61-repaso-final-claro.png` y `MargenOffline-v61-repaso-final-oscuro.png`. El fixture desplaza al final y comprueba que el intento guardado queda completo por encima de la cápsula.

| Duplicado exacto en 55.1 | Tratamiento |
| --- | --- |
| `repaso-oscuro` y `navegacion-repaso-oscuro` | Mismo estado oscuro sin posición guardada. Se mantienen ambos nombres porque uno verifica la pantalla y el otro las pilas y selección nativa. Las nuevas capturas muestran el extremo del historial. |
| `ayuda-fragmento-oscuro` y `ayuda-editor-oscuro` | El desplazamiento alcanzaba el mismo encuadre en ambas. La evidencia de editor ahora exige foco, desplazamiento y un borrador local, sin envío. |

Continúan los 175 métodos iOS de referencia. Se agregan dos, para comprobar el alcance y las acciones propias de cada obra en el estante, y el final del historial en la pila real. La cobertura existente de Inicio añade Cuenta, las acciones por estado, el CTA visible con texto grande y el resumen de siete días junto a las 13 semanas. Mantener el registro de ambos carriles de ancho, las tres pilas, los recursos de Margi, la carga local con caché y la geometría de la cápsula es parte de la revisión del diff.

En Arch Linux pasaron 71 de 71 pruebas de backend con PostgreSQL 17 temporal. La revisión estática comprobó sintaxis Swift con Tree-sitter, XML de Storyboards, actionlint y exportación parcial a partir de un PNG del 55.1. Los pares de texto de la paleta revisados alcanzan al menos 5,13:1 en claro y 7,58:1 en oscuro según sus valores RGB. Esas comprobaciones no sustituyen la compilación UIKit ni las pruebas interactivas.

Tras autorizar la publicación de la rama, el modo `visual` sirve para revisar las capturas y `full` para verificar también las regresiones y el ZIP ARM64:

```bash
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v6-companion -f mode=visual
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v6-companion -f mode=full
```

Comprobar el SHA de `BUILD-INFO.json` frente al commit local. La aprobación visual se basa en las nuevas capturas nativas. La rotación, VoiceOver, movimiento, menú de obras en iPad y contraste sobre la cápsula translúcida requieren revisión interactiva en iOS.
