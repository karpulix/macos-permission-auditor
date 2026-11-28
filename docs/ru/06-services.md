# 06 — Services (вся логика)

Папка `PermissionsAuditor/Services/`. Здесь «как добыть и обработать данные»: чтение БД, работа с
файловой системой, подпроцессы, проверка подписи, отзыв прав. UI тут нет.

Оглавление: [SQLite](#sqlite) · [TCCReader](#tccreader) · [AppResolver](#appresolver) ·
[ExistenceIndex](#existenceindex) · [CodeSignature](#codesignature) · [SignatureClassifier](#signatureclassifier) ·
[Spotlight](#spotlight) · [Shell](#shell) · [FullDiskAccess](#fulldiskaccess) ·
[SettingsLink](#settingslink) · [TCCReset](#tccreset) · [Exporter](#exporter)

---

## SQLite
[`Services/SQLite.swift`](../../PermissionsAuditor/Services/SQLite.swift)

Тонкая обёртка над C-библиотекой `libsqlite3` (она линкуется в `project.yml`). Зачем своя: чтобы не
тянуть стороннюю зависимость ради пары запросов.

- `SQLiteDB(readOnlyPath:)` — открывает базу **только на чтение**.
- `db.columns(of: "access")` — список колонок таблицы (через `PRAGMA table_info`). Нужно, т.к. схема
  плавает между версиями macOS.
- `db.prepare(sql)` → `SQLiteStatement` — подготовленный запрос.
- `SQLiteStatement`: `step()` (следующая строка), `text/int/blob(колонка)` с проверкой на NULL.

## TCCReader
[`Services/TCCReader.swift`](../../PermissionsAuditor/Services/TCCReader.swift)

Читает обе `TCC.db` и отдаёт массив `PermissionGrant`.

- `readAll()` → `TCCReadResult { grants, errors }`. Ошибки (например, нет FDA) пишутся per-source,
  а не роняют всё.
- `read(path:source:)`:
  1. **Копирует** `TCC.db` (+ `-wal`, `-shm`) во временную папку. Зачем: живой файл может быть залочен
     и иметь незакоммиченный WAL; копия безопаснее. (Именно копирование падает с EPERM, если нет FDA.)
  2. Открывает копию read-only.
  3. Узнаёт доступные колонки и формирует `SELECT` только из существующих (`service, client,
     client_type, auth_value/allowed, auth_reason, indirect_object_identifier, last_modified, csreq`).
  4. Бежит по строкам и собирает `PermissionGrant`.

## AppResolver
[`Services/AppResolver.swift`](../../PermissionsAuditor/Services/AppResolver.swift)

`@MainActor`-синглтон (NSWorkspace требует главный поток). Превращает `client` в имя + иконку + путь +
быструю presence. Кэширует результаты (`clearCache()` в начале каждого refresh).

- `resolve(client:clientType:index:)` → `ResolvedApp { displayName, isApp, icon, presence, path }`.
  - bundle id → `NSWorkspace.urlForApplication(...)`; путь → проверка существования;
  - **fallback** `locateAppByName` — для клиентов вида `<Имя>.app` / `<Имя>.app.bundle` (так бывает у
    Screen Recording) ищет приложение по имени в `/Applications`, `~/Applications`, `/System/Applications`;
  - presence (быстрая) = это app, или путь существует, или `index.contains(client)`;
  - иконка: реальная иконка приложения → иконка-шестерёнка (демон) → «?» (не найдено).
- `cachedIcon(for:)`, `cachedName(for:)` — достать из кэша (для строк списка).
- `finalizeIcon(client:presence:)` — после фоновой классификации поправить иконку, если presence изменилась.

## ExistenceIndex
[`Services/ExistenceIndex.swift`](../../PermissionsAuditor/Services/ExistenceIndex.swift)

Снимок «реестров существования» macOS, строится один раз за refresh **в фоне**. Отвечает на вопрос
«существует ли компонент», не завязываясь на то, запущен ли он сейчас.

Собирает:
- `launchdLabels` — из `launchctl list` + Label'ы из плистов;
- `launchdPlistStems` — имена `.plist` в Launch*-папках;
- `runningProcessPaths` — basename→путь запущенных процессов (`ps -axo comm=`);
- `executablePaths` / `normalizedExecutablePaths` — label/id → путь к бинарю (из `Program`/`ProgramArguments`).

Ключевые методы:
- `contains(client)` — **present только если есть живой бинарь**: запущенный процесс ИЛИ launchd-Program,
  который реально существует на диске. «Зомби» (бинарь удалён) НЕ считается present.
- `evidence(for:)` — человекочитаемое доказательство («running process: …» / «launchd item: …»).
- `isRegistered(client)` — есть ли launchd-запись вообще (даже если бинарь удалён) — для чек-листа.
- `normalize(_:)` — приводит id к виду «только буквы/цифры, lowercase», чтобы связать
  `com.apple.callhistory.sync-helper` ↔ `com.apple.CallHistorySyncHelper`.

## CodeSignature
[`Services/CodeSignature.swift`](../../PermissionsAuditor/Services/CodeSignature.swift)

Определяет **Origin** (`apple` / `thirdParty` / `unknown`) по подписи кода (Security framework).

- `classify(csreq:)` — декодирует слепок `csreq` из TCC в строку требования и смотрит:
  `anchor apple` (без generic) → Apple; `anchor apple generic` → сторонний (+ вытаскивает Team ID).
  Работает даже если приложения уже нет на диске.
- `classify(binaryPath:)` — «живая» проверка реального бинаря: `anchor apple` → Apple;
  леаф `Apple Mac OS Application Signing` → Apple (первопартийное из App Store, напр. Logic Pro/Xcode);
  иначе `anchor apple generic` → сторонний (+ Team ID).

Подробно про логику — [09](09-presence-origin.md#origin).

## SignatureClassifier
[`Services/SignatureClassifier.swift`](../../PermissionsAuditor/Services/SignatureClassifier.swift)

Фоновый «склейщик»: для каждого приложения решает **Origin + финальную presence**, не трогая AppKit
(поэтому может работать вне главного потока).

`classify([Input]) -> [key: Output]`:
- если быстрых сигналов не хватило — пробует **Spotlight** (`mdfind` по bundle id) как последний сигнал
  presence (ловит on-demand `.appex`/XPC);
- Origin: сначала живая подпись найденного бинаря, иначе — `csreq` (для сирот без бинаря).

## Spotlight
[`Services/Spotlight.swift`](../../PermissionsAuditor/Services/Spotlight.swift)

`path(forBundleID:)` — спрашивает Spotlight через `mdfind "kMDItemCFBundleIdentifier == '…'"`,
возвращает путь к бандлу или nil.

## Shell
[`Services/Shell.swift`](../../PermissionsAuditor/Services/Shell.swift)

Запуск внешних утилит как подпроцессов. `run(...)` (только stdout) и `runResult(...)` (код возврата +
stdout/stderr). Используется для `launchctl`, `ps`, `mdfind`, `tccutil`, `lsregister`.

## FullDiskAccess
[`Services/FullDiskAccess.swift`](../../PermissionsAuditor/Services/FullDiskAccess.swift)

- `isGranted()` — пытается реально прочитать байты из пользовательской `TCC.db`. Получилось → FDA есть.
- `openSettings()` — открывает раздел Full Disk Access в System Settings (диплинк).

## SettingsLink
[`Services/SettingsLink.swift`](../../PermissionsAuditor/Services/SettingsLink.swift)

`open(for: ServiceInfo)` — открывает нужный раздел **System Settings → Privacy** по диплинку
`x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?<anchor>`. Это то, что
происходит при клике на чип права.

## TCCReset
[`Services/TCCReset.swift`](../../PermissionsAuditor/Services/TCCReset.swift)

Отзыв (сброс) прав через `tccutil`. Прямой SQL невозможен (SIP). Подробно — [10](10-revocation.md).

- `resetAll(bundleID:)` → `tccutil reset All <id>`.
- `reset(service:bundleID:)` → `tccutil reset <Service> <id>` (имя без префикса `kTCCService`).
- если `tccutil` отвергает неизвестный id (сирота) — **stub-трюк**: временно создаётся пустышка-`.app`
  с этим bundle id в `~/Applications`, регистрируется в LaunchServices (`lsregister`), затем reset,
  потом пустышка удаляется (через `defer`, гарантированно).

## Exporter
[`Services/Exporter.swift`](../../PermissionsAuditor/Services/Exporter.swift)

Экспорт текущего (отфильтрованного) списка:
- `csv(...)` — по строке на каждый грант (`app_name, clients, client_type, origin, team_id, presence,
  service, …`);
- `json(...)` — массив приложений с вложенными грантами;
- `defaultFileName(ext:)` — имя файла вида `permissions-audit-YYYY-MM-DD.csv`.

Дальше: [ViewModel →](07-viewmodel.md)
