# 08 — Views (интерфейс, SwiftUI)

Папка `PermissionsAuditor/Views/`. SwiftUI-компоненты — описывают «как выглядит». Они читают
`PermissionsStore` и зовут его методы; собственной бизнес-логики почти не содержат.

Немного про SwiftUI:
- View — это `struct ... : View` с вычисляемым `var body`.
- `@State` — собственное состояние View; `@Bindable`/`$` — двусторонняя привязка к полям `@Observable`.
- Модификаторы (`.padding()`, `.help()`, `.popover()`) навешиваются цепочкой и возвращают новый View.
- **Liquid Glass** — нативный стиль macOS 26: «стекло» в chrome (тулбар, сайдбар получают его сами),
  кнопки `.buttonStyle(.glass)/.glassProminent`. В контенте стекло не используем (антипаттерн).

## App/PermissionsAuditorApp.swift
[файл](../../PermissionsAuditor/App/PermissionsAuditorApp.swift)

Точка входа `@main`. Создаёт окно `WindowGroup { ContentView() }` с минимальным размером.

## ContentView.swift
[файл](../../PermissionsAuditor/Views/ContentView.swift)

Корневой экран. Держит `@State private var store = PermissionsStore()`.

- Если **нет FDA** → показывает `OnboardingView`; иначе → `mainView`.
- `mainView` — это `NavigationSplitView`:
  - **слева** `FilterSidebar` (сворачиваемый сайдбар-фильтр);
  - **справа** `content` + тулбар + поиск (`.searchable`).
- `content` (три ветки):
  1. есть результаты → `List` из `AppRow`;
  2. пусто и идёт первая загрузка → пустая область + нижняя плашка «Loading…»;
  3. пусто и загрузка завершена → `ContentUnavailableView` («No Granted Permissions» / «No Matches»).
- `statusBar` (внизу) — счётчик «N apps · M permissions»; при выделении строк — красная кнопка
  **Flush N** + **Clear**.
- `toolbarContent` — меню **Sort**, меню **Export** (CSV/JSON через `NSSavePanel`), кнопка **Refresh**.
- Два `.alert`:
  - подтверждение отзыва (`store.pendingReset`) — с текстом команд и кнопками Reset/Cancel;
  - результат (`store.resetReport`).
- Авто-refresh при возврате фокуса окну (`NSApplication.didBecomeActiveNotification`).

> Тонкость: в алерте действие передаётся через `presenting:` прямо в кнопку — иначе при закрытии
> алерт обнулил бы `pendingReset` раньше, чем выполнится `confirmReset` (была такая бага).

## OnboardingView.swift
[файл](../../PermissionsAuditor/Views/OnboardingView.swift)

Экран «нужен Full Disk Access»: иконка, объяснение, кнопки **Open Full Disk Access Settings**
(`FullDiskAccess.openSettings()`) и **Re-check** (повторная загрузка).

## FilterSidebar.swift
[файл](../../PermissionsAuditor/Views/FilterSidebar.swift)

Сайдбар-фильтр (`@Bindable var store`). Содержит:
- секция **Options**: выпадашки **Origin** (Any/Apple/Third-party) и **Presence** (Any/Found/Not found),
  сегмент **Match** (Any/All), сегмент **Denied** (Show/Hide);
- секции по категориям со строками-чекбоксами сервисов (только присутствующие в данных);
- внизу прижата заметная кнопка **Reset Filters** со счётчиком выбранных прав.

## AppRow.swift
[файл](../../PermissionsAuditor/Views/AppRow.swift)

Одна строка списка. Слева направо:
- **чекбокс** (если `revocable`) — выделение для Flush;
- **иконка** (`AppResolver.cachedIcon(for: app.iconClient)`);
- **имя** + кнопка **копировать идентификатор** (📄, на секунду превращается в ✓);
- бейдж **Apple** (если `origin == .apple`);
- бейдж **found/not found** — это **кнопка**, открывающая поповер `PresenceChecksView`;
- ниже — `FlowLayout` с чипами прав (`PermissionChip`).

`PresenceChecksView` (тут же в файле) — поповер со «светофором»: для каждого условия зелёный/красный
кружок + путь. Условие **Spotlight index** вычисляется лениво (`.task`) при открытии поповера.

## Chips.swift
[файл](../../PermissionsAuditor/Views/Chips.swift)

`PermissionChip` — чип одного права:
- основная часть (иконка + имя) — кнопка, открывает System Settings (`SettingsLink`);
- крестик ✕ — отзыв права (`onRevoke`), если приложение revocable;
- цвет по категории; `denied` рисуется перечёркнутым и приглушённым;
- `.help(...)` — тултип с источником/датой.

## FlowLayout.swift
[файл](../../PermissionsAuditor/Views/FlowLayout.swift)

Кастомный `Layout` (протокол SwiftUI): раскладывает чипы слева направо и **переносит на новую строку**,
когда не хватает ширины. Нужен, потому что стандартные стеки так не умеют.

Дальше: [Presence и Origin (глубоко) →](09-presence-origin.md)
