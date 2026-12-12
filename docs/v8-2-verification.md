# Verificación de Margen V8.2

## Base y candidato

Se inspeccionó la galería del [build 68.1](https://github.com/margen-app/margen/actions/runs/48919137240), `b22cd65f74f326b7c770c1907b39a571571fce17`. Full completó 194 XCTest y 71 pruebas backend, una galería de 81/81 PNG y el paquete ARM64 de Appetize. `main` incorporó PR #18 en `83380bad78ce1868ccc72dc771be001e8d92de68`. El resultado histórico corresponde al build 68.1.

V8.2 conserva los **194 XCTest originales**. Suma tres métodos, para **197** en total, y amplía regresiones de paleta y geometría existentes. Los conteos de captura incluyen **85 Full**, **76 Visual**, 1 OCR, 27 mínimas de Inspect y sin galería obligatoria para los dos modos de diagnóstico. Se conservan los 81 nombres históricos. Los cuatro nombres nuevos son Inicio oscuro con contraste alto, navegación clara, navegación oscura con contraste alto y error de importación local. El manifiesto distingue nombre, tema efectivo, texto, contraste, transparencia efectiva y preferencia de sistema, origen de fixture, operación y SDK/runtime cuando están disponibles. La ruta nativa esperada según plataforma no demuestra cómo se ve el material.

La [comparativa](../design/v8-2/comparativa-68-1-conceptos.jpg) pone capturas verificadas de V8.1 a la izquierda y conceptos V8.2 a la derecha. Las [cuatro hojas conceptuales](v8-2-art-direction.md) no ejecutan UIKit. Las capturas nativas del candidato deberán sustituir las comparaciones de concepto para dar por cerrada la revisión.

## V8.2.1 · Restauración del lector

El mismo SHA `3aa4a62459ed66e1247b6bde48c232617614f645` pasó **87/87** en Reader Experience con Xcode 16.4 e iOS 18.5 en el [build 70.1](https://github.com/margen-app/margen/actions/runs/49017168022). Full compiló con Xcode 26.6 e iOS 26.5 en iPhone 17 Pro y completó **196/197 XCTest**, **71/71 backend**, **85/85 capturas** y el ZIP de Appetize en el [build 73.1](https://github.com/margen-app/margen/actions/runs/49021416864). El log y el resumen exportado de `.xcresult` registran un solo fallo. Al regresar a Scroll, el helper devolvió el párrafo 16 y el primer texto de Páginas era el 15. Las capturas de ambos modos corresponden a otro recorrido del build. No registran el offset, el ID persistido ni los marcos de las celdas en el instante del fallo.

- El ancla de Páginas conserva el primer `ReadingBlockID` y el offset UTF-16 de la primera porción. El modelo guarda el UUID del párrafo al confirmar el avance. La restauración anterior podía consumir la solicitud con la tabla oculta o con filas estimadas, y la barra inferior cambiaba de altura al completar la animación. Los callbacks de la tabla también podían reportar progreso mientras esperaba una restauración. El registro histórico no distingue si UIKit llegó a sobrescribir el ancla o si el helper observó otra fila.
- Scroll aplica la solicitud con la tabla visible, la barra y el pie ya ajustados y la fila materializada. El callback de Scroll ignora notificaciones mientras queda una solicitud por aplicar. Se conserva el caret UTF-16 cuando la página empezaba dentro del bloque. Un giro pendiente al salir deja el paginador en la última página confirmada.
- La prueba original conserva la comparación con el primer texto de la página alcanzada. Ahora ordena por fila, exige que el texto intersecte el área útil de la tabla, y comprueba la identidad y la posición persistida. Un método adicional lleva el inventario a **198** y cubre partida de página dentro de un bloque, texto grande, márgenes amplios, áreas seguras, retorno a esa porción y retroceso. Los asserts de selección y el resto de la suite siguen disponibles.
- En Arch Linux se comprobó la sintaxis Swift, la integridad del diff y el inventario de métodos y evidencias. En macOS, ejecutar primero `reader-experience` con `ios26` y repetir con `default`. Después ejecutar `full` con `ios26`, verificar el resumen de XCTest y cotejar las 85 evidencias. En los dos runtimes comprobar retorno al bloque tras los giros Slide y Curl, con reducción de movimiento y con controles de selección y audio. La validación nativa de V8.2.1 queda pendiente.

Se contaron 164 advertencias de apariencia en 70.1 y 169 en 73.1. En 73.1 ninguna menciona `ReaderViewController` ni cae en el intervalo del test fallido. Dos grupos coinciden con las matrices de geometría de Inicio y Biblioteca, que montan y retiran controladores en ventanas de prueba. Los avisos de `UINavigationController` no aportan trazas que identifiquen un fallo de la navegación de producción. En el fixture de Repaso se retiró el par adicional `beginAppearanceTransition` / `endAppearanceTransition` tras `makeKeyAndVisible()` y se dejó a UIKit entregar el ciclo de aparición. Comparar el recuento por caso en la próxima ejecución y repetir el recorrido real de navegación antes de atribuir los avisos restantes.

## Revisión independiente y segunda pasada

| Área | Hallazgo | Ajuste / evidencia pendiente |
| --- | --- | --- |
| Identidad y composición | El original cargaba la misma pose y superficies similares en módulos distintos. La primera pasada conceptual superponía un enlace y su cita, y el título y firma en una cubierta. | Composiciones revisadas con separaciones más claras y áreas propias para tres acciones. Revisar adaptación a 320 pt y texto muy grande con UIKit. |
| Obsidian Paper | El fallback seleccionado apenas se distinguía de la superficie opaca. Sobre grafito secundario, texto terciario pequeño quedaba por debajo de 4.5:1. | Contorno inequívoco en alto contraste y texto secundario en affordances. Las cifras de [contraste](v8-2-obsidian-paper.md) corresponden a fondos opacos. |
| Barra nativa | Los tres viewports terminaban encima de la barra. Material simulado y preferencia global podían mezclarse en el manifiesto. | iOS 26 extiende el contenido bajo UITabBar y conserva el inset de llegada. Metadatos distinguen ajuste real y override. Revisar óptica, retorno y ausencia de solapes en iPhone. |
| Margi | En la exploración, Resting repetía la acción de Reading. Shadow/alpha merecían inspección sobre negro. | Resting se regeneró y los 13 PNG individuales se inspeccionaron sobre ambos fondos. La prueba comprueba que las poses de Repaso cargan el recurso previsto. |
| Lector, audio y accesibilidad | La cabecera del lector protege la visibilidad del título con tema forzado. Cambiarla a material nuevo sin probarla pondría en riesgo la validación previa. | Se conserva su apariencia de papel. Comprobar título, Back, pausar/reanudar, selección nativa, seguimiento, Curl y gesto de borde/área amplia en iOS 26. Probar consentimiento de Entender a 320/375/430 pt y Dynamic Type con teclado. |
| SQLite | AudioManifest y V2Migration dejaron de producir su aviso en 68.1. Otros cuatro fixtures aún eliminaban el directorio con Core Data abierto. | El commit `5ef7190` cierra el coordinador antes del borrado de marcadores, migración V1, progreso y Repaso persistido. Validar XCTest y log Apple. El cambio se limita a fixtures. |

La revisión independiente distinguió identidad, composición y contraste estático de resultados que dependen de material, accesibilidad, movimiento y audio en iPhone. No se adjudica una aprobación por porcentaje sin evidencia.

## Comprobaciones locales

- Backend **71/71**, sin omisiones, con Node 26.13.1 y PostgreSQL temporal en loopback. Código backend intacto.
- Pasaron Tree-sitter en los 20 Swift modificados, las comprobaciones XML y de enlaces de Storyboard, el catálogo de 13 PNG con alfa, actionlint y la prueba simulada del exportador (nombres históricos, metadatos y PNG truncado). Tree-sitter no comprueba el compilador ni los tipos e aislamiento de UIKit.
- Revisar primero `reader-experience` en SDK anterior. Después ejecutar Visual en ambos entornos y Full con Xcode 26. Ejecutar también Full con Xcode 16.4 si se requiere acreditar la suite completa en el entorno de compatibilidad. Escenas en 320, 375, 390, 393, 402 y 430 pt, alto contraste, Dynamic Type, Reduce Motion, Reduce Transparency, VoiceOver y rotación cuando aplique. Repetir navegación con teclado, última fila visible, regreso desde el lector y cambios en caliente de apariencia.
- En iPhone repetir [los 16 recorridos](v8-1-quality-audit.md#protocolo-de-iphone-para-emanuel). Separar captura, audio audible y signposts. Probar TXT, EPUB con cubierta, PDF original y OCR local; sin red, error, cancelación y retorno al ancla. Registrar tiempos, FPS y memoria solo después de medir.

## Herramientas y ruta autorizable

Se usaron Git/gh, ImageGen, local `margen-product-design`, los principios de `frontend-design` ya disponible, guía `skill-creator` para ampliar la skill, subagentes, Python/Pillow, Node, GitHub logs y referencias oficiales. Se verificó Figma MCP con perfil y búsqueda del kit Apple. Se creó un borrador vacío y la revisión automática rechazó escribir los conceptos del proyecto allí por falta de autorización explícita de transferencia. La exploración quedó en las láminas locales. MobileBuildMCP soporta el trabajo con Xcode en macOS, y no está operativo aquí. No hizo falta instalar otra skill de frontend.

Comandos para ejecutar únicamente tras autorización de publicación. Las ejecuciones comparten concurrencia, por lo que deben terminar antes de disparar la siguiente. Confirmar en cada resultado que el SHA coincide con `main` local y revisar el manifiesto.

```bash
repo=margen-app/margen
ref=feat/sebastian-margen-v8-experience
git fetch origin &&
  git merge-base --is-ancestor origin/main main &&
  git merge-base --is-ancestor "origin/$ref" main &&
  git push origin "refs/heads/main:refs/heads/$ref"

# Ejecutar uno por vez y esperar a que termine antes del siguiente.
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=reader-experience -f toolchain=default
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=visual -f toolchain=default
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=visual -f toolchain=ios26
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=full -f toolchain=ios26
# Full adicional para acreditar compatibilidad.
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=full -f toolchain=default
```

[Capas por plataforma](v8-2-liquid-glass.md) · [Procedencia de Margi](v8-2-margi-assets.md) · [Referencias visuales](v8-2-design-references.md)

## Registro local

- SQLite de pruebas · `5ef71904d6b8e015839eecff0849a56ca3984260`
- Document Alive direction and add contextual Margi artwork · `dc234ba23cd709e19f8c601862615e17cb804ad0`
- Apply Obsidian Paper and refine the UIKit reading companion · `0ac6dde1db851d69dbe20c1540afc89d1959c85c`
- La verificación y el workflow quedaron en el commit que contiene este registro.
