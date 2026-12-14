# 02 — Как собрать и запустить

## Что нужно

- **macOS 26 (Tahoe)** — из-за Liquid Glass и API уровня системы. На macOS 27 приложение собирается и
  запускается, но показывает только экран «не поддерживается»: пользовательский TCC.db там не прочитать
  (см. [понятия TCC](04-tcc-concepts.md)).
- **Xcode 26** (даёт компилятор Swift и SDK).
- **XcodeGen** — генератор `.xcodeproj` из текстового `project.yml`:
  ```sh
  brew install xcodegen
  ```
- Сертификат подписи **Apple Development** (обычно появляется, когда залогинишься в Xcode под Apple ID).

## Почему нет `.xcodeproj` в репозитории

Файл `PermissionsAuditor.xcodeproj` — **генерируемый**. Мы описываем проект в человекочитаемом
[`project.yml`](../../project.yml), а XcodeGen собирает из него `.xcodeproj`. Это удобно: не нужно
коммитить огромный нечитаемый pbxproj, а конфликты в git исчезают.

> Любое изменение состава файлов (добавил/удалил `.swift`) → нужно заново выполнить `xcodegen generate`,
> чтобы проект «увидел» новые файлы.

## Сборка из терминала

```sh
cd permissions

# 1) сгенерировать .xcodeproj из project.yml
xcodegen generate --spec project.yml

# 2) собрать
xcodebuild -project PermissionsAuditor.xcodeproj \
           -target PermissionsAuditor \
           -configuration Debug \
           -destination 'generic/platform=macOS' \
           build
```

Готовый `.app` появится в `build/Debug/PermissionsAuditor.app`.

Запустить:
```sh
open build/Debug/PermissionsAuditor.app
```

## Сборка через Xcode

Открой `PermissionsAuditor.xcodeproj` (после `xcodegen generate`) и нажми ▶︎ (**⌘R**).

## Важно про подпись (signing)

В `project.yml` подпись настроена **вручную** и «пришпилена» к конкретному сертификату по SHA-1:

```yaml
CODE_SIGN_STYLE: Manual
CODE_SIGN_IDENTITY: "<SHA-1 вашего сертификата>"
DEVELOPMENT_TEAM: "<TEAM_ID>"
```

Почему так:
- Автоматическая подпись на этой системе искала несуществующий сертификат «Mac Development» и падала.
- Пиннинг по SHA-1 убирает неоднозначность.
- **На другой машине это не соберётся** — там будет другой сертификат. Нужно подставить свой
  (узнать: `security find-identity -v -p codesigning`) или переключить на `CODE_SIGN_STYLE: Automatic`.

Зачем вообще стабильная подпись: **Full Disk Access привязывается к подписи приложения** (его «designated
requirement»). Со стабильным сертификатом грант FDA **переживает пересборки** — выдал один раз, и при
каждом новом `xcodebuild` доступ сохраняется.

## Первый запуск: выдать Full Disk Access

Приложению нужен доступ к защищённым системным базам (см. [04](04-tcc-concepts.md)). При первом старте
оно покажет экран-онбординг:

1. Нажми **«Open Full Disk Access Settings»** (откроется System Settings).
2. Включи тумблер у **Permissions Auditor** в списке Full Disk Access.
3. Вернись в приложение и нажми **«Re-check»**.

После этого таблица заполнится данными.

## Установить как «нормальное» приложение

Собрать Release и положить в `/Applications`:
```sh
xcodebuild -project PermissionsAuditor.xcodeproj -target PermissionsAuditor \
           -configuration Release -destination 'generic/platform=macOS' build
cp -R build/Release/PermissionsAuditor.app /Applications/
```
Поскольку подпись та же, выданный ранее FDA продолжит действовать.

Дальше: [архитектура →](03-architecture.md)
