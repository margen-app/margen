# Relevo para corregir el lector y Repaso

> **Nota histórica:** este relevo conserva el estado y las tareas de una sesión
> anterior. Su rama, commits, fallos observados, asignaciones y comandos de
> publicación no describen necesariamente el checkout actual. Antes de actuar,
> comprueba `git status`, la rama y el código; sigue primero las instrucciones
> actuales de [`AGENTS.md`](../AGENTS.md).

> **Archived handoff:** the remaining branch names, commit references, worker
> assignments, and shell commands record a past session. Do not execute them as
> current workflow instructions. Use the repository's current branch, request,
> and authorized tooling instead.

La sesión anterior estaba basada en `origin/fix/reader-repaso-wip` del
repositorio `margen-app/margen`; esas referencias solo identifican su contexto
histórico. Para trabajo nuevo, lee `AGENTS.md`, el [contexto del producto](product.md)
y el [plan de la primera versión](first-version.md), y sigue las instrucciones
actuales antes de elegir una rama o asignar trabajo.

## Estado al recibir el trabajo

El usuario importó un libro en su iPhone, abrió el lector y no vio texto.
El lector es la prioridad. También encontró en **Repaso** una columna angosta
y márgenes laterales extraños. El formato exacto del libro no se confirmó.

- `6929c8a` conserva ajustes de Auto Layout del contenedor del lector, el
  contenido de sus celdas y las imágenes. La hipótesis es que las
  restricciones de autoresizing fijaban algunas vistas a un tamaño cero.
  Prueba el caso y confirma la causa antes de cerrar.
- `968b66c` conserva las pruebas en progreso en
  [ReaderInitialLayoutTests.swift](../MargenTests/ReaderInitialLayoutTests.swift).
  El agente quedó revisando el layout del modo **Páginas**. La prueba incluye
  `testZZLayoutProbe` y diagnóstico temporal. Conserva las aserciones útiles
  y retira el diagnóstico al dejar la prueba estable.
- **Repaso** aún no tiene cambios en esta rama. El ZIP que ya se entregó se
  creó desde `2a4dc3e` y abrió en el simulador. Sus 57 pruebas de iOS no
  cubrieron el recorrido donde se reportó el fallo.

## Organización de los workers en la sesión archivada

El orquestador principal es Codex 6.2 Sol. Usa la skill **T3 Manager Worker**
de la máquina de destino. Consulta `orchestrator_capabilities` allí y lanza
workers de **GLM 5.3 Flash, variante Max** con worktrees aislados. El modelo
usado aquí fue `zai/zai-glm-5.3-flash` con `variant=max` en OpenCode.
Comprueba que esté disponible allí. Usa como base el mismo SHA de la rama
de seguimiento para los dos encargos. Integra sus commits de forma local
antes de publicar.

1. **Lector e importación.** Es dueño de
   `Margen/Views/ReaderViewController.swift`,
   `Margen/Views/ReaderBlockViews.swift`,
   `MargenTests/ReaderInitialLayoutTests.swift` y cualquier ajuste
   imprescindible al registro activo de esa prueba. Reproduce primero
   importar y abrir un TXT o EPUB. En **Scroll** y **Páginas**, exige texto
   real del archivo, con vistas de tamaño positivo y visibles en pantalla.
   Prueba cambiar de modo, desplazarse, volver a abrir en la posición
   guardada y que **Escuchar** y **Entender** aparezcan solo al seleccionar
   un bloque. Verifica también la apertura si la importación aún está en
   progreso. Entrega el arreglo y sus pruebas en commits revisables.
2. **Repaso adaptable.** Es dueño de `Margen/Views/RepasoHomeView.swift` y
   `Margen/Views/RepasoView.swift`. Usa el ancho disponible de la vista
   en iPhone, márgenes coherentes y desplazamiento vertical. Revisa las
   restricciones de `frameLayoutGuide` y `contentLayoutGuide`, la
   legibilidad en pantallas estrechas y con texto grande, y los estados
   de elección, consentimiento, preguntas y resultados. Conserva el
   modelo, el consentimiento y la navegación a la cita. Informa al
   orquestador si necesitas que registre una prueba en el proyecto Xcode.
3. **Integración y revisión.** El orquestador es dueño del merge, la rama
   remota y CI. Revisa los diffs antes de integrar. Una vez recuperada la
   lectura, revisa el camino **Inicio → Biblioteca → Lector → Ayuda** y
   **Repaso → resultado → cita → resultado**. Prioriza fallos que bloqueen
   el uso. Deja el pulido visual amplio para después de validar esos
   recorridos. Mantén los cambios y sus pruebas en commits separados
   por propósito.

Mantén UIKit, las importaciones locales y el texto original. La lectura y la
voz nativa deben seguir disponibles con el backend apagado. Para cualquier
petición de ayuda, audio en la nube o Repaso, conserva el consentimiento y
los límites de contenido definidos en `AGENTS.md`.

## Verificación registrada para la sesión archivada

Linux puede ejecutar las pruebas deterministas del backend y revisar el código.
El build de iOS y XCTest requieren Xcode en macOS. El workflow
[Margen CI](../.github/workflows/ios.yml) ya incluye el job con macOS y el
simulador de iPhone.

```sh
git fetch origin
git switch --track origin/fix/reader-repaso-wip
git diff --check origin/main...HEAD
node --test backend/test/*.test.mjs
```

Tras publicar los commits en la rama de seguimiento, ejecuta el workflow
`ios.yml` con `workflow_dispatch` sobre esa rama. Si tienes GitHub CLI y
la cuenta autenticada, el comando es:

```sh
gh workflow run ios.yml --ref fix/reader-repaso-wip
```

También puedes usar **Actions → Margen CI → Run workflow** en GitHub.
Registra la URL de la ejecución y el SHA que comprobó. Revisa las aserciones
fallidas y el artefacto `.xcresult` si el job de iOS falla. Un build exitoso
solo confirma compilación. Para cerrar lo del lector, el resultado debe
incluir las pruebas que abren un documento y ven texto en ambos modos.
Registra por separado lo que aún requiere un iPhone físico o proveedores
reales. Deja los commits, la evidencia y los pendientes en la rama de
seguimiento para que el usuario pueda recogerlos.
