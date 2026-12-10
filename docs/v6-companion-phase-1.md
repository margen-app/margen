# Margen V6 · Reading Companion, fase 1

La dirección C define la identidad de las tres raíces. El reparto 75/15/10 orienta decisiones de producto. Reading Companion aporta el ritual de regreso, el color y los momentos de Margi. Living Editorial aporta las cubiertas y el ritmo de los archivos. Immersive Intelligence mantiene los controles en segundo plano y protege la lectura. [Moodboard aprobado](../design/exploration/screens/c-moodboard.png) · [Criterios de movimiento](../design/exploration/movimiento.md)

## Investigación aplicada

Se inspeccionaron láminas oficiales de App Store, las referencias del equipo y el archivo UIKit de V5.2. Las piezas externas sirvieron para estudiar la presentación. La evaluación de comportamiento queda en el simulador y dispositivo. Los recursos gráficos de la aplicación proceden de Margen y de los archivos del lector.

| Referencia | Decisión aplicada |
| --- | --- |
| Finch · compañía y hábitos | El personaje le da sentido al regreso. Margi aparece al recibir al lector, en el vacío de Repaso y en un resultado completado. [Finch](https://apps.apple.com/us/app/finch-self-care-pet/id1528595748) |
| Headspace · color y descanso | El oscuro combina ciruela y luz cálida, con lila solo en superficies que agrupan una acción. [Headspace](https://apps.apple.com/us/app/headspace-sleep-meditation/id493145008) |
| Duolingo · respuesta al éxito | Hay una confirmación discreta al completar un repaso real, sin sistema de puntos o premios. [Duolingo](https://apps.apple.com/us/app/duolingo-language-lessons/id570060128) |
| Headway · colección | Cubierta, título y formato diferencian la obra. La lista tiene una obra destacada y filas editoriales abiertas. [Headway](https://apps.apple.com/us/app/headway-daily-micro-learning/id1457185832) |
| Matter · retorno y audio | Se prioriza el retorno al punto guardado. El transporte permanece en el lector de V5.3. [Matter](https://www.getmatter.com/) |
| Readwise Reader · ayuda localizada | La asistencia contextual sigue asociada al fragmento. Su diseño se evalúa en fase 2. [Readwise Reader](https://readwise.io/read) |
| Apple Books · lectura y navegación | Los destinos y las pilas siguen siendo nativos. El marco nuevo respeta el tema elegido al entrar al lector. [Apple Books](https://apps.apple.com/us/app/apple-books/id364709193) |
| Stoic · ritual cotidiano | La racha pasa a una banda oliva con información real e historial, por debajo de la obra actual. [Stoic](https://www.getstoic.com/) |

[Referencias visuales de la exploración](../design/exploration/referencias.md) · [Human Interface Guidelines de Apple](https://developer.apple.com/design/human-interface-guidelines/accessibility)

## Cambios frente a V5.3

| Pantalla | V5.3 | V6 fase 1 |
| --- | --- | --- |
| Inicio | Continuar, accesos ilustrados y calendario como módulos separados. | Escena de bienvenida con Margi, luego obra y posición guardada, CTA ámbar y banda de actividad con las 13 semanas. Cuenta mantiene su acceso. Biblioteca, Importar y Repaso forman un índice liviano; Importar lleva al selector nativo. |
| Biblioteca | La mayoría de las filas eran bloques de fondo saturado con un tratamiento similar. | Una obra destacada entre filas separadas por reglas. La cubierta del EPUB y la primera página del PDF provienen del archivo local. TXT tiene una cubierta tipográfica propia. Se mantienen formato, estado, importación, recuperación y eliminación. |
| Mi repaso | El siguiente paso y la historia compartían la gramática de tarjetas. | El avance guardado determina la oportunidad de repaso, los títulos y los intentos se distinguen en dos índices. La sección y la validación de material siguen en el flujo de Repaso. El resultado conserva puntuación y citas y añade un reconocimiento cuando se abre desde su pestaña. |
| Navegación | Cápsula, burbuja, reserva inferior, variante opaca y tres pilas nativas. | La misma geometría con superficies de ciruela y lila, colores adaptativos y la variante opaca para Reducir transparencia. |

La tipografía de producto sigue siendo Plus Jakarta Sans. Los pares de texto utilizados como base en claro y oscuro tienen pruebas de contraste 4,5:1. Las preferencias tipográficas del lector se conservan. La portada y PDF se resuelven con Readium y PDFKit en tareas de utilidad, con caché acotada en memoria y cancelación de la actualización visual al reciclar. El cliente de portadas rechaza las solicitudes HTTP. El tratamiento tipográfico queda disponible si el archivo está ausente, se está importando o carece de cubierta.

### Movimiento en fase 1

- La selección nativa conserva su transición de 200 ms con alternativa inmóvil.
- El cambio del contador de la racha usa una disolución de 160 ms solo cuando cambia el dato real y la vista está montada.
- Margi tiene un acento de opacidad de 200 ms tras completar un repaso nuevo desde la pestaña. La reapertura de un resultado muestra el reconocimiento estático. Reduce Motion usa esa misma versión estática.
- Abrir una obra conserva la transición de UIKit. El experimento de portada compartida, las animaciones definitivas de Villa y el movimiento de herramientas del lector se dejan para una revisión siguiente.

## Verificación y evidencia nativa

El código parte de V5.3 `75c3da673e8b61808ebe02f3f4ca600f4aa4968d` e integra `origin/main` hasta `e3deb128d6ef340c73b4aaa01026eeaada13172d`, un avance documental. La comparación histórica de composición se hizo con el [build 51.1](https://github.com/margen-app/margen/actions/runs/48630490579/attempts/1) del SHA `53e0250`. En la [ejecución de V5.3](https://github.com/margen-app/margen/actions/runs/48661083182), el job iOS terminó cancelado. No se atribuye al SHA de V5.3 una captura que corresponde al build 51.1.

Se preservó la suite y se actualizó la geometría de Inicio para comprobar la nueva fila o columna de accesos, el área de 44 pt, el montaje de Margi y las 13 semanas. Las nuevas pruebas cubren contraste, acciones distintas de Biblioteca e Importar y la oportunidad de Repaso tras guardar una posición. La captura integrada comprueba que los archivos bundled producen una cubierta EPUB y una miniatura PDF, con fallback tipográfico para TXT.

| Captura nueva | Estado esperado |
| --- | --- |
| `MargenOffline-v6-inicio-{claro,oscuro}.png` | Documento con posición guardada, portada EPUB, Margi y racha creada por el fixture local. |
| `MargenOffline-v6-biblioteca-{claro,oscuro}.png` | Los tres archivos bundled, con cubierta EPUB, miniatura PDF y cubierta tipográfica TXT. |
| `MargenOffline-v6-repaso-{claro,oscuro}.png` | Oportunidad que parte del avance y un repaso completado del fixture local. |
| `MargenOffline-v6-inicio-texto-grande.png` | Entrada con tamaño de accesibilidad máximo, Margi, flujo vertical y reserva de la barra. |

Se añaden siete PNG al manifiesto existente, con 54 previstos en `visual` y 63 en `full`. Los resultados previos de Repaso incluyen el reconocimiento estático de Margi en el fixture con resultado completado. Los modos `ocr` e `inspect` siguen disponibles. Arch Linux permite validar sintaxis y exportador. La compilación, ejecución de XCTest, inspección de capturas y validación de rotación, VoiceOver y materiales reales requieren macOS y un dispositivo o simulador. No se aprueba la dirección en UIKit hasta esa revisión.

Después de autorizar la publicación de la rama, ejecutar:

```bash
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v6-companion -f mode=visual
gh run list --repo margen-app/margen --workflow ios.yml --branch feat/sebastian-margen-v6-companion --limit 5
gh run download ID_DE_EJECUCION --repo margen-app/margen --name Margen-Visual
gh workflow run ios.yml --repo margen-app/margen --ref feat/sebastian-margen-v6-companion -f mode=full
```

Comparar `commit` en `BUILD-INFO.json` con `git rev-parse HEAD`. Revisar en tamaños comparables la portada, el título, la línea de retorno, el propósito de Margi, contraste y separación inferior. En iOS, comprobar picker, recuperación de importación, VoiceOver, tamaño grande, Reduce Motion, Reduce Transparency y retorno al documento o a una cita. La fase 2 requiere aprobación del equipo.
