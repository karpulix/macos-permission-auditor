# 09 — Presence и Origin: как мы решаем «found» и «Apple»

Две самые хитрые части. Здесь — почему сделано именно так.

## Principle: присутствие доказуемо, отсутствие — нет

В macOS **нет единого реестра** «bundle id → файл». Поэтому мы не можем строго доказать, что чего-то
нет. Мы можем лишь проверить набор сигналов: если хоть один говорит «есть» — значит есть. Если все
молчат — это «не удалось подтвердить» (показываем как `not found`), а не «гарантированно удалено».

## Presence: набор сигналов

Приложение считается **found**, если сработал хотя бы один сигнал:

| Сигнал | Где проверяется | Что значит |
|---|---|---|
| **Installed app bundle** | `AppResolver` (LaunchServices / поиск по имени) | есть `.app` на диске |
| **Executable on disk** | `ExistenceIndex` / `presenceChecks` | реальный бинарь существует |
| **Running process** | `NSRunningApplication` + `ps` | сейчас запущен |
| **launchd item** | `ExistenceIndex` | демон/агент, чей **Program-бинарь существует** |
| **Spotlight index** | `Spotlight` (`mdfind`) | Spotlight знает бандл (ловит `.appex`/XPC) |

### Почему «launchd registration» сам по себе не делает found

Бывает «зомби»: приложение удалили, а его LaunchAgent остался. `launchctl` покажет его со статусом
`78` (бинарь не запускается). Раньше мы считали такое `found` — и это вводило в заблуждение.

Теперь правило строгое: launchd-сигнал засчитывается, **только если Program-бинарь реально на диске**
(`ExistenceIndex.contains` → `evidence`). У зомби бинаря нет → `not found`. При этом сам факт
регистрации мы всё равно показываем в чек-листе (строка «launchd registration» будет 🟢), чтобы было
видно: «запись есть, но бинарь удалён» — это и есть мусор-сирота.

### Чек-лист в поповере (светофор)

Клик по бейджу `found/not found` открывает `PresenceChecksView` — список условий с 🟢/🔴 и путями.
Пример для запущенного Google Chrome:
```
🟢 Installed app bundle   /Applications/Google Chrome.app
🟢 Executable on disk     …/Contents/MacOS/Google Chrome
🟢 Running process        …/Contents/MacOS/Google Chrome
🔴 launchd registration   (Chrome — не launchd-сервис, это нормально)
🟢 Spotlight index        /Applications/Google Chrome.app
```
Для зомби (AltTab после удаления):
```
🔴 Installed app bundle
🔴 Executable on disk
🔴 Running process
🟢 launchd registration   Program: /Applications/AltTab.app/...  (бинаря уже нет)
🔴 Spotlight index
```

### Тонкость: имя процесса ≠ id

`NSRunningApplication.runningApplications(withBundleIdentifier:)` — авторитетный способ проверить, что
приложение запущено, даже когда исполняемый файл называется не как id (у Chrome бинарь «Google Chrome»,
а id `com.google.Chrome`). Раньше мы матчили по последнему компоненту id и промахивались.

## <a name="origin"></a>Origin: Apple vs сторонний — по подписи, не по имени

Bundle id — это просто строка, ей нельзя доверять (рандомный id ≠ малварь, `com.apple.*` ≠ Apple).
**Надёжный признак — code signature.**

Логика (`CodeSignature.classify`):

1. `anchor apple` (без `generic`) → **Apple** — OS/платформенные компоненты (демоны, Safari…).
2. леаф-сертификат `Apple Mac OS Application Signing` → **Apple** — первопартийные приложения Apple из
   App Store (Logic Pro, Xcode, Keynote). У них **нет единого Team ID** (у Logic Pro и Xcode он разный),
   поэтому ловим именно по леафу.
3. `anchor apple generic` → **Third-party** — Developer ID / App Store сторонних, с их **Team ID**.
4. иначе → **unknown**.

Два источника подписи:
- **`csreq`** — слепок из самой TCC-записи. Работает даже для **сирот** (бинаря уже нет).
- **живая подпись** реального бинаря на диске — точнее, и ловит первопартийные App Store приложения.

`SignatureClassifier` берёт живую подпись, если бинарь найден, иначе — `csreq`.

## <a name="merge"></a>Объединение дублей (merge)

Одно приложение может быть записано в TCC под **несколькими client'ами**. Реальный пример — Chrome Beta:
- `com.google.Chrome.beta` — Screen Recording **allowed**;
- `Google Chrome Beta.app.bundle` — Screen Recording **denied** (старая мёртвая запись).

Если показывать как есть — две строки и противоречие. Поэтому:
- **группируем по канону**: client'ы, резолвящиеся в одно `.app` (один путь), сливаются в одну `AppEntry`
  (`canonicalKey` = путь к приложению);
- **схлопываем права по сервису**, оставляя самый разрешающий статус (`dedupeByService`). Поэтому Screen
  Recording покажется как выданный (реальность), а не перечёркнутый;
- при отзыве сбрасываем **все** нижележащие client'ы (поле `clients`).

Дальше: [Отзыв прав →](10-revocation.md)
