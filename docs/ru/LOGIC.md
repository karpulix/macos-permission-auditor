# LOGIC.md — Permissions Auditor (macOS)

Логика и архитектура приложения. Документ — источник правды для реализации.
Версия среды: macOS 26.3 (Tahoe), Xcode 26.3, Swift 6.2, SwiftUI + Liquid Glass.

---

## 1. Что делает приложение

Нативное macOS-приложение, которое показывает, **какие приватные разрешения (TCC) выданы установленным приложениям**, и даёт быстро перейти в системные настройки, чтобы право отозвать.

Главный экран — таблица:

```
Иконка | Название приложения | [право] [право] [право] …  (чипы, перенос на новую строку)
```

- **Иконка** — иконка приложения из бандла.
- **Название** — человекочитаемое имя приложения.
- **Права** — чипы (flow-layout, с переносом). Каждый чип — кнопка, открывающая нужный раздел System Settings, где это право можно отозвать.
- **Фильтр сверху** — набор галочек/чипов по типам прав (Камера, Микрофон…). Можно выбрать несколько и оставить только приложения, у которых есть выбранные права.

---

## 2. Источник данных: TCC.db

TCC (Transparency, Consent & Control) хранит гранты в SQLite-базах. Их **две**:

| База | Путь | Что хранит |
|---|---|---|
| Пользовательская | `~/Library/Application Support/com.apple.TCC/TCC.db` | Камера, Микрофон, Контакты, Календарь, Фото, Reminders, Automation, Bluetooth, Speech… |
| Системная | `/Library/Application Support/com.apple.TCC/TCC.db` | Full Disk Access, Accessibility, Screen Recording, Input Monitoring, Developer Tools… |

Читаем **обе** и объединяем результат.
> **macOS 27 не поддерживается.** При обновлении пользовательская база переезжает в
> `/private/var/containers/Data/ProtectedSystem/<UUID>/Data/Library/Application Support/com.apple.TCC/TCC.db` —
> контейнер, который читает только система. Full Disk Access его не открывает: проверено на сборках
> приложения с подписью Apple Development и самоподписанной, а также на `/usr/bin/sqlite3` от Apple,
> запущенном из Terminal.app с Full Disk Access, — везде `authorization denied`. Закрытый API
> `TCCAccessCopyInformation` тоже ничего не отдаёт, публичного API для списка пользовательских грантов
> нет. В [release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes),
> раздел TCC → Deprecations, Apple пишет: *"Apps can no longer access the local TCC database directly."*
> Старой папки `~/Library/...` после обновления нет (а копия, если бы осталась, была бы устаревшей),
> поэтому на macOS 27 приложение показывает экран «не поддерживается» (`UnsupportedOSView`) и ничего не читает.

> Оба файла защищены: без Full Disk Access обращение даёт `Operation not permitted` / `authorization denied`. См. §8.

### 2.1. Почему именно так (альтернативы отброшены)

- `tccutil` — умеет только `reset`, не умеет читать/листать.
- Публичные API (`AVCaptureDevice.authorizationStatus` и пр.) — возвращают статус только **своего** процесса.
- MDM/Configuration Profiles (PPPC) — управляют политикой, но не дают локально прочитать гранты.
- Диплинки `x-apple.systempreferences:` — только для перехода/отзыва, не для чтения.

Вывод: чтение `TCC.db` под FDA — единственный рабочий путь.

---

## 3. Чтение базы

Алгоритм для каждой из двух БД:

1. **Скопировать** файл (`TCC.db`, а также `-wal` и `-shm`, если есть) во временную папку.
   Причина: живой файл может быть залочен и иметь незакоммиченный WAL.
2. Открыть копию в режиме `SQLITE_OPEN_READONLY`.
3. Определить набор колонок через `PRAGMA table_info(access)` — **схема плавает между версиями macOS**, нельзя хардкодить `SELECT *` с фиксированным порядком.
4. Выполнить выборку (только нужные колонки, если они присутствуют):

```sql
SELECT service, client, client_type, auth_value, auth_reason,
       indirect_object_identifier, last_modified
FROM access;
```

5. Закрыть БД, удалить временную копию.

### 3.1. Колонки таблицы `access`

| Колонка | Тип | Значение |
|---|---|---|
| `service` | TEXT | Идентификатор права, напр. `kTCCServiceCamera` (см. §4) |
| `client` | TEXT | Кто получил доступ: bundle id или абсолютный путь |
| `client_type` | INT | `0` = bundle id, `1` = абсолютный путь к бинарю |
| `auth_value` | INT | Текущий статус (см. ниже). В старых версиях вместо неё `allowed` (0/1) |
| `auth_reason` | INT | Почему выдано (user consent, MDM, system set…) — опционально показываем |
| `indirect_object_identifier` | TEXT | Для Automation (`kTCCServiceAppleEvents`) — **целевое** приложение, которым управляют |
| `last_modified` | INT | Unix-время последнего изменения гранта |

### 3.2. Маппинг `auth_value`

| Значение | Смысл | Показываем в таблице? |
|---|---|---|
| `0` | Denied (явно запрещено) | По умолчанию нет; включается тумблером «Show denied» (см. §7.4) |
| `1` | Unknown / не задано | Нет |
| `2` | Allowed | **Да** |
| `3` | Limited (напр. ограниченный доступ к Фото) | **Да**, с пометкой «limited» |

Совместимость со старой схемой: если есть колонка `allowed` вместо `auth_value`, то `allowed=1` → трактуем как `2 (Allowed)`.

По умолчанию таблица показывает только **выданные** права (`auth_value ∈ {2,3}`).
Запрещённые (`0`) подгружаем в модель всегда, но скрываем, пока не включён тумблер «Show denied» — у запрещённого чипа другой стиль (приглушённый/перечёркнутый).

### 3.3. Нормализация клиента

- `client_type == 0` → `client` это bundle id → резолвим в путь/имя/иконку (см. §5).
- `client_type == 1` → `client` это путь к исполняемому файлу (CLI-утилиты, демоны). Для них:
  - имя = последний компонент пути (или `displayName`),
  - иконка = дефолтная (или иконка .app, если путь внутри бандла).

---

## 4. Справочник сервисов (kTCCService*)

Каждому сервису сопоставляем: человекочитаемое имя (RU/EN), SF Symbol для чипа, категорию и якорь диплинка в System Settings.

> Якорь диплинка проверяем на Tahoe при сборке. Базовый формат:
> `x-apple.systempreferences:com.apple.preference.security?<ANCHOR>`
> новый формат (Ventura+): `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?<ANCHOR>`.
> В коде держим оба и используем рабочий.

| service | Name (UI) | Категория | SF Symbol | Якорь (`<ANCHOR>`) |
|---|---|---|---|---|
| `kTCCServiceCamera` | Camera | media | `camera` | `Privacy_Camera` |
| `kTCCServiceMicrophone` | Microphone | media | `mic` | `Privacy_Microphone` |
| `kTCCServiceScreenCapture` | Screen Recording | system | `rectangle.dashed.badge.record` | `Privacy_ScreenCapture` |
| `kTCCServiceAccessibility` | Accessibility | control | `accessibility` | `Privacy_Accessibility` |
| `kTCCServiceSystemPolicyAllFiles` | Full Disk Access | files | `externaldrive` | `Privacy_AllFiles` |
| `kTCCServiceListenEvent` | Input Monitoring | control | `keyboard` | `Privacy_ListenEvent` |
| `kTCCServicePostEvent` | Send Input Events | control | `keyboard.badge.ellipsis` | `Privacy_Accessibility` |
| `kTCCServiceDeveloperTool` | Developer Tools | system | `hammer` | `Privacy_DevTools` |
| `kTCCServiceAppleEvents` | Automation (Apple Events) | control | `gearshape.2` | `Privacy_Automation` |
| `kTCCServiceAddressBook` | Contacts | personal | `person.crop.circle` | `Privacy_Contacts` |
| `kTCCServiceContactsFull` | Contacts (Full) | personal | `person.crop.circle` | `Privacy_Contacts` |
| `kTCCServiceContactsLimited` | Contacts (Limited) | personal | `person.crop.circle.badge.minus` | `Privacy_Contacts` |
| `kTCCServiceCalendar` | Calendar | personal | `calendar` | `Privacy_Calendars` |
| `kTCCServiceReminders` | Reminders | personal | `checklist` | `Privacy_Reminders` |
| `kTCCServicePhotos` | Photos | personal | `photo` | `Privacy_Photos` |
| `kTCCServicePhotosAdd` | Photos (Add Only) | personal | `photo.badge.plus` | `Privacy_Photos` |
| `kTCCServiceMediaLibrary` | Media & Apple Music | media | `music.note` | `Privacy_Media` |
| `kTCCServiceMotion` | Motion & Fitness | personal | `figure.walk` | `Privacy_Motion` |
| `kTCCServiceLocation` | Location | personal | `location` | `Privacy_LocationServices` |
| `kTCCServiceSpeechRecognition` | Speech Recognition | media | `waveform` | `Privacy_SpeechRecognition` |
| `kTCCServiceBluetoothAlways` | Bluetooth | system | `dot.radiowaves.right` | `Privacy_Bluetooth` |
| `kTCCServiceWillow` | Home (HomeKit) | personal | `house` | `Privacy_HomeKit` |
| `kTCCServiceFocusStatus` | Focus Status | personal | `moon` | `Privacy_FocusStatus` |
| `kTCCServiceSystemPolicyDesktopFolder` | Desktop Folder | files | `menubar.dock.rectangle` | `Privacy_DesktopFolder` |
| `kTCCServiceSystemPolicyDocumentsFolder` | Documents Folder | files | `doc` | `Privacy_DocumentsFolder` |
| `kTCCServiceSystemPolicyDownloadsFolder` | Downloads Folder | files | `arrow.down.circle` | `Privacy_DownloadsFolder` |
| `kTCCServiceSystemPolicyNetworkVolumes` | Network Volumes | files | `network` | `Privacy_NetworkVolumes` |
| `kTCCServiceSystemPolicyRemovableVolumes` | Removable Volumes | files | `externaldrive.badge.minus` | `Privacy_RemovableVolumes` |

Для неизвестного `service` (не в справочнике): имя = очищенная строка (убрать префикс `kTCCService`), SF Symbol `lock`, категория `other`, диплинк → корень Privacy.

### 4.1. Категории (для группировки фильтра и цвета чипа)

`media` (камера/микрофон/медиа), `personal` (контакты/календарь/фото/гео…), `files` (диск/папки/тома), `control` (accessibility/automation/ввод), `system` (запись экрана/bluetooth/devtools), `other`.

---

## 5. Резолв приложения (bundle id / путь → имя + иконка)

Вход: `client` + `client_type`.

1. Если `client_type == 0` (bundle id):
   - путь: `NSWorkspace.shared.urlForApplication(withBundleIdentifier: client)`.
2. Если `client_type == 1` (путь):
   - путь = сам `client`.
3. **Имя**:
   - из `Bundle(url:).infoDictionary` → `CFBundleDisplayName` ?? `CFBundleName`,
   - иначе `FileManager.default.displayName(atPath:)`,
   - иначе сам bundle id / последний компонент пути.
4. **Иконка**:
   - `NSWorkspace.shared.icon(forFile: path)`,
   - если приложение не найдено — системная заглушка (`NSImage(named: NSImage.applicationIconName)` или SF Symbol `app.dashed`).
5. Кэшируем результат по `client`, чтобы не дёргать Workspace на каждую строку.

Приложение может быть удалено, но грант остаётся в БД → помечаем строку «приложение не найдено», иконка-заглушка, имя = bundle id.

---

## 6. Модель данных

```swift
enum TCCAuth { case allowed, limited, denied, unknown }

struct PermissionGrant: Identifiable {
    let id: String              // client + service
    let service: String         // raw kTCCService*
    let serviceInfo: ServiceInfo // имя/символ/категория/диплинк (из §4)
    let auth: TCCAuth
    let indirectTarget: String? // для Automation — целевое приложение
    let lastModified: Date?
    let source: TCCSource       // .user / .system
}

struct AppEntry: Identifiable {
    let id: String              // client (bundle id или путь)
    let displayName: String
    let icon: NSImage
    let isPresent: Bool         // приложение найдено в системе
    var grants: [PermissionGrant]
}

struct ServiceInfo {
    let service: String
    let displayName: String
    let symbol: String
    let category: ServiceCategory
    let settingsAnchor: String
}
```

Группировка: все `PermissionGrant` группируются по `client` → один `AppEntry` со списком прав.

---

## 7. UI и поведение

### 7.1. Структура экрана

```
┌──────────────────────────────────────────────────┐
│ Toolbar: [↻ Refresh] [Search] [Sort▾] [Export▾]   │  ← Liquid Glass (системно)
├──────────────────────────────────────────────────┤
│ Filter bar: service toggle-chips                   │  ← Liquid Glass панель сверху
│  ☑Camera ☑Microphone ☐Photos ☐Full Disk … [Reset]│
│  mode: ( AND | OR )        [ ] Show denied         │
├──────────────────────────────────────────────────┤
│ [icon] AppName   [Camera][Microphone][Photos]      │
│ [icon] AppName   [Full Disk Access]                │  ← список
│ [icon] AppName   [Contacts][Calendar]…             │
└──────────────────────────────────────────────────┘
```

Все строки интерфейса — **на английском** (English-only, без локализации).

### 7.2. Liquid Glass

- Toolbar, фильтр-бар, всплывающие панели — стекло (toolbar получает его системно; фильтр-бар — `.glassEffect()` / `GlassEffectContainer` для группы чипов).
- **Контент таблицы — без стекла** (glass-on-glass антипаттерн): обычные системные материалы/фон.
- Кнопки в фильтре/тулбаре — `.buttonStyle(.glass)` где уместно.

### 7.3. Список приложений

- `List` (а не `Table`), т.к. правый столбец — flow-layout с переносом чипов. Кастомная строка: иконка + имя слева, flow-контейнер чипов справа.
- Flow-layout чипов реализуем кастомным `Layout` (перенос на новую строку при нехватке ширины).
- Чип = кнопка. Тап → `NSWorkspace.shared.open(url)` с диплинком сервиса. Для `auth == .limited` — визуальная пометка.

### 7.4. Фильтр

- Состояние: `Set<String>` выбранных сервисов + режим `AND`/`OR` + флаг `showDenied`.
- Пусто → показываем все приложения с любыми выданными правами.
- `OR`: приложение видно, если есть **хоть одно** из выбранных прав.
- `AND`: приложение видно, если есть **все** выбранные права.
- **«Show denied»** (тумблер): когда выключен — в строках и в подсчёте участвуют только `allowed/limited`; когда включён — показываем и `denied`-чипы (приглушённый стиль). Фильтр по сервисам учитывает denied только при включённом тумблере.
- Поиск по имени приложения — дополнительный текстовый фильтр (AND к остальному).
- Чипы фильтра сгруппированы по категориям (§4.1) с подзаголовками.

### 7.5. Сортировка

По имени (A-Z) по умолчанию; опции: по числу прав, по дате последнего изменения.

### 7.6. Обновление

Кнопка «Refresh» перечитывает обе БД. Опционально — авто-рефреш при возврате фокуса окну.

### 7.7. Экспорт

Меню «Export» в тулбаре → сохранение **текущего отфильтрованного** списка через `NSSavePanel`:

- **CSV** — плоские строки `app_name, bundle_id, service, service_name, auth, source, last_modified` (одна строка на грант).
- **JSON** — массив объектов `AppEntry` с вложенным массивом `grants` (полная структура §6).

Экспортируем то, что сейчас видно (с учётом фильтра/поиска/`showDenied`). Имя файла по умолчанию: `permissions-audit-YYYY-MM-DD.{csv,json}`.

---

## 8. Full Disk Access (критично)

- Приложению **самому** (его .app) нужен Full Disk Access, иначе чтение `TCC.db` падает.
- **Проверка наличия FDA при старте**: пробуем открыть `~/Library/Application Support/com.apple.TCC/TCC.db` на чтение.
  - Успех → читаем данные.
  - Ошибка (`EPERM` / `authorization denied`) → показываем экран-онбординг: объяснение + кнопка «Открыть настройки FDA» (диплинк `…?Privacy_AllFiles`) + кнопка «Повторить».
- FDA привязан к подписи .app (designated requirement) + bundle id. Со стабильным сертификатом Apple Development грант переживает пересборки; с ad-hoc — может слетать (учесть в dev-инструкции).

---

## 9. Дистрибуция и ограничения

- **Non-sandboxed** (sandbox несовместим с чтением чужого `TCC.db`) → **не App Store**.
- Распространение: Developer ID + нотаризация.
- `Info.plist`: `LSMinimumSystemVersion` = 26.0; usage-описания приватности не требуются (мы сами эти права не запрашиваем, только читаем БД).
- Язык интерфейса: **English-only**, без локализации (один набор строк, можно прямо в коде / один String Catalog с `en`).
- Только чтение TCC.db. Отзыв прав мы **не** делаем программно (это требует ещё больших привилегий и хрупко) — отправляем пользователя в System Settings диплинком.

---

## 10. Поток данных (сводка)

```
старт
  └─ проверка FDA ── нет ──> онбординг (дать FDA) ──┐
        │ да                                         │
        ▼                                            │
  чтение user TCC.db + system TCC.db <───────────────┘ (после «Повторить»)
        ▼
  парсинг access (PRAGMA → SELECT) → [PermissionGrant]
        ▼
  фильтр auth_value ∈ {allowed, limited}
        ▼
  группировка по client → [AppEntry] (резолв имени+иконки, кэш)
        ▼
  применение фильтра (сервисы AND/OR + поиск) + сортировка
        ▼
  рендер: List(AppEntry) → строка(иконка, имя, flow-чипы)
        ▼
  тап по чипу → open(диплинк System Settings)
```

---

## 11. Решения (зафиксировано)

| # | Вопрос | Решение |
|---|---|---|
| 1 | Язык интерфейса | **English-only**, без локализации |
| 2 | Какие базы читаем | **Обе** — user + system TCC.db |
| 3 | Показ запрещённых прав (`auth_value=0`) | **Да**, отдельным тумблером «Show denied» (§7.4); по умолчанию скрыты |
| 4 | Экспорт списка | **Да** — CSV и JSON, текущий отфильтрованный список (§7.7) |
| 5 | Группировка чипов фильтра | По категориям §4.1 с подзаголовками |

### Осталось уточнить (не блокирует старт кода)

- Показывать ли `last_modified` / `auth_reason` в строке или в поповере по чипу? (предлагаю: в поповере)
- Авто-рефреш при возврате фокуса окну — нужен ли (предлагаю: да, лёгкий).
