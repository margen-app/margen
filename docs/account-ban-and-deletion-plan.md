# Baneo y borrado de cuentas

Esta página documenta la implementación de moderación **solo del backend** y el
contrato que consume el panel del equipo. El botón, el formulario y la tabla del
panel viven fuera de este repositorio.

> **Estado: implementado.** Migración
> [`002_account_status.sql`](../backend/migrations/002_account_status.sql),
> servicio [`admin.mjs`](../backend/admin.mjs), métodos en
> [`store.mjs`](../backend/store.mjs), rutas en
> [`app.mjs`](../backend/app.mjs) y pruebas en
> [`admin.test.mjs`](../backend/test/admin.test.mjs). Falta solo el panel.

Contexto: [cuentas y estadísticas](accounts-and-analytics-plan.md),
[arquitectura](architecture.md).

## 1. Alcance

**Dentro:**

- Estado de cuenta (activa, suspendida, eliminada) en PostgreSQL de Railway.
- Baneo permanente o temporal y su reversión.
- Borrado de cuenta: identidad en Supabase Auth + datos en Railway.
- Puerta de acceso por solicitud, para que el baneo y el borrado surtan efecto
  en el siguiente request y no cuando expire el token.
- Endpoints administrativos llamados por el panel del equipo.
- Pruebas deterministas y de integración.

**Fuera:**

- Cualquier pantalla, botón o tabla del panel. No se toca el sitio web.
- Cambios en la app iOS. Funciona igual; ver §11.
- Borrado de documentos locales del lector. Viven solo en su dispositivo; el
  backend nunca los tuvo.
- Bloqueo por IP. Un baneo no impide leer en local ni usar la app como invitado.

## 2. El problema real (por qué no es un botón)

El backend verifica los tokens de Supabase **localmente**, sin consultar
`/auth/v1/user`:

> «La verificación es local contra la firma del token; el backend no consulta
> `/auth/v1/user` en cada solicitud, así que una sesión revocada sigue siendo
> aceptada hasta que su token expire.»
> — [accounts-and-analytics-plan.md:218](accounts-and-analytics-plan.md)

Eso obliga a tres invariantes que cualquier implementación debe respetar:

**I1. El baneo debe aplicarse en el backend, no solo en Supabase.**
La API admin de Supabase rechaza el inicio de sesión y la renovación
(`user_banned`), pero un access token ya emitido sigue siendo válido hasta su
`exp` (una hora por defecto). Si solo se banea en Supabase, la cuenta conserva
hasta una hora de acceso a IA, voz y estadísticas.

**I2. El borrado no puede confiar solo en borrar la fila.**
`ensureAccount` recrea `margen_accounts` en la siguiente solicitud autenticada.
Borrar la fila y dejar un token vivo **resucita la cuenta**. Hace falta una
lápida (`tombstone`) que sobreviva a la fila.

**I3. El estado debe consultarse en cada solicitud autenticada.**
Una lectura indexada por clave primaria. No es opcional: es la única forma de
que un baneo o borrado se aplique ya.

## 3. Modelo de datos

Migración nueva `backend/migrations/002_account_status.sql`. Las migraciones son
aditivas e idempotentes y el servidor las aplica al arrancar
([server.mjs:13](../backend/server.mjs)), así que desplegar el backend ya la
incluye.

```sql
-- Estado de la cuenta. La fila existe mientras la cuenta existe.
alter table margen_accounts
  add column if not exists status text not null default 'active',
  add column if not exists banned_at timestamptz,
  add column if not exists ban_until timestamptz,   -- null = permanente
  add column if not exists ban_reason text;

alter table margen_accounts
  add constraint margen_accounts_status
    check (status in ('active', 'banned', 'deleted')),
  add constraint margen_accounts_ban_reason_length
    check (ban_reason is null or char_length(ban_reason) <= 200);

-- Lápida: sobrevive al borrado de margen_accounts. Es lo que impide que un
-- access token aún válido recree la cuenta. No tiene FK a propósito.
create table if not exists margen_account_tombstones (
  user_id uuid primary key,
  deleted_at timestamptz not null default now(),
  -- Tras este instante la lápida puede borrarse: ningún token emitido antes
  -- del borrado sigue vivo. 30 días es holgado frente al token de 1 hora.
  purge_after timestamptz not null default now() + interval '30 days',
  supabase_deleted_at timestamptz,
  data_purged_at timestamptz
);

create index if not exists margen_account_tombstones_purge_idx
  on margen_account_tombstones (purge_after);

-- Registro de moderación. Sin FK: debe sobrevivir al borrado de la cuenta.
create table if not exists margen_admin_actions (
  id bigserial primary key,
  target_user_id uuid not null,
  action text not null,
  reason text,
  actor text,                    -- etiqueta que envía el panel; no verificable
  outcome text not null,
  created_at timestamptz not null default now(),
  constraint margen_admin_actions_action
    check (action in ('ban', 'unban', 'delete', 'delete_retry')),
  constraint margen_admin_actions_outcome
    check (outcome in ('applied', 'unchanged', 'pending', 'failed')),
  constraint margen_admin_actions_reason_length
    check (reason is null or char_length(reason) <= 200)
);

create index if not exists margen_admin_actions_target_idx
  on margen_admin_actions (target_user_id, created_at desc);
```

Nada de contenido del lector entra en estas tablas. `ban_reason` y `reason` son
texto del operador, acotado a 200 caracteres, y nunca se registra en logs.

## 4. Contrato del store

Los dos stores (`createMemoryStore`, `createPostgresStoreFromPool` en
[store.mjs](../backend/store.mjs)) deben implementar lo mismo, como ya ocurre
con consentimiento.

```js
// Una sola consulta; nunca lanza por "no existe".
// 'deleted' gana siempre sobre el estado de la fila.
async getAccountState(userId)
// -> { state: 'absent' | 'active' | 'banned' | 'deleted',
//      bannedAt: string|null, banUntil: string|null, banReason: string|null }

// Upsert de la cuenta + estado. Devuelve si cambió algo (idempotencia).
async setAccountBan({ userId, username, reason, until })  // -> { state, changed }
async clearAccountBan({ userId })                          // -> { state, changed }

// Borrado en dos fases, separadas por la llamada a Supabase.
async beginAccountDeletion({ userId })   // -> { tombstone, alreadyPurged: bool }
async markSupabaseDeleted({ userId })
async purgeAccountData({ userId })       // -> { account, consent, events, usageUnassociated }

async listAccountDeletions({ state, limit })  // -> tombstone[] para el panel
async recordAdminAction({ targetUserId, action, reason, actor, outcome })
```

**PostgreSQL, la consulta de la puerta (una ida y vuelta, siempre devuelve fila):**

```sql
select (t.user_id is not null) as tombstoned,
       a.status, a.banned_at,
       to_char(a.ban_until at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as ban_until,
       a.ban_reason
  from (select $1::uuid as user_id) probe
  left join margen_account_tombstones t on t.user_id = probe.user_id
  left join margen_accounts a           on a.user_id  = probe.user_id
```

**Orden de bloqueo.** `setAccountBan` y `beginAccountDeletion` tocan
`margen_accounts`; `purgeAccountData` también. El resto ya usa el orden «fila de
cuenta → fila de consentimiento» ([store.mjs:320](../backend/store.mjs)). Mantener
ese orden evita un interbloqueo con `insertEvents`.

**Cascadas existentes** ([001_analytics.sql:37,45,80](../backend/migrations/001_analytics.sql)):

| Objeto | Al borrar `margen_accounts` |
| --- | --- |
| `analytics_consent` | `on delete cascade` |
| `analytics_events` | `on delete cascade` |
| `provider_usage.user_id` | `on delete set null` (se conserva el consumo anónimo) |
| `margen_account_tombstones` | sin FK, **permanece** |
| `margen_admin_actions` | sin FK, **permanece** |

`purgeAccountData` cuenta y borra en la misma transacción:

```sql
select (select count(*) from analytics_events where user_id = $1) as events,
       (select count(*) from analytics_consent where user_id = $1) as consent,
       (select count(*) from provider_usage   where user_id = $1) as usage;
delete from margen_accounts where user_id = $1;
```

## 5. Módulo nuevo: `backend/admin.mjs`

Mismo patrón que `analytics.mjs`: servicio con dependencias inyectadas, sin
tocar `app.mjs` más de lo necesario.

```js
createAdminService({ store, env, fetchImpl, now, log })
  -> { assertActive(identity), ban(input), unban(input), remove(input),
       account(input), pendingDeletions(input) }
```

### 5.1 La puerta de acceso

Se llama en `app.mjs` justo después de resolver la identidad, **fuera** del
`try` que hoy silencia los errores de token en las rutas opcionales
([app.mjs:493-509](../backend/app.mjs)).

```js
async function assertActive(identity) {
  if (!identity) return;                       // invitado: sin cuenta, sin puerta
  const s = await store.getAccountState(identity.userId);
  if (s.state === 'deleted') {
    throw new AdminError(401, 'Esta cuenta ya no existe. Inicia sesión de nuevo.', 'account_deleted');
  }
  const banned = s.state === 'banned' &&
    (!s.banUntil || Date.parse(s.banUntil) > now().getTime());
  if (banned) {
    throw new AdminError(403, 'Esta cuenta está suspendida.', 'account_banned');
  }
  // 'absent' se permite: ensureAccount la crea en la primera acción.
}
```

Dos decisiones dentro de esa función:

- **401 `account_deleted` vs 403 `account_banned`.** 401 significa «la credencial
  ya no vale» y la app cierra la sesión; 403 significa «la credencial vale pero
  está prohibido». La app hoy trata ambos como `unauthorized`
  ([Analytics.swift:513](../Margen/Services/Analytics.swift)), así que nada se
  rompe; separarlos deja la puerta abierta a un mensaje distinto después.
- **Rutas opcionales: 403, no anonimato.** Hoy un token inválido en `/v1/claro`
  cae a invitado y sigue funcionando. Con un baneo eso sería un bypass trivial:
  el usuario seguiría gastando proveedor. Un token **válido** de una cuenta
  baneada debe fallar con 403. Un token **inválido** mantiene el
  comportamiento actual.

Coste: una lectura por clave primaria por solicitud autenticada. Las rutas de
proveedor ya escriben una fila de consumo, así que no cambia el orden. No se
añade caché: una caché de positivos retrasa el baneo sin que el equipo lo pida.

### 5.2 `ban` / `unban`

1. Validar UUID y `reason` (≤200 caracteres, opcional).
2. `setAccountBan`: upsert de la cuenta (también banea a quien nunca usó el
   backend) y `status='banned'`, `banned_at=now()`, `ban_until`, `ban_reason`.
   Si ya estaba baneada, `changed=false` y se conserva `banned_at`.
3. Banear en Supabase para cortar la renovación de credenciales:
   `PUT {SUPABASE_URL}/auth/v1/admin/users/{id}` con
   `{"ban_duration":"876000h"}` (100 años) o `"72h"` si hay `until`.
   `"none"` levanta el baneo.
4. Registrar la acción.

**Si Supabase falla, el baneo local sigue en pie.** Es deliberado: el estado del
backend es la autoridad; Supabase es higiene de credenciales. La respuesta
incluye `supabase.banned: false` y un código de error. Repetir el POST vuelve a
intentar actualizar Supabase.

`unban` hace lo inverso: `status='active'`, limpia `banned_*`, y
`ban_duration:"none"`.

### 5.3 `delete` — saga en cuatro pasos

```
active ──ban──▶ banned ──unban──▶ active
  │                │
  └────delete──────┴──▶ deleted (acceso revocado, auth pendiente)
                              │ Supabase OK
                              ▼
                        deleted (datos purgados)
                              │ re-POST delete = reintento idempotente
```

**Paso 1 — lápida y estado (una transacción).**
`insert into margen_account_tombstones … on conflict do nothing` +
`update margen_accounts set status='deleted'`. Desde que esto hace commit, la
cuenta no puede ni entrar ni gastar proveedor, aunque su token siga firmado.
Es también la idempotencia: un reintento ve la lápida y continúa desde ahí.

**Paso 2 — Supabase Auth.**
`DELETE {SUPABASE_URL}/auth/v1/admin/users/{id}` con
`{"should_soft_delete": false}`. Un `404` cuenta como éxito: es un borrado
idempotente. Timeout de 5 s. No se reintenta solo: el panel repite el POST, que
retoma la saga desde la lápida.

Si falla, **la respuesta es `202`** con
`state: "access_revoked_pending_auth_deletion"` y `retryable: true`. No se
devuelve error: el acceso ya está cortado, y el panel puede reintentar. Nunca se
hace el paso 3 sin el paso 2, porque entonces la cuenta quedaría borrada en la
base pero con credenciales válidas.

**Paso 3 — purga.**
`purgeAccountData` borra la fila; las cascadas limpian consentimiento y eventos y
desvinculan el consumo. Se marca `data_purged_at`.

**Paso 4 — cerrar.**
`markSupabaseDeleted` y auditar `delete` como `applied`.

**Orden importa.** Borrar primero en Supabase y luego fallar en la base deja
credenciales muertas con datos vivos y un token todavía aceptado: peor caso.
Lápida primero siempre.

**Reintento.** `POST …/delete` es idempotente: con lápida existente retoma en el
paso que falte. No hace falta una ruta aparte. `GET /v1/admin/deletions?state=pending`
lista las que quedaron a medias para que el panel las reintente.

**Una cuenta borrada puede volver a registrarse.** Supabase emite un UUID nuevo;
la lápida solo bloquea el UUID antiguo. Es el comportamiento correcto: entra
limpia, sin datos viejos.

### 5.4 Cliente de Supabase

```js
async function adminFetch(path, init) {
  if (!serviceKey) throw new RequestError(503, '…', 'auth_admin_not_configured');
  const response = await fetchImpl(`${supabaseURL}/auth/v1${path}`, {
    ...init,
    headers: {
      apikey: serviceKey,                      // service_role o sb_secret_…
      Authorization: `Bearer ${serviceKey}`,
      'Content-Type': 'application/json',
    },
    signal: AbortSignal.timeout(5_000),
    redirect: 'error',
  });
  ...
}
```

La clave de servicio **nunca sale del backend**: el panel no la recibe ni la
necesita. Solo habla con Margen.

## 6. Endpoints administrativos

Se resuelven **antes** de la comprobación genérica de `MARGEN_API_TOKEN`
([app.mjs:675](../backend/app.mjs)), porque un baneo no debe quedar al alcance de
quien tenga el token que viaja en la app.

Prefijo: `/v1/admin/`. Autenticación: `Authorization: Bearer <MARGEN_ADMIN_TOKEN>`.

| Método | Ruta | Cuerpo | Respuesta |
| --- | --- | --- | --- |
| `POST` | `/v1/admin/accounts/{userId}/ban` | `{reason?, until?, actor?}` | `200` estado |
| `POST` | `/v1/admin/accounts/{userId}/unban` | `{actor?}` | `200` estado |
| `POST` | `/v1/admin/accounts/{userId}/delete` | `{confirmUserId, reason?, actor?}` | `200` borrado / `202` pendiente |
| `GET` | `/v1/admin/accounts/{userId}` | — | `200` estado, `404` si no existe |
| `GET` | `/v1/admin/deletions?state=pending` | — | `200` lápices |

`confirmUserId` debe ser igual al `{userId}` de la ruta; es la defensa contra un
UUID mal copiado. Con `POST` y no `DELETE` para poder llevar cuerpo y evitar
borrados accidentales por prefetch.

**Ban**

```http
POST /v1/admin/accounts/8f14e45f-ceea-467a-9e4b-1a1f41d3f0a1/ban
Authorization: Bearer <MARGEN_ADMIN_TOKEN>
Content-Type: application/json

{"reason": "Abuso de /v1/claro", "until": null, "actor": "ana@equipo"}
```

```json
{
  "account": { "userId": "8f14e45f-…", "status": "banned",
               "bannedAt": "2026-12-10T18:04:11.223Z",
               "banUntil": null, "reason": "Abuso de /v1/claro" },
  "supabase": { "banned": true, "banDuration": "876000h" }
}
```

**Delete**

```http
POST /v1/admin/accounts/8f14e45f-…/delete
{"confirmUserId": "8f14e45f-…", "reason": "Solicitud del usuario"}
```

```json
{
  "userId": "8f14e45f-…",
  "state": "deleted",
  "supabase": "deleted",
  "removed": { "account": true, "consent": 1, "events": 42, "usageUnassociated": 17 }
}
```

Pendiente (`202`):

```json
{ "userId": "8f14e45f-…", "state": "access_revoked_pending_auth_deletion",
  "supabase": { "error": "auth_unavailable" }, "retryable": true }
```

**Códigos de error**

| Estado | `code` | Cuándo |
| --- | --- | --- |
| `400` | `invalid_user_id` | UUID malformado |
| `400` | `confirm_mismatch` | `confirmUserId` distinto de la ruta |
| `401` | `admin_unauthorized` | Token admin ausente o incorrecto |
| `404` | `account_not_found` | Solo en `GET` |
| `409` | `account_deleted` | Banear una cuenta con lápida |
| `503` | `admin_not_configured` | `MARGEN_ADMIN_TOKEN` sin definir |
| `503` | `store_not_configured` | Sin PostgreSQL |
| `503` | `auth_admin_not_configured` | Borrado sin clave de servicio (falla cerrado) |

Todos los errores de autenticación admin son idénticos entre sí: no delatan si
el token existe ni si el usuario existe. Comparación en tiempo constante:

```js
const digest = (v) => createHash('sha256').update(String(v)).digest();
if (!expected || !timingSafeEqual(digest(provided), digest(expected))) throw …
```

Sin `MARGEN_ADMIN_TOKEN`, las rutas admin responden `503` y **nunca** quedan
abiertas. No se reutiliza `MARGEN_API_TOKEN`: ese token viaja en la app y no debe
poder borrar cuentas.

## 7. Configuración

Añadir a `backend/.env.example` y a la tabla de variables del plan de cuentas:

| Variable | Uso |
| --- | --- |
| `MARGEN_ADMIN_TOKEN` | Secreto del panel. ≥32 bytes aleatorios. Sin él, `/v1/admin/*` responde 503. |
| `SUPABASE_SERVICE_ROLE_KEY` | Clave de servicio (`service_role` o una `sb_secret_…` dedicada) para la API admin de Supabase. Solo servidor. |

`SUPABASE_URL` ya existe y sirve de base. La clave de servicio debe ser una
clave dedicada a moderación, no la global del proyecto, si el proyecto ya usa
las claves nuevas (`sb_secret_…`); las `service_role` heredadas se retiran a
finales de 2026.

## 8. Concurrencia

| Carrera | Qué pasa | Resultado |
| --- | --- | --- |
| Baneo con una solicitud ya en vuelo | La solicitud pasó la puerta antes del commit | A lo sumo una solicitud más se registra. Misma frontera «en vuelo» que ya documenta el consentimiento. Aceptado. |
| Borrado con un `insertEvents` en vuelo | El `insert` toma un `for share` sobre la cuenta; el `delete` de la fila necesita bloqueo exclusivo | Serializan: el evento entra y la cascada lo borra, o la puerta lo rechaza. Nunca queda huérfano (`user_id` es `not null` con FK). |
| Dos clics en borrar | Lápida con `primary key` y `on conflict do nothing` | Idempotente; el segundo ve `data_purged_at` y responde `200`. |
| Borrado repetido con Supabase ya sin el usuario | `DELETE` devuelve `404` | Éxito idempotente. |
| Token vivo después del borrado | La puerta lee lápida | `401 account_deleted`; `ensureAccount` no corre, no resucita. |
| Banear una cuenta ya borrada | Lápida presente | `409 account_deleted`; no se resucita una fila. |

## 9. Pruebas

`node --test backend/test/*.test.mjs` (mismo comando que CI,
[.github/workflows/ios.yml](../.github/workflows/ios.yml)). Store en memoria para
todo salvo lo marcado.

**Autorización**

1. Sin `MARGEN_ADMIN_TOKEN` → `503` en todas las rutas administrativas.
2. Token incorrecto o ausente → `401`, mensaje indistinguible del caso 1 en
   cuanto a existencia del usuario.
3. `MARGEN_API_TOKEN` **no** abre `/v1/admin/*`.
4. El servicio no arranca ni queda abierto si la variable está vacía.

**Baneo**

5. Ban → `200`; `GET /v1/account/session` con el mismo token → `403
   account_banned`.
6. Ban → `/v1/claro` con `X-Supabase-Auth` válido → `403`, **no** anonimato.
7. Ban → `/v1/analytics/events` → `403`.
8. Segundo ban → `200`, `bannedAt` sin cambios (`changed=false`).
9. `until` en el pasado → cuenta efectivamente activa.
10. Unban → `200`; session → `200`.
11. Banear a quien nunca usó el backend crea la fila y el baneo es durable.
12. Supabase caído al banear → `200` con `supabase.banned=false`; el acceso ya
    está cortado.

**Borrado**

13. `confirmUserId` distinto → `400 confirm_mismatch`, sin cambios en la base.
14. Delete → `200` `state:deleted`; session con el token viejo → `401
    account_deleted` **aunque la fila ya no exista**.
15. Repetir delete → `200`, `alreadyPurged`.
16. Supabase caído → `202 pending`, acceso ya revocado; reintento → `200`.
17. Sin clave de servicio → `503`, y **no** se borra nada (falla cerrado).
18. Banear una cuenta borrada → `409 account_deleted`.
19. Borrar a un usuario solo-Auth (sin filas) → `200` con conteos en cero.
20. La lápida no bloquea un UUID nuevo del mismo correo.

**Integración con PostgreSQL** (`MARGEN_TEST_DATABASE_URL`)

21. Cascadas: `analytics_consent` y `analytics_events` desaparecen;
    `provider_usage.user_id` queda `null` y la fila sobrevive.
22. `getAccountState` devuelve `deleted` con lápida y sin fila.
23. Delete concurrente con `insertEvents` → sin huérfanos ni filas de una cuenta
    borrada.
24. `002` se aplica sobre una base con `001` y es idempotente al repetir.

**Verificación manual**

```bash
node --test backend/test/*.test.mjs
MARGEN_TEST_DATABASE_URL=postgresql://… node --test backend/test/*.test.mjs

curl -s -X POST "$API/v1/admin/accounts/$ID/ban" \
  -H "Authorization: Bearer $MARGEN_ADMIN_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"reason":"prueba"}'
# y con el token del usuario: GET /v1/account/session -> 403 account_banned
```

## 10. Orden de implementación registrado

Las fases de la tabla conservan el orden y las estimaciones originales. El
recuadro de estado al inicio de esta página identifica qué quedó implementado.

| Fase | Contenido | Estimación |
| --- | --- | --- |
| 1 | `002_account_status.sql` + métodos en ambos stores + `getAccountState` | 0,5 d |
| 2 | `admin.mjs`: `assertActive`, `ban`, `unban`, cliente Supabase | 0,5 d |
| 3 | Rutas y guardia de token en `app.mjs` | 0,25 d |
| 4 | Saga de borrado (`begin`/`mark`/`purge`) + `GET` de estado y pendientes | 0,5 d |
| 5 | Pruebas 1–24, incluidas las de integración | 0,5 d |

Las fases 1–5 están implementadas, incluido el baneo, el borrado y sus pruebas.

**Despliegue**

1. Backend con la migración incluida (se aplica al arrancar).
2. Definir `MARGEN_ADMIN_TOKEN` y `SUPABASE_SERVICE_ROLE_KEY` en Railway.
3. El panel del equipo apunta al endpoint y usa el token admin.
4. Probar con una cuenta de prueba: ban → 403, unban → 200, delete → 401.
5. Actualizar la documentación de alcance (ver §12).

## 11. Efecto en la app iOS

Sin cambios obligatorios. El access token de una cuenta baneada recibe `403` y el
de una cuenta borrada `401`; en ambos casos la app ya lo trata como
`unauthorized` y cierra la sesión
([Analytics.swift:513](../Margen/Services/Analytics.swift)). La lectura local y
los documentos importados no se tocan.

Mejora opcional, fuera de este plan: mostrar «Cuenta suspendida» cuando llegue
`account_banned` en vez de aparentar un cierre de sesión normal.

## 12. Límites honestos y decisiones a confirmar

**Lo que un baneo no hace.** No impide leer en local ni usar la app como
invitado, porque la cuenta es opcional por diseño
([product.md](product.md)). Corta el acceso ligado a la cuenta: IA, voz y
estadísticas. Frente a un abuso anónimo haría falta límite por IP, que este plan
no incluye.

**Disponibilidad.** La puerta consulta la base en cada solicitud autenticada. Si
esa consulta falla, las rutas que no pueden funcionar sin base (estadísticas,
sesión) responden `503 moderation_unavailable`, y las rutas de IA y voz siguen
funcionando: una caída de PostgreSQL no debe tumbar la lectura, igual que una
estadística fallida nunca tumba al lector. El hueco dura lo que dure la caída y
no lo puede provocar el usuario.

**Decisiones para el equipo** (recomendación en negrita):

| # | Decisión | Recomendación |
| --- | --- | --- |
| D1 | Autenticación del panel: token compartido o JWT admin de Supabase | **Token ahora.** JWT admin exige CORS y un rol en `app_metadata`; se puede migrar después sin cambiar el resto. |
| D2 | Qué bloquea un baneo | **Todo lo ligado a la cuenta** (IA, voz, estadísticas, sesión), no la lectura local. |
| D3 | Baneos temporales | **Sí**, con `until`. Es una columna y una comparación. |
| D4 | Auditoría | **`margen_admin_actions` retenida 13 meses**, igual que el resto. Contiene el UUID objetivo; confirmarlo con la política de privacidad vigente. |
| D5 | Vida de la lápida | **30 días**, muy por encima de la hora de vida de un token. |
| D6 | Borrado sin Supabase disponible | **Falla cerrado** (`503`); nunca borrar solo la base. |
| D7 | Borrado duro o suave en Supabase | **Duro** (`should_soft_delete: false`). El suave tampoco es reversible y deja la identidad hasheada. |

**Documentación actualizada en esta implementación:**

- [README.md](../README.md) — la moderación pasa a *Working now*; el panel sigue
  fuera de alcance.
- [architecture.md](architecture.md) — *Known gaps* apunta a este plan.
- [accounts-and-analytics-plan.md](accounts-and-analytics-plan.md) — el borrado
  describe la saga y enlaza aquí; la tabla de variables incluye los dos secretos.
- [development.md](development.md) — variables nuevas, ejemplo `curl` de baneo y
  el recuento de pruebas.

**Pendiente de decisión del equipo:** confirmar D1, D2 y D4. El resto ya está
implementado con la opción recomendada.
