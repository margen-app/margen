# Margen V8.3 · Infraestructura de diseño

**Registro histórico, 12 de diciembre de 2026.** Preparación de herramientas y pruebas con muestras ficticias en Arch Linux. La referencia de código fue V8.2.1, `53d28be4a0735d23a37adbb8e4c9826d52e52b3a`. La referencia nativa de entonces era el Full 73.1 del SHA anterior, con 196/197 XCTest, 85/85 capturas y Appetize. [Verificación de V8.2.1](v8-2-verification.md) · [Build 73.1](https://github.com/margen-app/margen/actions/runs/49021416864) · [Estado y validación del candidato UIKit](v8-3-native-implementation.md#estado-del-candidato)

La preparación se apoya en [AGENTS.md](../AGENTS.md), [README.md](../README.md), la skill local y los precedentes de producto. Conserva la separación entre apariencia de la app y papel del lector, el papel semántico de Margi, la navegación nativa de iOS 26 y la compatibilidad de iOS 17–18. [Reading Companion V7](v7-reading-companion.md) · [Dirección Alive](v8-2-art-direction.md) · [Obsidian Paper](v8-2-obsidian-paper.md) · [Guía de Margi](v8-2-margi-character-bible.md) · [Activos](v8-2-margi-assets.md) · [Material por plataforma](v8-2-liquid-glass.md) · [Movimiento](v8-2-motion.md)

## 1. Inventario inicial

| Superficie | Estado encontrado |
| --- | --- |
| Host y cliente | Arch Linux x86_64. Codex Desktop `26.1103.32239`, CLI incorporada `0.167.0-alpha.3.2` y CLI independiente `0.169.0` en la fecha de la prueba. El catálogo, ImageGen y los conectores alojados dependen de la sesión de Codex. |
| MCP antes de preparar | Figma se descubrió desde el catálogo. Playwright y OpenAI Docs todavía no se habían registrado en la CLI. |
| Plugins del catálogo | Figma apareció habilitado. El catálogo varía por cliente y sesión. Que una herramienta figure en el inventario acredita su descubrimiento. |
| Skills | La entrada del repo era `.agents/skills/margen-product-design/SKILL.md`. El inventario también incluía `frontend-design` y skills de sistema como `imagegen`, `openai-docs`, `skill-creator` y `skill-installer`. `frontend-skill` se instaló para esta fase. |
| Navegación y generación | Navegador integrado y superficie web de consulta activos. Se verificó inventario de navegador en el cliente y se recuperaron fuentes públicas. La interfaz integrada no expuso trazas locales equivalentes para esta prueba. ImageGen nativo disponible. El navegador Chromium de Playwright ya existía en caché, separado del servidor. |
| Ejecutables | Node `26.13.1`, npm/npx `12.2.2`, Python `3.14.10`, uv `0.13.8`, Git `2.56.1`, GitHub CLI `2.104.0`, FFmpeg/ffprobe `n9.0.2` y Pillow `13.0.0`. ImageMagick y PyYAML no estaban disponibles. |
| Validación Apple | Ausentes `xcodebuild`, `xcrun`, iOS Simulator y MobileBuildMCP en el host. La sesión no expuso un Mac ni un iPhone autorizado. CI dispone de runners macOS y Appetize puede abrir una build de simulador ya empaquetada. |

[Descubrimiento de skills en Codex](https://learn.chatgpt.com/docs/build-skills#where-codex-loads-local-skills) · [MCP en Codex](https://learn.chatgpt.com/docs/mcp) · [Plugins](https://developers.openai.com/plugins)

## 2. Instalación y comprobaciones

Las herramientas de esta fase se instalaron en un directorio de herramientas elegido por el usuario, fuera del checkout, salvo el lugar oficial de descubrimiento de la skill Frontend y el registro de MCP en Codex. Los paquetes se fijaron por versión o commit. Se usaron archivos del proveedor y se revisaron el instalador de skills, los manifiestos npm, los scripts declarados y las licencias. El npm local se reinstaló con `--ignore-scripts` desde caché usando `package-lock.json`, sin descargar otro Chromium. ImageMagick se extrajo con validación de miembros y SHA‑256 antes de ejecutar sus binarios. Las herramientas se instalaron con permisos de usuario.

| Herramienta y proveedor | Estado y ubicación | Prueba, autenticación y límites |
| --- | --- | --- |
| Figma MCP, Figma Inc. `26.0.0` | **OPERATIVA** para identidad y descubrimiento. Plugin de catálogo ya instalado. El registro CLI adicional es **NO NECESARIA POR DUPLICIDAD** en este cliente. | `codex plugin list` confirmó habilitación y `whoami` devolvió una sesión autenticada. Se comprobó el inventario de herramientas de archivo. La prueba de contenido de lienzo queda **BLOQUEADA POR PERMISOS** hasta disponer de un enlace `/design/…` con acceso. Sin cambios de OAuth ni prueba de escritura. |
| `frontend-skill`, OpenAI | **OPERATIVA** en un proceso nuevo de Codex. Instalada en `~/.agents/skills/frontend-skill`, revisión `82d2c5b44ac234ec0f204f647562a4349d90ef43`, licencia Apache 2.0. | El instalador oficial copió `SKILL.md`, licencia y `agents/openai.yaml`. SHA‑256 de `SKILL.md` `d367b2d22825d74c169475507e7ff109b81c1e9c20b2de3421fb19fcfbe3329b`. Validación estructural y `skills/list` de `codex app-server` devolvieron la skill habilitada. Coexiste con `frontend-design`, que tiene otra procedencia y contenido. El catálogo activo retiró la revisión histórica. |
| `imagegen`, OpenAI | **OPERATIVA** en el cliente actual. Skill de sistema y herramienta `image_gen__imagegen`. La revisión aquí es la distribución bundled del cliente. | Prueba de generación y edición por referencia con un cubo de cerámica ficticio. PNG transparente en disco. Dimensiones y alfa registrados abajo. La herramienta integrada acepta referencias y permite solicitar transparencia. La interfaz no ofrece un selector de píxeles exactos. Los conceptos de aplicaciones y las variantes coherentes se preparan con referencia y control visual. Su calidad artística futura requiere revisión propia. Sin API key ni instalación adicional. |
| `skill-creator` y `skill-installer`, OpenAI | **OPERATIVA** en `~/.codex/skills/.system`. PyYAML `6.0.3` en `skill-validation-venv` de la carpeta de herramientas. | `init_skill.py` creó un ejemplo desechable fuera del proyecto. Se añadió una referencia con aceptación y un descriptor de dependencia MCP en `agents/openai.yaml`. `quick_validate.py` aprobó la muestra y Frontend. `skills/list` devolvió `skill-creator`, `imagegen` y la skill de Margen como habilitadas. Sin autenticación. |
| Playwright MCP, Microsoft `0.0.84` | **OPERATIVA** como proceso local y detectada por un proceso nuevo de Codex. En la prueba, el proceso nuevo descubrió el registro actualizado. Instalación aislada `playwright-mcp-0.0.84`, licencia Apache 2.0. | 38 herramientas respondieron por MCP. Navegación en loopback, rol de botón y cambio de estado comprobados a 390 × 664, emulación táctil y oscuro. Se guardaron PNG y traza local con fotogramas. Chromium 1248 `156.0.8078.4` reutilizado de la caché de Playwright. El servidor se inicia con `--headless --sandbox --isolated`. Sin cookies del navegador habitual ni OAuth. Arch queda fuera de la matriz oficial de Microsoft, aunque esta combinación pasó en el equipo. |
| OpenAI Docs MCP, OpenAI `1.0.0` | **OPERATIVA** por HTTP y descubierta por un proceso nuevo de Codex. Entrada `openaiDeveloperDocs`. | Handshake, cinco herramientas y búsqueda real de una consulta genérica sobre skills. Auth `unsupported` en el cliente corresponde a que el servidor es público. Solo consulta documentación. La sesión activa usa las herramientas que tenía al iniciar. |
| ImageMagick, ImageMagick Studio LLC `7.1.2-37` Q16‑HDRI | **OPERATIVA** mediante binario portable Linux x64 en `imagemagick-7.1.2-37/.../bin/magick`. Licencia de ImageMagick. | Identificó PNG RGBA 24 × 16 y perfil ICC, extrajo alfa 0–128, generó montaje 48 × 16 y separó 0 de 1 píxel distinto en `AE`. Política incluida consultada, sin cambios del sistema. Archivo publicado `ImageMagick-7.1.2-37-portable-Q16-HDRI-linux-x64.tar.xz`, SHA‑256 `db19d840e1d3513103ff076ba84be48cfdabc46555489b46e62155a0425421c1`. Sin login ni reinicio. |
| Pillow, proyecto Pillow `13.0.0` | **OPERATIVA** desde el paquete firmado de Arch `python-pillow 13.0.0-1`. LittleCMS `2.20`. | PNG con alfa semitransparente e ICC preservado, composición sobre negro y blanco, ida y vuelta sRGB/LAB, comparación y hoja de contacto. Se comprobó contraste WCAG sRGB con los casos 21:1, 1:1 y los grises 118/119 sobre blanco a ambos lados de 4.5:1. Cálculo para colores conocidos, con composición previa si hay alfa. Sin login ni dependencia de la app. |
| FFmpeg/ffprobe, proyecto FFmpeg `n9.0.2` | **OPERATIVA** con paquete firmado de Arch `2:9.0.2-5`. La licencia del paquete instalado figura como GPL-3.0-only. | FFV1/Matroska de prueba 64 × 64 a 4 fps, cuatro fotogramas, conteo con ffprobe y extracción PNG. Útil para comparar tiempos y fotogramas de futuros vídeos. Sin login ni reinicio. |
| GitHub CLI `2.104.0` | **OPERATIVA**, `/usr/bin/gh`. | `gh api --silent user` y `gh repo view` respondieron. `margen-app/margen` es público con rama por defecto `main`. Las comprobaciones fueron de solo lectura. |
| MobileBuildMCP, Sentry `2.7.1` | **BLOQUEADA POR PLATAFORMA**, sin instalación en Arch. MIT. | Revisados release firmado, manifiesto publicado y ruta oficial. No se encontró un host Apple autorizado. Arranque, listado de simuladores y funciones nativas quedan para macOS. |
| SF Symbols Desktop, Apple | **BLOQUEADA POR PLATAFORMA** en Arch. | Documentación y nombres de símbolos disponibles. La instalación gráfica se reserva a macOS compatible. No se aceptó una licencia ni se descargaron fuentes o recursos de diseño en nombre del equipo. |
| Navegador de Codex, búsqueda web y delegación | **OPERATIVA** para las superficies comprobadas. | El cliente devolvió el inventario de navegadores, la búsqueda recuperó documentación oficial y tres subagentes completaron investigaciones de solo lectura sobre herramientas gráficas, Frontend/Playwright y Apple/MobileBuildMCP. La capacidad depende del cliente. |

[OpenAI explica Frontend](https://developers.openai.com/blog/designing-delightful-frontends-with-gpt-5-4) · [Distribución fijada](https://github.com/openai/skills/tree/82d2c5b44ac234ec0f204f647562a4349d90ef43/skills/.curated/frontend-skill) · [Retirada del catálogo](https://github.com/openai/skills/commit/11c643813b4645ca9f25d49ca180697732e0141a) · [ImageGen](https://github.com/openai/skills/blob/main/skills/.system/imagegen/SKILL.md) · [Skill Creator](https://github.com/openai/skills/tree/main/skills/.system/skill-creator) · [Playwright MCP 0.0.84](https://github.com/microsoft/playwright-mcp/releases/tag/v0.0.84) · [Requisitos de Playwright](https://playwright.dev/docs/intro#system-requirements) · [Docs MCP](https://developers.openai.com/learn/docs-mcp)

[ImageMagick](https://imagemagick.org/download/) · [Archivo y SHA‑256 publicados](https://github.com/ImageMagick/ImageMagick/releases/expanded_assets/7.1.2-37) · [Licencia](https://imagemagick.org/license/) · [Pillow ImageCms](https://pillow.readthedocs.io/en/stable/reference/ImageCms.html) · [WCAG 2.2, contraste mínimo](https://www.w3.org/TR/WCAG22/#contrast-minimum) · [FFmpeg](https://ffmpeg.org/download.html)

### Figma · Capacidades visibles y prueba de acceso

| Capacidad | Herramientas que expone el plugin |
| --- | --- |
| Contexto, captura, capas y variables | `get_design_context`, `get_screenshot`, `get_metadata`, `get_variable_defs`, `get_libraries`, `search_design_system`. |
| Creación y edición | `create_new_file`, `use_figma` con Plugin API. Componentes, conjuntos de variantes, colecciones y variables, edición de capas y Auto Layout se operan dentro de `use_figma` con permisos sobre el archivo. `generate_figma_design` ofrece captura de web hacia canvas. |
| Exportación y puente | `download_assets`, `export_video`, `get_code_connect_map`, `send_code_to_figma`. Cualquier traslado de material de Margen requiere autorizar el destino y el contenido. |

El identificador público de Community del kit Apple no tiene el formato de una clave de archivo Design. La sesión de prueba lo rechazó antes de leer un lienzo. El enlace ilustrativo del centro de ayuda tampoco concedió acceso. Para la comprobación siguiente, aportar un enlace real a un archivo de prueba `/design/…` con permiso de visualización. La sesión leerá metadatos, una capa, una captura y las variables. Si más adelante se quiere probar escritura, acordar por separado un borrador privado y un equipo, con contenido ficticio. Un permiso de lectura o la autenticación del plugin no demuestra permiso de edición. [Herramientas oficiales](https://developers.figma.com/docs/figma-mcp-server/tools-and-prompts/) · [Acceso](https://developers.figma.com/docs/figma-mcp-server/access-and-rate-limits/) · [Instalación remota](https://developers.figma.com/docs/figma-mcp-server/remote-server-installation/)

Skills oficiales ya detectadas en el catálogo del cliente para el flujo pedido. `figma-use`, `figma-create-new-file`, `figma-generate-design`, `figma-generate-library`, `figma-design-to-code`, `figma-code-workflows`, `figma-code-connect` y `figma-implement-motion`. La caché contiene 19 en total. Para Margen, Code to Design y Figma sirven para describir o probar un diseño. La entrega de ingeniería conserva UIKit, Storyboards y Auto Layout.

### Evidencia local y resolución

- `evidence/playwright/mobile-dark.png` es la prueba ficticia a 390 × 664 px. `evidence/playwright/traces/` contiene la traza, recursos y fotogramas. El nombre de archivo explícito se resolvía inicialmente desde el directorio de lanzamiento. La captura ficticia se trasladó fuera del repo y el lanzador quedó con directorio de trabajo de evidencias.
- `evidence/imaging/` contiene el PNG ficticio, extracción alfa, comparación, hoja de contacto y `result.json`. `evidence/skill-creator/` contiene la skill ficticia, fuera de los directorios que Codex descubre.
- `evidence/imagegen/` contiene la generación azul y la edición terracota. Ambas son PNG RGBA de 1 254 × 1 254 con alfa 0–255 y fondo transparente. Las máscaras de alfa ≥128 se solapan un 99,25 % en relación con su unión. `result.json` registra huellas y dimensiones. Se conservaron las dos salidas originales del motor y se copiaron a evidencias. Se comprobó la edición por referencia con un objeto. Las dos imágenes muestran un objeto de prueba ficticio.

Los guiones de verificación se guardaron en `evidence/scripts/`. Ejecutan la prueba Playwright sobre loopback, la prueba gráfica sobre PNG ficticios o la comprobación nueva de descubrimiento y Docs MCP. La prueba de Playwright necesita que el entorno permita un socket local.

## 3. Uso en el siguiente chat y recuperación

Abrir un chat nuevo de Codex desde la raíz del checkout para renovar el catálogo de skills y servidores si cambió la configuración. Comprueba allí las skills y los MCP activos. [App Server de Codex](https://learn.chatgpt.com/docs/app-server#skills)

- Invocar `$margen-product-design` como entrada de producto y `$frontend-skill` para composición, ritmo, jerarquía, tipografía y economía del movimiento. La adaptación a una app nativa se guía por UIKit, las HIG y el comportamiento de Margen.
- `codex mcp get playwright` y `codex mcp get openaiDeveloperDocs` inspeccionan los registros. El primero arranca el paquete fijado por `package-lock.json`, en un directorio aislado para evidencias. Volver a probar la navegación ficticia y una consulta de documentación si se cambia de versión.
- Para revertir únicamente esos registros usar `codex mcp remove playwright` y `codex mcp remove openaiDeveloperDocs`. Compara la configuración antes de restaurar cualquier copia, porque puede contener cambios de otras sesiones. Mantén la configuración y sus copias fuera del repositorio.
- Para retirar Frontend, archivar `~/.agents/skills/frontend-skill` fuera del directorio de descubrimiento y abrir otra sesión. Para reinstalar, invocar el instalador oficial con `--repo openai/skills --ref 82d2c5b44ac234ec0f204f647562a4349d90ef43 --path skills/.curated/frontend-skill --dest "$HOME/.agents/skills" --method download`. Conservar `frontend-design` y la skill de Margen.
- El directorio de herramientas es autosuficiente salvo el Chromium preexistente y los paquetes de Arch. Para retirar la instalación, quitar primero el registro de Playwright y archivar su carpeta, el portable adquirido y el venv. No borrar la caché de Chromium compartida ni desinstalar Pillow/FFmpeg para retirar esta preparación. El lockfile puede reinstalarse con `npm ci --ignore-scripts --no-audit --no-fund` y los binarios conservan sus versiones fijadas.
- En un Codex CLI sin catálogo de plugins, la alternativa oficial para Figma es `codex mcp add figma --url https://mcp.figma.com/mcp` seguido, si Codex lo pide, de `codex mcp login figma`, completando la autorización con la cuenta y el plan elegidos en el navegador. Después verificar `whoami`. Retirar ese servidor alternativo con `codex mcp remove figma`. En el cliente actual, mantener el plugin de catálogo como única ruta. No colocar tokens o copias de configuración en Git.

## 4. Apple y MobileBuildMCP en macOS autorizado

En esta fase la ruta nativa depende de un Mac autorizado, local, prestado o remoto. MobileBuildMCP 2.7.1 requiere macOS 14.5 y Xcode 16 como mínimos generales. Usar Node 22 para la vía npm por los requisitos de dependencias publicadas; el paquete publicado no requiere script npm de instalación. Las rutas `ios26` y `default` tienen requisitos de macOS distintos. Usa la versión y el runtime que registre el workflow del candidato. Si un Mac admite un runtime anterior con un SDK nuevo, eso sirve para compatibilidad de ejecución, mientras que las dos rutas actuales de CI reproducen ambas toolchains.

```bash
xcodebuild -version
xcrun simctl list devices available
MOBILEBUILDMCP_SENTRY_DISABLED=true \
  npx --yes --package=mobilebuildmcp@2.7.1 mobilebuildmcp-doctor
MOBILEBUILDMCP_SENTRY_DISABLED=true \
  npx --yes mobilebuildmcp@2.7.1 simulator list --output json
codex mcp add MobileBuildMCP \
  --env MOBILEBUILDMCP_SENTRY_DISABLED=true \
  --env MOBILEBUILDMCP_ENABLED_WORKFLOWS=simulator,ui-automation,debugging \
  -- npx -y mobilebuildmcp@2.7.1 mcp
codex mcp get MobileBuildMCP
```

Abrir una sesión nueva y llamar al listado de simuladores (`list_sims`) sin compilar. Cuando se autorice la fase nativa, habilitar el workflow de dispositivo solo tras emparejamiento y firma si hace falta. El servidor agrupa compilación y XCTest, simuladores, instalación, capturas, jerarquía, gestos, apariencia y logs. Instruments y el dispositivo siguen siendo necesarios para medir rendimiento, VoiceOver, audio y comportamiento físico. Para quitar el registro usar `codex mcp remove MobileBuildMCP`. Homebrew ofrece `brew tap getsentry/xcodebuildmcp` y `brew install mobilebuildmcp`, con artefactos macOS firmados por hash en la fórmula. Elegir una sola ruta de instalación. [Release oficial](https://github.com/getsentry/MobileBuildMCP/releases/tag/v2.7.1) · [Instalación](https://www.mobilebuildmcp.com/docs/installation) · [Clientes](https://www.mobilebuildmcp.com/docs/clients#codex-cli) · [CLI](https://www.mobilebuildmcp.com/docs/cli) · [Privacidad](https://www.mobilebuildmcp.com/docs/privacy) · [Requisitos de Xcode](https://developer.apple.com/xcode/system-requirements)

| Alternativa | Alcance |
| --- | --- |
| Mac local o prestado | Compilación, XCTest, simulador, gesto, geometría, accesibilidad y perfilado interactivo. Preparar Xcode y runtimes en ese Mac. |
| Mac remoto autorizado | Mismo alcance desde la sesión del host, sujeto a acceso y a emparejamiento para dispositivos físicos. Hace falta que el propietario conceda acceso y especifique el host. |
| GitHub Actions existente | Builds reproducibles y artefactos con Xcode 16.4/iOS 18.5 y la pareja estable Xcode/iOS 26.x que elija el workflow. El SHA, entorno y manifiesto permiten comparar evidencias. La infraestructura de CI quedó intacta. |
| Appetize | Recorridos sobre el ZIP ARM64 existente con el runtime adecuado. Útil para observación interactiva offline cuando se autorice un build, sin sustituir XCTest, Instruments ni el dispositivo. [Formato de carga](https://docs.appetize.io/platform/app-management/uploading-apps/ios) · [Runtimes](https://docs.appetize.io/features/devices-and-os-versions) |

### Biblioteca de referencia

- Apple publica kits oficiales de [iOS 26](https://www.figma.com/community/file/1527721578857867021) y [iOS 18](https://www.figma.com/community/file/1385659531316001292). Se pueden consultar desde Figma web en Linux. Figma solicita aceptar la licencia al insertar el primer componente. La licencia de Apple permite maquetas de software para sus plataformas y sus representaciones, con límites de redistribución e incorporación de recursos crudos. SF Pro tiene una licencia separada. [Apple Design Resources](https://developer.apple.com/design/resources/) · [Guía de kits en Figma](https://help.figma.com/hc/en-us/articles/24037833895831-Get-started-with-Apple-s-UI-kit) · [Licencia de Apple](https://developer.apple.com/support/downloads/terms/apple-design-resources/Apple-Design-Resources-License-20230621-English.pdf)
- Apple mantiene [HIG](https://developer.apple.com/design/human-interface-guidelines/), [barras de pestañas](https://developer.apple.com/design/human-interface-guidelines/tab-bars), [materiales](https://developer.apple.com/design/human-interface-guidelines/materials), [SF Symbols](https://developer.apple.com/design/human-interface-guidelines/sf-symbols/) y [adopción de Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass). Para UIKit se puede referenciar el símbolo del sistema por nombre y validar disponibilidad desde iOS 17. SF Symbols Desktop requiere macOS compatible. Las referencias comerciales sirven para estudiar decisiones de experiencia. [SF Symbols Desktop](https://developer.apple.com/sf-symbols/) · [Requisitos de Figma web y escritorio](https://help.figma.com/hc/en-us/articles/360039827194)

## 5. Arquitectura de skills y perfiles para la fase siguiente

`margen-product-design` coordina las [seis especialidades versionadas](../.agents/skills/margen-product-design/SKILL.md#especialidades-y-revisión-de-diseño). Cada especialidad reutiliza el inventario y entrega decisiones, procedencia y límites de verificación.

| Skill | Insumos y entregables |
| --- | --- |
| `margen-art-direction` | Objetivos y evidencia del coordinador. Comparación de direcciones, composición, tipografía, ritmo y referencias con procedencia. Apoyo de Frontend, navegador e ImageGen cuando se autorice. |
| `margen-character-design` | Guía y maestras aprobadas de Margi, contexto de producto y permiso de uso aplicable. Variantes solo tras encargo, matriz de consistencia, alfa, tamaños de interfaz y procedencia con ImageGen, Pillow e ImageMagick. |
| `margen-native-ios-design` | HIG, kit Apple y biblioteca autorizada. Componentes y estados en Figma, especificación de UIKit/Auto Layout, rutas iOS 17–18/26 y plan de comprobación macOS. |
| `margen-motion-design` | Evento, duración, respuesta y estado de interrupción en el flujo aprobado. Un guion de tiempos, alternativa Reduce Motion y evidencia de fotogramas con FFmpeg, Figma y simulador cuando esté disponible. |
| `margen-visual-qa` | Especificación aprobada y PNG nativos con SHA, ancho y estado comparables. Informe de diferencias reproducibles con contraste, composición, recorte, perfiles y capturas anotadas. |
| `margen-accessibility-review` | Jerarquía semántica, tareas y estados reales. Matriz de VoiceOver, orden de foco, Dynamic Type, contraste, tamaño táctil, Reduce Motion/Transparency y comportamiento en tamaño estrecho. Las comprobaciones de web solo cubren prototipos web. |

| Perfil | Responsabilidad, límite y entrega |
| --- | --- |
| Dirección creativa | Define tesis y compara propuestas con referencias. Mantiene la identidad aprobada hasta recibir dirección nueva. Entrega formato de decisión para revisión humana. |
| Diseño de producto | Prioriza recorridos reales, estados vacíos, recuperación y consentimiento. Entrega matriz de tareas, estados y criterios de éxito. |
| Diseño de personajes | Custodia identificación, escala, perfil, alfa y procedencia. Entrega propuesta y hoja de contacto por contexto si la fase siguiente la autoriza. |
| Interacción y movimiento | Revisa transiciones, interrupciones y alternativa accesible. Entrega ficha temporal y evidencia de prototipo con sus límites. |
| UIKit y Liquid Glass | Revisa compatibilidad, safe area, barras y transferencia a Storyboards. Entrega especificación verificable por runtime y mapa de implementación. |
| Accesibilidad | Verifica interacción, foco, lectura y preferencias del sistema. Entrega hallazgos con paso de reproducción e impacto. |
| Auditoría visual independiente | Contrasta diseño aprobado y capturas nativas desde una revisión de solo lectura. Entrega diferencias priorizadas y evidencia comparable. |
| Rendimiento y regresiones | Define baseline, logs, signposts e indicadores medibles. Entrega resultados por SHA y entorno, y registra qué quedó sin ejecución. |

Los perfiles pueden alternarse si el encargo y el cliente cuentan con delegación. Asignar archivos y decisiones a un único responsable por tanda. Los demás revisan con acceso de lectura. Si otro cliente no tiene delegación, aplicar el mismo orden en pasadas secuenciales y dejar explícito quién ejecutó cada comprobación. Si más adelante se requieren perfiles persistentes, Codex admite `.codex/agents/*.toml` o `~/.codex/agents/*.toml` con nombre, descripción e instrucciones. [Subagentes de Codex](https://learn.chatgpt.com/docs/agent-configuration/subagents)

## 6. Método de trabajo propuesto para V8.3

1. Recuperar evidencia nativa por SHA y runtime. Registrar documento, estado, ancho, apariencia y origen real o fixture.
2. Investigar referencias reales y recoger sus decisiones, fuentes y restricciones de uso.
3. Fijar el objetivo por recorrido y sus criterios de éxito antes de diseñar.
4. Comparar propuestas distintas sobre el mismo contenido y las mismas tareas.
5. Diseñar componentes y variaciones en Figma cuando exista un archivo autorizado.
6. Organizar personajes e iconografía por contexto, licencia, revisión, tamaño y procedencia.
7. Diseñar estados, movimiento, interrupción, error y retorno con su alternativa accesible.
8. Revisar composición, contraste, foco y adaptación con un auditor independiente.
9. Obtener aprobación visual que identifique versión, estados y variantes.
10. Trasladar las decisiones aprobadas a UIKit, Storyboards y Auto Layout.
11. Validar en iOS 18 e iOS 26, con simulador y dispositivo donde cambie la evidencia.
12. Comparar capturas reales con Figma al mismo tamaño, apariencia, Dynamic Type y contenido.
13. Corregir diferencias y regresiones, volver a medir y registrar el SHA y artefactos del cierre.

Las evidencias gráficas y las pruebas ficticias de infraestructura se conservan fuera de Git. Los comandos y resultados descritos documentan qué se verificó en la fecha de la prueba. Para comprobar el entorno Apple y el candidato actual, usa el [procedimiento de validación](v8-3-native-implementation.md#orden-de-validación-pendiente).
