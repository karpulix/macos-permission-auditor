# 04 — Концепции macOS: TCC, FDA, SIP, launchd, подпись

Без этих понятий код будет непонятен. Здесь — простыми словами.

## TCC (Transparency, Consent, and Control)

Это подсистема macOS, которая хранит решения пользователя «можно ли приложению X получить доступ к Y»
(камера, микрофон, контакты, экран, диск, геолокация…). Когда видишь системный диалог «App хочет
доступ к камере» — это TCC.

Решения лежат в SQLite-базах **`TCC.db`**, в таблице **`access`**. Баз две:

| База | Путь | Что хранит |
|---|---|---|
| Пользовательская | `~/Library/Application Support/com.apple.TCC/TCC.db` | Камера, Микрофон, Контакты, Календарь, Фото, Геолокация, Automation… |
| Системная | `/Library/Application Support/com.apple.TCC/TCC.db` | Full Disk Access, Accessibility, Screen Recording, Input Monitoring… |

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

Мы читаем **обе** и объединяем.

### Колонки `access`, которые нам важны

| Колонка | Смысл |
|---|---|
| `service` | какое право, напр. `kTCCServiceCamera` (см. ниже про коднеймы) |
| `client` | кто получил доступ: обычно **bundle id** (`com.apple.Safari`), иногда путь или имя |
| `client_type` | `0` = bundle id, `1` = абсолютный путь |
| `auth_value` | статус: `0` denied, `2` allowed, `3` limited, `1` unknown |
| `csreq` | бинарный «слепок» требований к подписи клиента (кем он должен быть подписан) |
| `last_modified` | когда изменено |

> Схема между версиями macOS меняется, поэтому код не хардкодит колонки, а сначала спрашивает у базы,
> какие колонки есть (`PRAGMA table_info`). См. [`TCCReader`](06-services.md#tccreader).

### Коднеймы сервисов

Имена сервисов иногда «кодовые», не очевидные:

| `kTCCService…` | На самом деле |
|---|---|
| `Liverpool` | **Location** (геолокация) |
| `Ubiquity` | iCloud |
| `Willow` | Home (HomeKit) |
| `ShareKit` | Sharing |
| `SystemPolicyAllFiles` | Full Disk Access |
| `AppleEvents` | Automation |
| `ListenEvent` | Input Monitoring |

Мы переводим их в человекочитаемые имена в [`ServiceCatalog`](05-models.md#servicecatalog).

## FDA (Full Disk Access)

Чтобы прочитать **чужой** `TCC.db`, приложению нужен **Full Disk Access** — особое разрешение
(тоже из TCC, сервис `kTCCServiceSystemPolicyAllFiles`). Без него файл просто не открывается
(`Operation not permitted`).

Важно: FDA привязан к **подписи** приложения, а не к пути. Поэтому со стабильным сертификатом грант
переживает пересборки. Проверяем наличие FDA в [`FullDiskAccess`](06-services.md#fulldiskaccess).

## SIP (System Integrity Protection)

Защита целостности системы. Для нас главное следствие: **в `TCC.db` нельзя писать напрямую**, даже с
FDA. Менять разрешения может только системный демон `tccd`. Поэтому:

- **читаем** TCC через SQLite (с FDA) — можно;
- **отзываем** права только через `tccutil` (который ходит в `tccd`) — нельзя через SQL.

См. [10 — Отзыв прав](10-revocation.md).

## launchd, демоны и агенты

`launchd` — система запуска фоновых процессов в macOS. Фоновые программы описываются `.plist`-файлами:

- `LaunchDaemons` — системные демоны (от root);
- `LaunchAgents` — агенты пользователя (при логине).

Папки: `/System/Library/LaunchDaemons`, `/System/Library/LaunchAgents`, `/Library/...`,
`~/Library/LaunchAgents`. У записи есть `Label` (≈ идентификатор) и `Program`/`ProgramArguments`
(путь к исполняемому файлу).

Мы используем launchd как **сигнал существования** компонента: если у приложения есть launchd-запись с
живым бинарём — оно «есть». Этим занимается [`ExistenceIndex`](06-services.md#existenceindex).

> Тонкость: бывает «зомби» — приложение удалили, а его LaunchAgent остался. `launchctl list` покажет его
> со статусом `78` (бинарь не запускается). Такое мы НЕ считаем «found». См. [09](09-presence-origin.md).

## Подпись кода (code signing) и Team ID

Каждое нормальное приложение **подписано**. Подпись говорит, кто разработчик:

- **Apple OS-компоненты**: подписаны цепочкой `Software Signing → Apple Root CA`, без Team ID.
  Удовлетворяют требованию `anchor apple`.
- **Сторонние** (Developer ID / App Store): подписаны сертификатом разработчика с его **Team ID**
  (напр. `5HD2ARTBFS`). Удовлетворяют `anchor apple generic`, но НЕ `anchor apple`.
- **Первопартийные приложения Apple из App Store** (Logic Pro, Xcode): особый леаф-сертификат
  `Apple Mac OS Application Signing`.

Этот признак — основа определения **Origin** (`Apple` vs сторонний). См.
[`CodeSignature`](06-services.md#codesignature) и [09](09-presence-origin.md).

## bundle id

Идентификатор приложения в обратной нотации: `com.google.Chrome`, `com.apple.Safari`. В TCC поле
`client` обычно равно bundle id. По нему можно найти установленное приложение
(`NSWorkspace.urlForApplication(withBundleIdentifier:)`).

> Рандомный bundle id из согласных (`com.fpfxtknjju.wbgcdolfev`) — частый признак мусора/PUP, но иногда
> и легальные приложения так делают. Решает не имя, а **подпись**.

Дальше: [Models →](05-models.md)
