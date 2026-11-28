# 05 — Models (модели данных)

Папка `PermissionsAuditor/Models/`. Здесь только **структуры данных** — никакой логики ввода-вывода
и никакого UI. `struct`/`enum` в Swift — это типы-значения (копируются при передаче).

## TCCModels.swift

Файл: [`Models/TCCModels.swift`](../../PermissionsAuditor/Models/TCCModels.swift)

### `enum TCCAuth`
Статус разрешения: `allowed`, `limited`, `denied`, `unknown`.
- `isGranted` — true для `allowed`/`limited` (доступ реально есть).
- `fromAuthValue(_:)` — превращает число `auth_value` из БД (0/2/3/…) в кейс.
- `fromLegacyAllowed(_:)` — поддержка старой схемы, где вместо `auth_value` была колонка `allowed` (0/1).

### `enum TCCSource`
Из какой базы запись: `.user` или `.system`. Поле `label` — «User»/«System» для UI.

### `struct PermissionGrant`
Одна строка таблицы `access` (один грант). Поля:
`client`, `clientType`, `service` (сырой `kTCCService…`), `auth`, `authReason`, `indirectTarget`
(для Automation — кем управляют), `lastModified`, `source`, `csreq` (слепок подписи).
- `info: ServiceInfo` — вычисляемое: человекочитаемое описание сервиса (из `ServiceCatalog`).

### `enum AppPresence`
`found` / `notFound` — найдено ли приложение в системе.

### `struct PresenceCheck`
Одна строчка «светофора» в поповере presence: `label` (название условия), `passed` (🟢/🔴), `detail`
(путь/пояснение). Подробнее — [09](09-presence-origin.md).

### `struct AppEntry` — ключевая модель строки списка
Одно приложение со всеми его правами (после группировки и схлопывания дублей). Поля:

| Поле | Что это |
|---|---|
| `key` | канонический ключ группировки (путь к `.app` или сырой client) |
| `displayName` | имя для показа |
| `origin` | `AppOrigin`: `apple` / `thirdParty` / `unknown` |
| `teamID` | Team ID разработчика (для сторонних) |
| `presence` | `found` / `notFound` |
| `checks` | массив `PresenceCheck` — обоснование вердикта presence |
| `revocable` | можно ли сбросить через `tccutil` |
| `iconClient` | по какому client брать иконку из кэша |
| `clients` | **все** сырые TCC-client'ы, объединённые в эту строку (для отзыва) |
| `grants` | права, **по одному на сервис** (самый разрешающий статус) |

> Почему `clients` — массив: одно приложение может быть записано в TCC под несколькими
> идентификаторами (напр. `com.google.Chrome.beta` и `Google Chrome Beta.app.bundle`). Мы их
> объединяем в одну строку. См. [09](09-presence-origin.md#merge).

`==`/`hash` сравнивают по содержанию (без иконки), чтобы SwiftUI понимал, изменилась ли строка.

## ServiceCatalog.swift

Файл: [`Models/ServiceCatalog.swift`](../../PermissionsAuditor/Models/ServiceCatalog.swift)

Превращает сырой `kTCCService…` в человекочитаемое описание.

### `enum ServiceCategory`
Категория права для группировки фильтра и цвета чипа: `media`, `personal`, `files`, `control`,
`system`, `other`. У каждой — `title`, `color` (SwiftUI `Color`), `sortIndex`.

### `struct ServiceInfo`
`service` (сырой id), `displayName` (напр. «Camera»), `symbol` (SF Symbol для иконки чипа),
`category`, `settingsAnchor` (якорь для диплинка в System Settings).

### `enum ServiceCatalog`
- `info(for: "kTCCServiceCamera")` → `ServiceInfo`. Если сервис неизвестен — **graceful fallback**:
  убирает префикс `kTCCService`, ставит иконку-замок, категорию `.other`. То есть незнакомое право
  не ломает приложение, просто показывается «как есть».
- `table` — словарь известных сервисов (≈40 записей), включая коднеймы (`Liverpool→Location`,
  `Ubiquity→iCloud`, `Willow→Home`, `ShareKit→Sharing` и пр.).

> Добавить новое право = одна строка `make("kTCCServiceX", "Имя", .category, "sf.symbol", "Privacy_Anchor")`.

Дальше: [Services →](06-services.md)
