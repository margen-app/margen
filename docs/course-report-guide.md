# Guía para el informe del curso (Cibertec)

Esta guía organiza el informe y la presentación de Margen para el curso
**Desarrollo de Aplicaciones Móviles II** de Cibertec. Reúne el problema, los
beneficiarios, objetivos propuestos, alcance, arquitectura, correspondencia con
los requisitos del curso, análisis SEPTE, guion de demostración y evidencias que
el equipo puede citar.

No sustituye el brief ni la rúbrica oficial. Confirma con el instructor la
versión vigente antes de cerrar el documento. Todo resultado, costo, cita o
captura debe provenir de una ejecución real o de una fuente identificable; esta
guía marca lo que todavía necesita verificación.

## Cómo usar esta guía

El informe se escribe con evidencia del repositorio y de las ejecuciones del
equipo, no con supuestos. Usa tres etiquetas para no mezclar estados.

- **Verificado en el repositorio:** el código o la prueba existe en el commit
  indicado y se puede revisar.
- **Decisión activa:** una decisión del equipo, como usar UIKit programático
  para la interfaz, que todavía no es un resultado verificado.
- **Pendiente de verificación:** requiere una ejecución, una captura, una
  revisión del instructor o un dato que el equipo todavía no registró.

Pasos recomendados:

1. Confirmar el brief, la rúbrica, el peso de cada entrega y el formato exigido.
2. Congelar un commit de entrega y registrar su SHA en el informe.
3. Ejecutar las pruebas y las comprobaciones de humo; guardar los artefactos.
4. Completar los marcadores `[VERIFICAR]` con datos reales.
5. Revisar que no aparezcan credenciales, tokens ni datos personales.
6. Revisar enlaces, citas, ortografía y numeración antes de exportar.

## Resumen del proyecto

Margen es una aplicación para iPhone que ayuda a estudiantes y a personas que
retoman la lectura a atravesar textos densos sin perder el hilo. La app importa
archivos propios en TXT, EPUB reflowable sin DRM o PDF digital. La persona lee o
escucha con la posición guardada. Cuando un párrafo la detiene, selecciona ese
fragmento y pide una **Pista**, una versión **Claro** o, de forma opcional, una
revisión de su propia explicación con **Explícalo tú**. Siempre puede volver al
**Original**. **Repaso** agrega tres preguntas sobre una sección ya leída y lleva
de vuelta al párrafo exacto.

| Dato | Contenido para el informe |
| --- | --- |
| Nombre del proyecto | Margen |
| Tipo de producto | Aplicación nativa para iPhone con backend REST propio |
| Curso | Desarrollo de Aplicaciones Móviles II, Cibertec, Perú |
| Público objetivo | Estudiantes que leen material denso y personas que retoman la lectura |
| Formatos de entrada | TXT, EPUB reflowable sin DRM y PDF digital |
| Funciones principales | Lectura, audio, ayuda por fragmento, **Repaso**, recordatorio y racha |
| Plataforma | iOS 17 o posterior; Xcode 16 o posterior |
| Estado de la interfaz | UIKit programático en Swift; el repositorio incluye pruebas automatizadas. La compilación y el resultado del checkout de entrega deben verificarse y registrarse por separado. |
| Commit de referencia | Registra aquí el SHA que realmente se verificó; el resultado histórico de UIKit corresponde a `757fb11931fd72b63ac1312c9cea821696f979e5`. |
| Integrantes | `[VERIFICAR: nombres y códigos]` |
| Docente | `[VERIFICAR]` |
| Periodo | `[VERIFICAR]` |

El detalle funcional está en el [contexto de producto](product.md) y el alcance
técnico en el [plan de la primera versión](first-version.md). La
[arquitectura](architecture.md) explica cómo se conectan la app, Core Data y el
backend.

## Problema y beneficiarios

Un párrafo denso puede interrumpir toda una sesión de lectura. El lector pierde
el hilo, sale de la app a buscar una explicación o abandona el texto. Margen
interviene en ese momento: ofrece ayuda sobre el fragmento exacto, permite
comparar con la fuente y devuelve al lector a su lugar. La explicación en
palabras propias es una forma opcional de comprobar si entendió.

| Tipo | Beneficiario propuesto | Necesidad que atiende |
| --- | --- | --- |
| Directo | Estudiantes de educación superior que leen apuntes, guías, artículos o capítulos densos | Entender un fragmento sin perder la posición ni salir del texto |
| Directo | Personas que retoman el hábito de leer y abandonan ante un párrafo difícil | Recuperar el flujo y volver a la lectura con menos fricción |
| Indirecto | Docentes que recomiendan lecturas y acompañan el estudio | Una herramienta que no sustituye el texto ni la enseñanza, pero reduce una barrera puntual |
| Indirecto | Equipo del curso y compañeros que prueban la demo | Evidencia de un flujo nativo completo con REST y Core Data |

Estos beneficiarios son una propuesta de diseño. Si el equipo hace entrevistas o
una prueba de usabilidad, reemplaza o respalda esta tabla con los datos reales.
No inventes cantidades de participantes ni porcentajes de mejora.

## Objetivos propuestos

El brief pide al menos dos objetivos SMART. Los siguientes son una propuesta
redactada a partir del alcance real del repositorio; ajústalos si el instructor
pide otro enfoque.

**Objetivo general.** Diseñar, implementar y evaluar un lector para iPhone que
ayude a estudiantes a comprender un fragmento difícil, contrastarlo con la
fuente y continuar la lectura de un texto propio.

### Objetivo específico 1

Al finalizar la semana 7 del curso, entregar una aplicación para iPhone que
importe TXT, EPUB reflowable sin DRM y PDF digital, conserve la posición de
lectura y permita volver al párrafo original, verificada con la suite automatizada
del repositorio y las nueve comprobaciones de humo documentadas.

| Criterio SMART | Redacción |
| --- | --- |
| Específico | Importación de tres formatos, posición guardada y retorno al original |
| Medible | Suite automatizada y lista de nueve comprobaciones de humo |
| Alcanzable | El baseline ya contiene importación, persistencia y lector |
| Relevante | Es el núcleo del producto y del requisito de persistencia local |
| Temporal | Semana 7, según el plan del curso |

Estado: **propuesta**. El equipo debe confirmar la fecha y adjuntar el resultado
real de la suite y de las comprobaciones.

### Objetivo específico 2

Antes de la presentación final, validar que al menos cuatro de cinco participantes
pueden importar un texto, solicitar ayuda sobre un fragmento y volver al original
sin asistencia.

| Criterio SMART | Redacción |
| --- | --- |
| Específico | Tres tareas concretas del flujo principal |
| Medible | Al menos 4 de 5 participantes completan las tres tareas |
| Alcanzable | Es una prueba pequeña, con un guion y una lista de observación |
| Relevante | Comprueba si el flujo se entiende sin explicación del equipo |
| Temporal | Antes de la presentación final |

Estado: **pendiente de verificación**. No escribas "4 de 5" como resultado hasta
ejecutar la prueba y guardar la evidencia. El plan de validación original está en
el [plan de la primera versión](first-version.md#validation).

## Alcance de la primera versión

El alcance separa lo que el producto demuestra de lo que queda fuera. La
interfaz con UIKit programático no cambia este alcance.

| Incluido | Fuera de alcance |
| --- | --- |
| Importación de TXT, EPUB reflowable sin DRM y PDF digital | Cámara, captura de páginas y OCR con cámara |
| Importación progresiva con reanudación | Sincronización en la nube y cuentas |
| Lector con modos scroll y páginas, bloques acotados y posición guardada | Audio en segundo plano |
| Audio con voz del iPhone y Deepgram | Editor de PDF |
| **Pista**, **Claro**, **Explícalo tú**, alerta de números y retorno a **Original** | Resúmenes de documentos completos |
| **Repaso** por sección con consentimiento, validación y puntaje local | Catálogo de libros o biblioteca social |
| Recordatorio local y racha de lectura | Análisis de aprendizaje o diagnóstico clínico |
| Backend REST propio con claves en el servidor | Resultados de aprendizaje no medidos |

La app no reemplaza al docente, no corrige la lectura y no garantiza que una
reescritura de IA conserve el significado. La comparación con **Original** y la
alerta de números existen precisamente porque el contenido generado puede fallar.

## Arquitectura para el informe

La app hace el trabajo local y el backend solo media con los proveedores. Esta
separación es la que permite seguir leyendo y escuchando cuando la IA no está
disponible.

| Capa | Implementación | Para qué sirve en el informe |
| --- | --- | --- |
| Interfaz | UIKit programático: vistas creadas y restringidas en código Swift | Requisito del curso y decisión de diseño |
| Persistencia | Core Data v3 con `ReadingDocument`, `ReadingParagraph`, `ReviewSession`, `ReaderBookmark`, `ReaderAnnotation` y `PreparedAudioChunk` | Requisito de persistencia local |
| Importación | PDFKit para PDF, Readium para EPUB, decodificación propia para TXT | Herramientas nativas y formatos |
| Audio | `AVSpeechSynthesizer` sin conexión y Deepgram Aura por REST | Herramienta nativa y disponibilidad offline |
| Recordatorios | `UserNotifications` | Herramienta nativa |
| OCR | Vision, en el dispositivo y por lotes pequeños | Función opcional y límite de alcance |
| IA | App → backend REST → endpoint compatible con OpenAI | Consumo de REST y claves fuera del cliente |
| Pruebas | XCTest y pruebas Node con mocks deterministas | Evidencia de calidad |

### Persistencia con Core Data

El modelo actual v3 tiene seis entidades: `ReadingDocument`,
`ReadingParagraph`, `ReviewSession`, `ReaderBookmark`, `ReaderAnnotation` y
`PreparedAudioChunk`. Migra las tiendas v1 y v2 de forma aditiva, con respaldo y
recuperación si la migración se interrumpe. Los identificadores de párrafo son
estables entre reaperturas y reanudaciones. El texto original nunca se
sobrescribe con contenido generado.

Para el informe, incluye un diagrama de las seis entidades y sus relaciones, y
una captura de la app reabriendo un documento en la posición guardada. La
explicación completa está en
[Arquitectura y flujo de datos](architecture.md#core-data-model).

### Contrato REST

El backend expone cinco rutas de producto y una de salud. **Pista**, **Claro**,
**Explícalo tú** y **Repaso** reciben solo el texto seleccionado para cada
acción después de su consentimiento. El audio de un párrafo envía ese bloque
tras su confirmación. La preparación opcional de audio para todo el libro usa
esa misma ruta de voz para enviar fragmentos acotados del documento después de
una divulgación y aceptación separadas.

| Ruta | Función | Entrada principal |
| --- | --- | --- |
| `GET /health` | Comprobar disponibilidad | Ninguna |
| `POST /v1/claro` | Reescribir un párrafo con lenguaje más simple | `paragraph` |
| `POST /v1/pista` | Dar una pista breve | `paragraph` |
| `POST /v1/explica` | Comparar la explicación del lector con el párrafo | `paragraph`, `explanation` |
| `POST /v1/repaso` | Generar tres preguntas de una sección | `title`, `paragraphs` |
| `POST /v1/speech` | Generar audio MP3 | `paragraph`, `language` |

Los límites principales son 8 000 caracteres por párrafo de ayuda, 4 000 por
explicación, 40 párrafos y 24 000 caracteres por repaso, y 2 000 caracteres por
audio. El servidor valida, aplica tiempo límite de 25 segundos y devuelve errores
en español. La clave del proveedor nunca llega a la app. El contrato detallado
está en [Arquitectura y flujo de datos](architecture.md#ai-request-contract).

## Correspondencia con los requisitos del curso

La tabla relaciona los requisitos documentados en el [contexto del
curso](first-version.md#course-context) con evidencia verificable. No afirma que
la rúbrica esté cumplida: eso lo confirma el instructor.

| Requisito | Cómo se atiende | Evidencia en el repositorio | Estado |
| --- | --- | --- | --- |
| Consumo de REST | Backend propio con cinco rutas de producto y cliente en la app | [`ReaderAPI.swift`](../Margen/Services/ReaderAPI.swift), [`app.mjs`](../backend/app.mjs), [`server.test.mjs`](../backend/test/server.test.mjs) | Código y pruebas presentes; ejecuta y registra resultados para el commit de entrega |
| Core Data | Seis entidades; migración v1/v2 a v3; posición, repasos, marcadores, anotaciones y audio preparado | [`Persistence.swift`](../Margen/Data/Persistence.swift), [`ImportAndMigrationTests.swift`](../MargenTests/ImportAndMigrationTests.swift), [modelo Core Data](architecture.md#core-data-model) | Código y pruebas presentes; ejecuta XCTest y registra el resultado del commit de entrega |
| Tres herramientas nativas | PDFKit, AVFoundation y `UserNotifications`; además Vision y Readium | [`DocumentImporter.swift`](../Margen/Data/DocumentImporter.swift), [`ParagraphSpeech.swift`](../Margen/Services/ParagraphSpeech.swift), [`ReadingReminder.swift`](../Margen/Services/ReadingReminder.swift) | Código presente; verificación en simulador o dispositivo pendiente |
| Beneficiarios directos e indirectos | Sección de beneficiarios de esta guía | [Problema y beneficiarios](#problema-y-beneficiarios) | Propuesta; completar con entrevistas o datos reales |
| Al menos dos objetivos SMART | Dos objetivos propuestos con criterios medibles | [Objetivos propuestos](#objetivos-propuestos) | Propuesta; confirmar fechas y resultados |
| SEPTE con al menos tres variables | Análisis social, económico y tecnológico; político y ecológico opcionales | [Análisis SEPTE](#análisis-septe) | Borrador; verificar fuentes y datos |
| Demo de 3 a 5 minutos | Guion cronometrado y plan de respaldo | [Guía de usuario y demo](demo.md) | Pendiente de ensayo |
| Formato y entregas | Formato A4, avances y pesos | [Formato y entrega](#formato-y-entrega) | Confirmar con el brief vigente |

## Análisis SEPTE

El brief pide al menos tres de las cinco variables. SEPTE agrupa factores
sociales, económicos, políticos, tecnológicos y ecológicos. La propuesta trabaja
las tres centrales y deja las otras dos como ampliación opcional. Cada afirmación
necesita una fuente o una observación del equipo; no se deben inventar cifras.

### Social

El problema es la interrupción de la lectura por un párrafo difícil y la
necesidad de comprobar la comprensión sin salir del texto. La investigación sobre
autoexplicación motiva ofrecer una explicación en palabras propias, y la revisión
sobre lectura en voz alta motiva el audio sincronizado. Ninguna de esas fuentes
demuestra que Margen mejore la comprensión: son el fundamento del diseño y de las
hipótesis que el equipo debe probar.

Evidencia candidata: [Investigación y fundamentos](research.md), Bisra et al. y
Wood et al. en [Fuentes candidatas](#fuentes-candidatas). Falta verificar el
contexto local: hábitos de lectura, acceso a textos y necesidades de los
estudiantes de Cibertec. `[VERIFICAR: entrevistas o encuesta]`

### Económico

Margen puede funcionar sin costo de proveedor para leer, guardar progreso,
escuchar con la voz del iPhone y repasar intentos ya guardados. La ayuda con IA y
la voz Deepgram sí dependen de servicios pagados y de cuotas. El costo real
depende del proveedor, del modelo, del volumen y del tipo de cambio.

Para el informe, compara el costo local con el costo de nube y registra la fecha
de consulta. No incluyas precios sin fuente ni supongas que el plan gratuito
alcanza para la demo. `[VERIFICAR: precio vigente de DeepSeek, Deepgram y
hosting; consumo estimado por demo]`

También corresponde analizar el costo para el usuario: necesita un iPhone o un
simulador para la demo, aunque el producto final apunta a iPhone. `[VERIFICAR:
dispositivos disponibles en el equipo]`

### Tecnológico

La app usa iOS 17 o posterior, Xcode 16 o posterior, Swift, UIKit programático,
Core Data, PDFKit, Readium 3.11.1, Vision, AVFoundation, `UserNotifications` y un
endpoint compatible con OpenAI. Los riesgos son la disponibilidad y la cuota de
los proveedores, los cambios de modelo o de voces, la calidad del OCR en páginas
escaneadas y el esfuerzo de construir la interfaz en UIKit sin perder
comportamiento.

La lectura, la voz nativa y los repasos guardados siguen funcionando sin red. La
ayuda con IA y la voz en la nube no. Esa degradación es parte del diseño y debe
aparecer en el informe.

### Político y legal (opcional)

El texto importado es dato del usuario. La app pide consentimiento por acción.
**Pista**, **Claro**, **Explícalo tú**, el audio de un párrafo y **Repaso** envían
solo la entrada seleccionada para esa acción. La preparación opcional de audio
para todo el libro es distinta: después de su propia divulgación y aceptación,
envía el texto del documento a Deepgram en fragmentos acotados. El backend
mantiene las claves de proveedor; cada proveedor externo puede tener sus propias
políticas de retención. El informe debe distinguir consentimiento de
cumplimiento legal y no afirmar que la app cumple una norma sin revisión.

También hay que citar la licencia del proyecto y respetar los derechos de los
textos usados en la demo. `[VERIFICAR: licencia, términos de los proveedores,
política de datos del curso]`

### Ecológico (opcional)

La lectura se procesa localmente, mientras que la IA, la voz en la nube y la
preparación opcional de audio para todo el libro consumen red y cómputo remoto.
No hay mediciones en el repositorio. Si se incluye esta variable, preséntala
como análisis cualitativo y no inventes huellas de carbono. `[VERIFICAR:
consumo o política del proveedor, si el equipo decide incluirlo]`

## Estructura propuesta del informe

La siguiente estructura cubre los requisitos y permite llegar a las tres
conclusiones y tres recomendaciones sin repetir contenido.

| Sección | Qué incluir | Fuente principal |
| --- | --- | --- |
| Portada y datos | Nombre, curso, integrantes, docente, periodo, commit | Esta guía |
| Resumen ejecutivo | Problema, propuesta, alcance y estado real | [Producto](product.md) |
| Planteamiento del problema | La interrupción de la lectura y la necesidad de volver al texto | [Producto](product.md#problem-and-audience) |
| Objetivos | Objetivo general y dos SMART | [Objetivos](#objetivos-propuestos) |
| Justificación y beneficiarios | Directos e indirectos, con evidencia | [Beneficiarios](#problema-y-beneficiarios) |
| Marco referencial | Autoexplicación, lectura en voz alta, simplificación, ayuda con IA | [Investigación](research.md) |
| Análisis SEPTE | Tres variables como mínimo, con fuentes | [SEPTE](#análisis-septe) |
| Alcance y requisitos | Incluido, excluido y límites | [Alcance](#alcance-de-la-primera-versión) |
| Arquitectura y diseño | App, backend, Core Data, flujo de datos y consentimiento | [Arquitectura](architecture.md) |
| Implementación | UIKit, Core Data, REST y herramientas nativas | [Arquitectura](architecture.md), [UIKit](uikit-migration.md) |
| Pruebas y validación | Automatizadas, humo, archivos largos y usabilidad | [Desarrollo](development.md#automated-checks) |
| Resultados | Solo resultados reales, con fecha y commit | `[VERIFICAR]` |
| Conclusiones | Máximo tres, ligadas a objetivos y evidencia | `[VERIFICAR]` |
| Recomendaciones | Máximo tres, accionables y realistas | `[VERIFICAR]` |
| Referencias | Fuentes citadas en el texto | [Fuentes](#fuentes-candidatas) |
| Anexos | Capturas, esquema, rutas, resultados y guion | [Demo](demo.md) |

## Guion de demostración

La presentación dura entre tres y cinco minutos. El guion detallado, con tiempos y
planes de respaldo, está en [Guía de usuario y demo](demo.md#three-to-five-minute-demo).
Para el informe, resume así:

1. Presentar el problema con un párrafo denso y la pérdida del hilo.
2. Importar un TXT y mostrar la lectura por bloques, los modos scroll y páginas,
   y la posición guardada.
3. Escuchar un bloque con la voz del iPhone y, si hay tiempo, con Deepgram.
4. Pedir **Pista** o **Claro**, mostrar el consentimiento, comparar con
   **Original** y explicar la alerta de números.
5. Abrir **Repaso**, aceptar el consentimiento de sección, responder tres
   preguntas y volver al párrafo citado.
6. Cerrar con la racha y la idea de que la lectura sigue disponible sin IA.

Ensayar una versión sin conexión o con el backend detenido. Si un proveedor falla
en vivo, muestra el error y el reintento; es una conducta diseñada, no un fallo
que deba ocultarse.

## Formato y entrega

El brief del curso describe el formato del informe. Confirma cada punto con la
versión vigente antes de exportar.

- Tamaño A4, letra Arial 11, interlineado simple.
- Márgenes de 3 cm arriba y abajo, y 2.5 cm a los lados.
- Hasta tres conclusiones y tres recomendaciones.
- Citas en notas al pie y referencias completas.
- Reconocer la autoría y el material reutilizado según las reglas del curso.
- El informe pesa 60% y la presentación 40%.
- Se piden al menos seis avances: tres antes de la revisión calificada y tres
  antes de la presentación final. Los avances empiezan en la semana 3.

Estos datos provienen del [contexto del curso](first-version.md#course-context).
Si el brief cambió, prevalece el brief. Este archivo Markdown es una fuente de
trabajo; exporta el informe al formato que exija el curso, por ejemplo Word o
PDF, antes de entregarlo.

## Evidencias y verificación

Guarda cada evidencia con fecha, commit, dispositivo o simulador y versión de
Xcode. Una captura sin commit es difícil de defender en la revisión. Los
resultados de abajo son registros anteriores incluidos como punto de partida;
no prueban que el checkout actual haya pasado esas comprobaciones. Repítelas
para la entrega y anota el commit y el entorno.

| Evidencia | Cómo obtenerla | Resultado registrado anteriormente | Dónde usarla |
| --- | --- | --- | --- |
| Pruebas del backend | `node --test backend/test/*.test.mjs` | Reejecuta en el commit de entrega; no se verificó durante esta revisión documental | Implementación y pruebas |
| Pruebas de iOS | `xcodebuild test` según [Desarrollo](development.md#automated-checks) | El registro histórico de 57 pruebas corresponde al commit de UIKit indicado arriba; no es resultado del checkout actual | Pruebas y anexos |
| Compilación | Build del esquema **Margen** en un simulador iPhone | Reejecuta y registra commit, Xcode y simulador; esta revisión no compiló la app | Implementación |
| Importación y reapertura | Importar los tres formatos y reabrir | Pendiente de verificación | Demo y Core Data |
| Audio nativo y en la nube | Reproducir un bloque en cada modo | Pendiente de verificación | Herramientas nativas |
| Ayuda con consentimiento | **Pista**, **Claro**, **Explícalo tú** | Pendiente de verificación | REST y privacidad |
| **Repaso** | Consentimiento, tres preguntas y cita | Pendiente de verificación | Core Data y validación |
| Sin conexión | Detener el backend y seguir leyendo | Pendiente de verificación | Robustez |
| Usabilidad | Al menos 4 de 5 participantes | Pendiente de ejecución | Objetivo 2 y conclusiones |
| UIKit | Build, XCTest y humo sobre la rama integrada | Integrado; comprobaciones en dispositivo pendientes | Interfaz |

Comandos de referencia, sin credenciales:

```sh
node --test backend/test/*.test.mjs
xcodebuild test -project Margen.xcodeproj -scheme Margen \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -resultBundlePath TestResults.xcresult
```

El flujo de integración continua está en
[`ios.yml`](../.github/workflows/ios.yml). Adjunta el bundle `.xcresult` o el
enlace de la ejecución, no solo una captura del resultado.

## Pendientes del equipo

Completa esta tabla antes de la entrega. Una casilla vacía es una deuda de
evidencia, no un resultado.

| Tema | Qué falta | Responsable | Fecha |
| --- | --- | --- | --- |
| Rúbrica y brief | Confirmar requisitos, pesos y formato vigentes | `[VERIFICAR]` | `[VERIFICAR]` |
| Autores | Nombres, códigos y aportes | `[VERIFICAR]` | `[VERIFICAR]` |
| Nombre y licencia | Confirmar el nombre final y elegir licencia | `[VERIFICAR]` | `[VERIFICAR]` |
| Objetivos | Validar los dos SMART con el docente | `[VERIFICAR]` | `[VERIFICAR]` |
| SEPTE | Verificar fuentes y completar datos locales | `[VERIFICAR]` | `[VERIFICAR]` |
| Usabilidad | Ejecutar la prueba y registrar resultados | `[VERIFICAR]` | `[VERIFICAR]` |
| iOS | Compilar, ejecutar XCTest y adjuntar evidencia | `[VERIFICAR]` | `[VERIFICAR]` |
| Dispositivo | Notificaciones, Deepgram y VoiceOver en iPhone | `[VERIFICAR]` | `[VERIFICAR]` |
| Costos | Precios, cuotas y retención de proveedores | `[VERIFICAR]` | `[VERIFICAR]` |
| UIKit | Verificar la interfaz integrada y actualizar estados | `[VERIFICAR]` | `[VERIFICAR]` |
| Capturas | Guardar demo con commit y dispositivo | `[VERIFICAR]` | `[VERIFICAR]` |
| Revisión final | Enlaces, citas, ortografía y credenciales | `[VERIFICAR]` | `[VERIFICAR]` |

## Frases que no deben usarse sin evidencia

Estas afirmaciones suenan bien en una presentación, pero necesitan un resultado
real o una fuente. Si no existe, reformula como hipótesis o como decisión de
diseño.

- "Margen mejora la comprensión lectora." Es una hipótesis; la prueba de
  usabilidad mide el flujo, no el aprendizaje.
- "El 80% de los usuarios..." o cualquier porcentaje sin una prueba registrada.
- "Los estudiantes prefieren..." sin entrevistas o datos.
- "Cumple todos los requisitos de la rúbrica." Solo el instructor lo confirma.
- "La IA nunca se equivoca" o "las citas siempre son correctas". El diseño valida
  citas y números, pero el significado puede cambiar.
- "Los datos están 100% seguros." Hay proveedores externos y datos que salen del
  dispositivo con consentimiento.
- "Reemplaza al docente" o "es un tratamiento para la dislexia". El producto no
  hace esas afirmaciones.
- "La app funciona en todos los iPhone." El objetivo es iOS 17 o posterior y la
  verificación es limitada.

## Fuentes candidatas

Cita en el formato que exija el curso y conserva la fecha de consulta. Las
fuentes internas explican decisiones; las externas respaldan el problema o la
tecnología. Ninguna fuente externa prueba por sí sola que Margen funcione.

| Fuente | Uso propuesto | Enlace |
| --- | --- | --- |
| Bisra et al., revisión sobre autoexplicación | Fundamento de **Explícalo tú** | [Resumen de la revisión](https://www.clearinghouse.edu.tum.de/wp-content/uploads/2023/09/CHU-KR-25_ENG_Bisra_2018_Selbsterklaerungen.pdf) |
| Bastani et al., estudio de asistencia con IA en matemáticas | Precaución sobre cómo se ofrece la ayuda | [Estudio](https://pmc.ncbi.nlm.nih.gov/articles/PMC12232635/) |
| Wood et al., revisión de lectura en voz alta | Fundamento del audio y límites de la evidencia | [Revisión](https://pmc.ncbi.nlm.nih.gov/articles/PMC5494021/) |
| Devaraj et al., factibilidad de la simplificación automática | Fundamento de **Original** y la alerta de números | [Artículo ACL](https://aclanthology.org/2022.acl-long.506/) |
| Riddled | Inspiración para la ayuda junto al trabajo del lector | [Sitio](https://www.riddled.ai/) |
| Apple PDFKit | Extracción de texto y renderizado de PDF | [Documentación](https://developer.apple.com/documentation/pdfkit) |
| Apple Vision | Reconocimiento de texto en el dispositivo | [Documentación](https://developer.apple.com/documentation/vision) |
| Apple AVFoundation | Reproducción de audio y voz nativa | [Documentación](https://developer.apple.com/documentation/avfoundation) |
| Apple `UserNotifications` | Recordatorio local | [Documentación](https://developer.apple.com/documentation/usernotifications) |
| Apple Core Data | Persistencia local | [Documentación](https://developer.apple.com/documentation/coredata) |
| Readium Swift Toolkit | Apertura de EPUB reflowable | [Repositorio](https://github.com/readium/swift-toolkit) |
| Deepgram TTS | Voces en la nube | [Guía de voces](https://developers.deepgram.com/docs/tts-models) |
| Deepgram Speak API | Contrato de audio | [Referencia](https://developers.deepgram.com/reference/text-to-speech/speak-request) |
| DeepSeek API | Endpoint compatible con OpenAI | [Documentación](https://api-docs.deepseek.com/) |
| Brief del curso | Requisitos, rúbrica y formato | `[VERIFICAR: enlace o PDF del curso]` |

### Evidencia interna

| Documento | Qué aporta al informe |
| --- | --- |
| [Producto](product.md) | Problema, audiencia, flujo y comportamiento |
| [Investigación](research.md) | Ideas de diseño, fuentes y preguntas abiertas |
| [Plan de la primera versión](first-version.md) | Alcance, requisitos del curso, arquitectura y validación |
| [Arquitectura](architecture.md) | Flujo de datos, Core Data, límites, REST y privacidad |
| [Desarrollo](development.md) | Configuración, mapa de código y comprobaciones |
| [Guía de usuario y demo](demo.md) | Recorridos y guion de la presentación |
| [Interfaz con UIKit](uikit-migration.md) | Diseño, contrato de comportamiento y resultados de verificación |
| [Hito del domingo](sunday-milestone.md) | Contexto histórico del primer 50% |

## Siguientes pasos

1. Confirmar el brief y asignar responsables a la tabla de pendientes.
2. Congelar el commit de entrega y ejecutar las pruebas en un Mac o en CI.
3. Completar la prueba de usabilidad y registrar resultados reales.
4. Completar los recorridos de la demo y registrar los resultados en
   [UIKit](uikit-migration.md).
5. Cerrar conclusiones y recomendaciones con evidencia, no con promesas.
6. Ensayar la demo cronometrada y guardar un respaldo en video.
