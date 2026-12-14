# Cuentas, estadísticas y datos de uso

Margen mantiene la lectura local como camino principal y añade, de forma
opcional, **Supabase Auth** para las cuentas y un envío de estadísticas
estructuradas a **PostgreSQL en Railway** a través del backend Node.js existente.
No hay panel web ni administración de cuentas en esta entrega, y la app no
ofrece banear ni borrar. El backend sí implementa esas dos acciones para que el
panel del equipo las invoque; el contrato está en
[baneo y borrado de cuentas](account-ban-and-deletion-plan.md).
Esta página sustituye la propuesta anterior centrada en un panel administrativo.
[Plan de la primera versión](first-version.md)

## Decisiones

| Tema | Decisión |
| --- | --- |
| Identidad | Supabase Auth con correo y contraseña, desde la app UIKit. El nombre visible es opcional. |
| Sesión | Se guarda en el llavero de iOS. Se restaura al abrir y se renueva con el refresh token. |
| Datos de producto | PostgreSQL en Railway, escrito solo por el backend Node.js. El iPhone nunca abre una conexión a la base de datos. |
| Estadísticas | Consentimiento propio, desactivado por defecto. Sin cuenta o sin permiso no sale actividad. |
| Panel | Fuera de este repositorio. El equipo consulta la base con sus propias herramientas. |
| Claves | La clave publicable (anon) de Supabase vive en la app. Las claves de proveedores y la cadena de PostgreSQL viven solo en el servidor. |

Supabase administra credenciales e identidad. Su proyecto gratuito incluye una
base PostgreSQL interna para Auth; Margen **no** la usa para actividad. Railway
PostgreSQL guarda únicamente el vínculo interno de cuenta, el consentimiento,
los eventos permitidos y el consumo informado por los proveedores. Revisar las
cuotas de Supabase antes del lanzamiento.

## Cuenta e inicio de sesión

**Cuenta** se abre desde el botón de persona en **Inicio**. La pantalla sigue
disponible sin iniciar sesión y explica que la cuenta es opcional. Ofrece:

- crear cuenta con correo, contraseña y nombre visible opcional;
- iniciar sesión con correo y contraseña;
- cerrar sesión;
- activar o desactivar el envío de estadísticas de uso.

No se pide cuenta para importar, leer, escuchar con la voz del iPhone, guardar la
posición, mantener la racha ni usar **Repaso**. Si Supabase no está configurado,
la pantalla lo indica y todo lo local sigue funcionando. Si la sesión vence sin
conexión, la lectura continúa y el envío de estadísticas se detiene hasta que la
sesión se renueve o el lector vuelva a entrar.

La app usa la API REST de Auth de Supabase (`/auth/v1/signup`,
`/auth/v1/token?grant_type=password`, `grant_type=refresh_token` y
`/auth/v1/logout`) desde un cliente pequeño en Swift. Evita añadir un SDK o una
dependencia de interfaz al target UIKit y mantiene la misma superficie probada
con `URLProtocol`. Si el equipo prefiere `supabase-swift`, puede sustituir el
cliente sin cambiar el contrato de sesión ni los permisos. No se usa un flujo de
enlace mágico; por eso no hace falta un esquema de URL o deep link. Si más
adelante se añade recuperación de contraseña por enlace o magic link, habrá que
registrar un deep link y una URL de redirección en Supabase.

Variables de compilación de la app (valores públicos):

| Build setting | Info.plist | Uso |
| --- | --- | --- |
| `MARGEN_SUPABASE_URL` | `MargenSupabaseURL` | URL HTTPS del proyecto, por ejemplo `https://abcdefgh.supabase.co`. |
| `MARGEN_SUPABASE_ANON_KEY` | `MargenSupabaseAnonKey` | Clave publicable/anon. Nunca la clave de servicio. |

## Consentimiento y qué se envía

El permiso de estadísticas es independiente del permiso para **Pista**,
**Claro**, **Explícalo tú**, el audio de Deepgram y **Repaso**. Está desactivado
por defecto para cada cuenta y se guarda en el dispositivo. Al desactivarlo:

1. se deja de encolar actividad;
2. se descartan los eventos pendientes de esa cuenta;
3. se informa al servidor para que rechace nuevos lotes de esa cuenta.

Al cerrar sesión o cambiar de cuenta se descarta la cola de la cuenta anterior,
de modo que nunca se envía bajo otra identidad. Los eventos llevan el UUID de la
cuenta que los generó dentro del archivo local de cola; ese UUID **no** viaja en
el cuerpo de la petición: el servidor toma la identidad del token verificado.

### Conciliación entre dispositivos

La fila de consentimiento es de la cuenta, no del dispositivo, así que dos
iPhone pueden discrepar. Sin preguntar al lector, la app aplica esta política:

1. El servidor manda sobre la copia local. Cada envío empieza por
   `GET /v1/account/session`; sin una respuesta confirmada no sale ningún lote.
   Un dispositivo que estuvo desconectado adopta una baja hecha en otro y
   descarta su cola en lugar de subirla.
2. La copia local solo cambia con una acción explícita del lector. Un envío
   normal nunca reafirma el permiso guardado: si no hay un cambio pendiente, la
   app no escribe consentimiento.
3. Activar escribe primero en el servidor. El permiso local queda como cambio
   pendiente (`grant`), que no recolecta ni envía nada hasta que el servidor
   confirma el alta. Si el lector cambia de opinión antes, el cambio pendiente se
   sustituye.
4. Desactivar tiene efecto inmediato en el dispositivo: deja de encolar, borra la
   cola de esa cuenta y guarda la revocación pendiente (`revoke`) para
   reintentarla hasta que el servidor la confirme.
5. Una baja nunca se pierde: el servidor acepta siempre `granted:false` y cada
   baja explícita, aunque el estado ya fuera desactivado, avanza la versión de la
   fila. Un alta solo se acepta si el dispositivo declara la fila que ya observó
   (`expectedUpdatedAt`). La decisión y la escritura ocurren en una sola
   comparación atómica en la base de datos, así que dos solicitudes simultáneas
   no pueden colarse entre la lectura y la escritura. Si otro dispositivo cambió
   la fila mientras tanto y el cambio fue una baja, el servidor responde
   `409 consent_conflict` con el estado actual y la app lo adopta; no resucita el
   permiso. El lector puede volver a activarlo con un toque, ya con la fila nueva
   a la vista.
6. Una versión de aviso que la app no conoce cuenta como desactivada, nunca como
   permiso.
7. Una respuesta empezada antes de un cambio explícito nunca lo pisa. Cada
   cambio local avanza una revisión interna; una lectura de consentimiento que
   vuelve tarde se descarta y se reconcilia de nuevo con la intención más
   reciente. Así, una baja hecha mientras se esperaba la respuesta no se pierde
   y ningún lote sale antes de que el servidor confirme la revocación.

Además, cada solicitud de IA o voz lleva `X-Margen-Analytics-Consent: denied`
cuando el lector desactivó el permiso en ese dispositivo, aunque la revocación
todavía no haya llegado al servidor. Es una señal solo restrictiva: la app nunca
envía un valor que active la atribución, y el backend sigue exigiendo identidad
verificada y su propio consentimiento activo.

El mismo permiso decide las escrituras que dependen de él. El backend no lee el
consentimiento y luego escribe en dos pasos: la inserción de eventos toma el
bloqueo de la fila de consentimiento (`for share`) y comprueba `granted` y la
versión de aviso vigente dentro de la misma transacción que inserta. Si una baja
ya se confirmó, el lote se rechaza y no se escribe ningún evento; si la baja
llega mientras la inserción ya tiene el bloqueo, espera a que esa transacción
termine. El consumo del proveedor se decide igual, en la transacción que inserta
la fila: sin permiso vigente, el intento se guarda con `user_id` nulo. Una baja
no borra lo que ya se confirmó antes: ese es el límite normal de una operación
en vuelo.

La pantalla de **Cuenta** explica en español qué se envía y qué no. Los campos
están cerrados a una lista blanca; no existe ningún campo de texto libre.
Mientras un cambio espera confirmación, la pantalla lo dice con exactitud: un
alta pendiente no se presenta como activa y avisa de que no se envía nada hasta
la confirmación del servidor; una baja pendiente indica que la recopilación
local ya paró y que se sincronizará al volver la conexión. El mensaje se
recalcula cuando llega la confirmación.

| Evento | Cuándo | Campos exactos |
| --- | --- | --- |
| `app_active` | Al activarse la app, como máximo una vez por día local y cuenta | `localDate` (`AAAA-MM-DD`), `timeZone` (identificador de zona) |
| `import_finished` | Al terminar, fallar o cancelarse una importación manual o de ejemplo | `operationId`, `format` (`txt`/`epub`/`pdf`), `origin` (`manual`/`bundled_example`), `result` (`completed`/`failed`/`cancelled`), `documentId` opcional para importaciones completadas |
| `reading_interval` | Cada 60 s con el lector visible en primer plano y al salir o pasar a segundo plano | `sessionId`, `format`, `startedAt`, `endedAt`, `seconds`, `documentId` opcional |
| `listening_interval` | Durante reproducción efectiva y al pausar, detener o cambiar de motor | `sessionId`, `format`, `voiceEngine` (`native`/`deepgram`), `startedAt`, `endedAt`, `seconds`, `documentId` opcional |
| `review_started` | Al guardar las preguntas de un intento | `questionCount`, `attemptId` opcional |
| `review_completed` | Al completar por primera vez un intento guardado | `questionCount`, `durationSeconds`, `attemptId` opcional |
| `help_shown` | Al mostrar un resultado nuevo en la hoja de ayuda visible | `action` (`pista`/`claro`/`explica`) |
| `provider_usage` | En el backend por cada intento que llega al proveedor | `attemptId`, cuenta con consentimiento activo o `null` (decidido en la misma transacción que la inserción), `action`, `provider`, `model`, `outcome`, `latencyMs`, tokens informados y `usageKnown` |

Nunca se envían ni se guardan nombres de archivo, títulos, rutas, párrafos,
texto reconocido por OCR, respuestas de IA, explicaciones del lector, preguntas,
opciones, respuestas, citas, puntuaciones de **Repaso**, ubicación precisa ni
metadatos libres. Tampoco se deduce un tema a partir del contenido de un libro:
esa métrica queda no soportada en lugar de subir texto.

El tiempo de lectura y el de escucha se envían como tipos de evento separados.
La app no calcula un total combinado, así que los minutos solapados no se
cuentan dos veces. La racha sigue la regla local existente de una apertura por
día; el servidor puede unir días locales distintos sin recibir el historial del
dispositivo.

### Datos para el panel

La app añade referencias opacas de documento e intento por cuenta e
instalación. Las calcula con HMAC-SHA-256 y una clave que queda en el iPhone,
con ámbitos distintos para documentos y repasos. El contrato v1 admite
eventos de versiones anteriores sin esas referencias. Los eventos conservan
su deduplicación por cuenta e ID de envío. En producción se aplica primero la
[migración 003](../backend/migrations/003_activity_statistics.sql) con el backend,
antes de distribuir la app que emite los nuevos eventos.

- **Días de lectura o escucha y última actividad.** Usa la unión de intervalos
  positivos de ambos tipos. Agrupa por día en la zona del panel y recorta los
  intervalos que cruzan los límites del período.
- **Adopción de voz, Repaso y ayudas.** Cuenta usuarios distintos por motor de
  escucha, inicio o cierre de Repaso y acción de `help_shown`. Usa como base a
  los lectores con actividad de lectura o escucha si la etiqueta dice «de los
  lectores». Los intentos a proveedores siguen en `provider_usage`.
- **Primera lectura y retorno en la segunda semana.** Para primera lectura tras
  activar estadísticas, une el primer intervalo positivo a
  `analytics_consent.first_grant_observed_at` y cuenta cohortes cuya ventana de
  siete días cerró. La fecha se guarda en el primer otorgamiento observado por
  el backend actualizado y se conserva en otorgamientos posteriores. Los
  consentimientos históricos carecen de esta fecha hasta un nuevo
  otorgamiento. Para retorno en la segunda semana, observa si una cuenta
  vuelve a leer o escuchar entre los días 7 y 13 después de su primera
  actividad observada y usa cohortes con la ventana completa.
- **Documentos retomados y conversión por formato.** Une importaciones
  completadas e intervalos por cuenta y `documentId`. Para retomados, busca
  actividad en otro día en los siete días siguientes al primer uso observado.
  Para conversión, cuenta los documentos importados con algún intervalo
  asociado, incluso si se leyó la primera parte mientras terminaba la
  importación. Los intervalos también cubren documentos que ya estaban en la
  biblioteca.
- **Finalización de Repaso.** Une inicios con cierres posteriores por cuenta y
  `attemptId`. Agrupa por fecha de inicio. Un repaso antiguo puede tener un
  cierre con referencia y un inicio histórico sin referencia. Calcula las
  tasas de documentos y repasos sobre cohortes con las referencias
  correspondientes y permite que el cierre caiga fuera del período de inicio.

El consumo de IA se registra en el backend con los tokens que devuelve el
proveedor. Se lee `usage` **antes** de validar el contenido generado: una
respuesta que Margen rechaza igualmente consumió tokens. Si el proveedor no
informa tokens, la fila queda como desconocida; no se estiman tokens ni dólares.
Deepgram se registra como solicitud con consumo desconocido, separado de los
tokens de IA. El gasto se asocia a una cuenta solo cuando esa cuenta habilitó
las estadísticas en el servidor y el dispositivo no informa una baja local; sin
sesión o sin permiso se guarda con `user_id` nulo y se etiqueta como no asociado.

## Backend

Rutas nuevas, pequeñas y sin administración:

| Ruta | Método | Autorización | Cuerpo | Respuesta |
| --- | --- | --- | --- | --- |
| `/v1/analytics/consent` | POST | `MARGEN_API_TOKEN` (si está configurado) + token Supabase verificado | `{"granted":true,"policyVersion":"2026-12-09","expectedUpdatedAt":"<ISO observado>"}` | estado del consentimiento, o `409` `consent_conflict` con el estado actual |
| `/v1/analytics/events` | POST | igual | `{"events":[...]}` | `{"accepted":n,"inserted":n}` |
| `/v1/account/session` | GET | igual | — | `userId`, `username`, consentimiento |

El token de Supabase viaja en `X-Supabase-Auth: Bearer <access_token>`. El
`MARGEN_API_TOKEN` incrustado sigue usando `Authorization` y no se considera
prueba de identidad. Las rutas de IA y voz aceptan el token de Supabase de forma
opcional: si falta o no es válido, la ayuda sigue funcionando y el consumo se
marca como no asociado. En las rutas de estadísticas el token es obligatorio y
el UUID de usuario se toma solo del token verificado; un `userId` en el cuerpo
se rechaza.

Validación del servidor:

- firma HS256 con `SUPABASE_JWT_SECRET` o firma asimétrica con el JWKS del
  proyecto (`SUPABASE_JWKS_URL`, o derivado de `SUPABASE_URL`), algoritmo
  permitido, `exp`/`nbf`/`iat` con 60 s de tolerancia, `iss`, `aud`
  `authenticated` y rol de lector;
- consentimiento activo para la versión de aviso vigente;
- consentimiento decidido y escrito en una sola sentencia atómica
  (`insert … on conflict … where`): una baja se acepta siempre y avanza la
  versión incluso si ya estaba desactivado; un alta solo si la fila observada
  (`expectedUpdatedAt`) coincide con la vigente o no existe fila, de modo que un
  alta atrasada no revive un permiso revocado (`409 consent_conflict` con el
  estado actual) ni puede ganar a una baja simultánea;
- lote de 1 a 50 eventos, cuerpo JSON de 64 KiB, sin eventos repetidos;
- hora no más de 5 minutos en el futuro ni 30 días en el pasado;
- intervalos de 0 a 6 horas, `endedAt` posterior a `startedAt` y `seconds`
  coherente con la diferencia (120 s de margen);
- enums cerrados, fechas y zonas con formato, UUID válidos, sin campos extra;
- límite de 30 lotes por minuto por cuenta (en memoria; la unicidad duradera es
  la restricción de la tabla);
- inserción transaccional con `ON CONFLICT DO NOTHING` sobre
  `(user_id, client_event_id)`, de modo que un reintento no duplica, y con el
  bloqueo de la fila de consentimiento y la comprobación de la versión de aviso
  vigente en esa misma transacción: una baja concurrente no puede colarse entre
  la comprobación y la escritura;
- la atribución del consumo del proveedor se decide en la transacción que
  inserta la fila; sin permiso vigente la fila queda con `user_id` nulo y el
  intento no se pierde;
- sin registro de cuerpos, texto, tokens, contraseñas ni secretos.

Las rutas de IA conservan el comportamiento actual. Los secretos de DeepSeek y
Deepgram siguen solo en el servidor. La verificación es local contra la firma
del token; el backend no consulta `/auth/v1/user` en cada solicitud, así que una
sesión revocada sigue siendo aceptada hasta que su token expire (Supabase emite
tokens de vida corta). Las acciones de baneo o borrado pertenecen al panel del
equipo.

Variables del backend:

| Variable | Uso |
| --- | --- |
| `SUPABASE_URL` | URL HTTPS del proyecto; define emisor y endpoint JWKS. |
| `SUPABASE_JWT_SECRET` | Secreto JWT para proyectos con firma HS256. |
| `SUPABASE_JWKS_URL` | Opcional; sobrescribe el JWKS derivado de `SUPABASE_URL`. |
| `SUPABASE_JWT_ISSUER` | Opcional; sobrescribe el emisor esperado. |
| `DATABASE_URL` | Cadena interna de Railway PostgreSQL. |
| `DATABASE_SSL` | `require`, `disable` u omitido (privado de Railway sin TLS, público con TLS). |
| `DATABASE_POOL_SIZE` | Opcional, por defecto 5. |
| `MARGEN_ADMIN_TOKEN` | Secreto del panel para `/v1/admin/*`. Se comprueba antes de `MARGEN_API_TOKEN`, que nunca abre estas rutas. Sin él responden 503. |
| `SUPABASE_SERVICE_ROLE_KEY` | Clave de servicio (`service_role` o `sb_secret_…` dedicada) para la API admin de Supabase. Solo servidor; el panel no la recibe. Sin ella el baneo funciona igual y el borrado falla cerrado. |

## Base de datos

La migración versionada está en
[`backend/migrations/001_analytics.sql`](../backend/migrations/001_analytics.sql)
y se aplica con `npm run migrate --prefix backend` (requiere `DATABASE_URL`). El
servidor no abre puertos públicos de base de datos: se conecta por la red privada
de Railway.

| Tabla | Contenido |
| --- | --- |
| `margen_accounts` | `user_id` (UUID de Supabase), nombre visible opcional, fechas. Sin correo ni contraseña. |
| `analytics_consent` | Estado vigente y versión del aviso por cuenta; la versión avanza en cada baja explícita. |
| `analytics_events` | Evento permitido, hora del cliente y de recepción, `fields` JSON validado; único por cuenta e ID de cliente. |
| `provider_usage` | Un intento por fila, cuenta opcional, acción, proveedor, modelo, resultado, latencia y tokens informados. |
| `margen_schema_migrations` | Versiones aplicadas. |
| `margen_account_tombstones` | Marca de borrado que evita recrear una cuenta con un token todavía válido. |
| `margen_admin_actions` | Registro de acciones del backend de moderación; la interfaz del panel no está en este repositorio. |

Índices: `(user_id, occurred_at)`, `(event_type, occurred_at)`,
`(user_id, event_type, occurred_at)`, `(user_id, created_at)` y
`(action, created_at)` para resúmenes por cuenta, tiempo y acción.

Retención propuesta, pendiente de que el equipo la confirme antes del piloto:
conservar eventos y consumo crudos 13 meses y luego borrarlos o agregarlos por
día. El panel del equipo ejecuta esa tarea. El borrado de una cuenta lo hace el
backend en una saga: primero la lápida que revoca el acceso, después la
identidad en Supabase Auth y por último la fila de `margen_accounts`. Las
cascadas borran consentimiento y eventos, y `provider_usage.user_id` queda en
`NULL` para conservar solo totales anónimos. La app no ofrece borrar cuenta ni
banear; el botón del panel llama a las rutas `/v1/admin/*` descritas en
[baneo y borrado de cuentas](account-ban-and-deletion-plan.md).

## Verificación

Los archivos de prueba del backend cubren la firma y expiración de tokens, el
consentimiento, la conciliación entre dispositivos, la lista de eventos
permitidos, la deduplicación, los límites de solicitudes, el consumo de
proveedores, la moderación y las solicitudes a los proveedores. Esta es una
descripción de cobertura, no un resultado de ejecución para el checkout actual.
Ejecuta `node --test backend/test/*.test.mjs` y registra el commit y la salida
antes de afirmar que pasó.

La suite opcional de `backend/test/postgres.integration.test.mjs` contiene
cuatro casos de integración y solo se ejecuta cuando
`MARGEN_TEST_DATABASE_URL` apunta a una base desechable. Los casos cubren las
restricciones del esquema y la deduplicación, la serialización de consentimiento
y escrituras, la moderación y las marcas de borrado, y las escrituras tardías
contra una cuenta borrada. La existencia de estas pruebas no demuestra que se hayan
ejecutado contra un servidor PostgreSQL o la base desplegada en Railway.
- La compilación y XCTest de iOS requieren macOS y Xcode; ejecutar la sección de
  [verificación de la interfaz](uikit-migration.md#verification-plan) en un Mac o
  en la CI. En Linux no se puede afirmar que el target compile. Las regresiones
  de la app cubren la carrera del consentimiento: una lectura suspendida no
  borra ni un alta ni una baja hechas durante la espera, y no se envía ningún
  lote antes de confirmar la revocación.
- Todavía hay que configurar un proyecto real de Supabase y una base de Railway,
  y decidir la retención antes de enviar actividad de lectores reales.
