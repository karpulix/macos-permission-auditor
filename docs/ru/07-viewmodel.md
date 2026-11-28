# 07 — ViewModel: `PermissionsStore`

Файл: [`ViewModel/PermissionsStore.swift`](../../PermissionsAuditor/ViewModel/PermissionsStore.swift)

Это «мозг экрана» — единственный объект состояния. View его читают и зовут его методы.

```swift
@MainActor
@Observable
final class PermissionsStore { … }
```
- `@Observable` — SwiftUI следит за полями; меняется поле → перерисовываются Views.
- `@MainActor` — весь класс живёт на главном потоке (тяжёлое уводится в `Task.detached`).

## Состояние (свойства)

| Поле | Назначение |
|---|---|
| `apps: [AppEntry]` | загруженные приложения (после всего pipeline) |
| `isLoading` | идёт ли загрузка (для спиннера) |
| `fdaGranted` | есть ли Full Disk Access |
| `sourceErrors` | ошибки чтения per-source |
| `selectedApps: Set<String>` | какие строки отмечены чекбоксами (по `key`) |
| `pendingReset` | действие отзыва, ждущее подтверждения |
| `resetReport` | текст результата отзыва (для алерта) |

**Фильтры** (их меняет сайдбар): `selectedServices`, `filterMode` (Any/All), `searchText`,
`showDenied` (по умолчанию Show), `sortOrder`, `originFilter` (по умолчанию **Third-party**),
`presenceFilter`.

`init()` синхронно проверяет FDA — чтобы сразу показать правильный экран (без мигания онбордингом).

## `refresh()` — главный pipeline

Асинхронный метод, перезагружающий данные. Этапы (см. также [03](03-architecture.md)):

```swift
func refresh() async {
    isLoading = true; defer { isLoading = false }
    fdaGranted = FullDiskAccess.isGranted()
    guard fdaGranted else { apps = []; return }       // нет FDA → онбординг

    // фон: чтение БД и индекса существования
    let result = await Task.detached { TCCReader.readAll() }.value
    let index  = await Task.detached { ExistenceIndex.build() }.value

    // main, ФАЗА 1: имя/иконка/путь/быстрая presence для каждого client
    //   → AppResolver.resolve(...)

    // группировка по «канонy»: клиенты, резолвящиеся в одно приложение, сливаются
    //   canonicalKey(client) = путь к .app (если резолвится) иначе сам client

    // фон, ФАЗА 2: Origin + финальная presence
    //   → SignatureClassifier.classify(...)

    // main, ФАЗА 3: собрать AppEntry (схлопнуть права, посчитать чек-лист presence)
    apps = entries
}
```

Вспомогательные (private static):
- `orderedClients(...)` — все сырые client'ы группы (bundle id вперёд).
- `dedupeByService(...)` — оставить один грант на сервис, выбирая **самый разрешающий** статус
  (`allowed > limited > denied > unknown`). Именно поэтому у Chrome Beta Screen Recording показывается
  как выданный, а не перечёркнутый — см. [09](09-presence-origin.md#merge).
- `presenceChecks(...)` — собирает «светофор» (Installed app bundle / Executable on disk /
  Running process / launchd registration). Running определяется через `NSRunningApplication`. Spotlight
  считается лениво в самом поповере (чтобы не тормозить refresh).

## Производные данные (computed)

- `availableCategories` — какие сервисы реально есть в данных, сгруппированные по категориям (для
  фильтра). Зависит от `showDenied`. Фильтр показывает **только присутствующее**, не весь каталог.
- `filteredApps` — итоговый список после применения всех фильтров (services AND/OR, origin, presence,
  поиск) и сортировки. У каждой строки `grants` уже обрезаны под `showDenied`.
- `activeFilterCount` — число выбранных прав (для бейджа на кнопке Reset).

## Действия отзыва

- `isRevocable(app)` — можно ли отозвать (есть bundle-id клиент или приложение резолвится).
- `toggleSelection(key)`, `clearSelection()` — чекбоксы.
- `requestFlushSelected()` / `requestRevoke(grant, from:)` — ставят `pendingReset` (ждём подтверждения).
- `confirmReset(action)` — выполняет `tccutil` по **всем** client'ам группы (в фоне), формирует
  `resetReport` и зовёт `refresh()`. Подробно — [10](10-revocation.md).
- `resetFilters()` — сбрасывает **только** выбранные права (опции Origin/Presence/Match/Denied не трогает).

## `PendingReset` (вложенный enum)

Описывает ожидающее действие: `.flush([AppEntry])` или `.service(app, grant)`. Содержит `title` и
`message` — текст алерта с **точными командами** `tccutil`, которые будут выполнены (для прозрачности;
для сирот добавляется пояснение про stub-трюк).

Дальше: [Views →](08-views.md)
