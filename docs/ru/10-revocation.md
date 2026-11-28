# 10 — Отзыв прав (revocation) и чистка мусора

## Почему только `tccutil`, а не SQL

Прочитать `TCC.db` можно (с FDA). **Записать — нельзя**: файл защищён SIP, менять его может только
системный демон `tccd`. Единственный поддерживаемый способ отзыва — утилита **`tccutil`** (она ходит
в `tccd`).

`tccutil reset` не «запрещает навсегда», а **забывает** решение (и `allow`, и `deny` одинаково). После
этого приложение при следующем обращении снова спросит разрешение.

```
tccutil reset All <bundle-id>        # забыть все права приложения
tccutil reset <Service> <bundle-id>  # забыть одно право; Service — имя без префикса kTCCService
```
Имя сервиса берётся сырое: `Camera`, `Microphone`, `SystemPolicyAllFiles`, `Liverpool` (Location).

## Два уровня в UI

- **Уровень 1 — Flush приложения.** Чекбоксы у revocable-строк → красная кнопка **Flush N** внизу →
  подтверждение → `tccutil reset All` по всем client'ам выбранных приложений.
- **Уровень 2 — одно право.** Крестик ✕ на чипе → подтверждение → `tccutil reset <Service>` по всем
  client'ам приложения. Работает одинаково для allowed и denied.

Поток в коде (см. [07](07-viewmodel.md)):
```
клик → store.requestFlush.../requestRevoke(...) → pendingReset
     → ContentView .alert с ТОЧНЫМИ командами → пользователь жмёт Reset
     → store.confirmReset(action) → TCCReset.* в фоне → resetReport → refresh()
```
Подтверждение обязательно: отзыв — необратимое действие (право придётся выдавать заново).

## Stub-трюк: чистка осиротевших прав

Проблема: `tccutil` **проверяет bundle id** и отвергает неизвестный (`-10814`). Значит у **удалённого**
приложения право так просто не сбросить — а это самый частый мусор.

Решение (в [`TCCReset.withStubBundle`](../../PermissionsAuditor/Services/TCCReset.swift)):
1. создать временную **пустышку-`.app`** с нужным bundle id в `~/Applications`;
2. зарегистрировать её в LaunchServices (`lsregister -f`) — теперь `tccutil` видит id;
3. выполнить `tccutil reset …` — `tccd` удаляет строки с этим `client`;
4. снять регистрацию и удалить пустышку (`lsregister -u` + `rm`) — **гарантированно через `defer`**.

`TCCReset.resetAll/reset` сначала пробуют напрямую; при ошибке «No such bundle identifier» делают
stub-трюк автоматически. В диалоге подтверждения для сирот честно показывается, что будут созданы и
удалены пустышка + вызваны `lsregister`.

## Чистка файлового мусора (вручную)

Сам TCC-грант — это одна ниточка. У удалённого приложения часто остаётся ещё **файловый хвост**:
LaunchAgent (автозапуск), Preferences, Application Support, HTTPStorages, Caches. Приложение их **не**
трогает автоматически (это вне TCC), но мы чистили их командами, например:

```sh
id="com.example.gone"
launchctl bootout gui/$(id -u)/$id 2>/dev/null          # выгрузить автозапуск
find ~/Library -maxdepth 5 -iname "*$id*" -print -exec rm -rf {} +   # удалить все следы по bundle id
```

> Признак «зомби»: в `launchctl list` запись со статусом `78` (бинарь не запускается) — приложение
> удалено, а LaunchAgent остался. См. [09](09-presence-origin.md).

## Что НЕЛЬЗЯ сделать

- Удалить осиротевший грant у **path-клиента** (не bundle id) — `tccutil` принимает только bundle id.
- Точечно удалить запись через прямой `DELETE` в SQL — заблокировано SIP.
- Гарантированно «навсегда запретить» — `reset` именно забывает решение, не блокирует.

Дальше: [Глоссарий →](11-glossary.md)
