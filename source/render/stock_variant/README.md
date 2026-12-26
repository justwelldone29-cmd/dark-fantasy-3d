# Stock1 — самостоятельный вариант без объединённого Android OMWFX

**Это опциональный отличимый вариант, не точная сборка релиза автора.** Порт и движок закреплены коммитами из `manifest.json`. `apply.py` нужен только для отдельного чистого staging stock1 после получения/проверки обычной native-сборки. Оригинальный `verifyOpenMwPayload` и исходники автора остаются нетронутыми в их собственном дереве.

## Причина

У Android релиза 0.52.0-1 есть обязательный с точки зрения Gradle/лаунчера шейдер `android_optics_051.omwfx`. Его SHA-256 в опубликованном APK — `9ca31ee7e093e5a07f92c66626f08387b45c03fbd11ab6c77feeaa755f0ca5b6`, 21671 байт. При этом **0** файлов `source/app/src/main/assets` отслеживаются `git` в точном исходнике порта, а `source/.gitignore:8` игнорирует `assets`. Ни в исходнике, ни в известных публичных материалах не подтверждена индивидуальная лицензия этого сводного шейдера и всех его вкладов. Само наличие GPLv3 в корне и публичного APK не позволяет нам установить происхождение каждого встроенного стороннего фрагмента. В `source/3rdparty-licenses.txt` нет ссылок на OMWFX/Gateh. Локальный checkout shallow; полную недоступную нам историю не объявляем проверенной. Делать вывод о запрете распространения автора тоже не следует: речь о **неустановленной** для нас цепочке разрешений.

Проверенные первоисточники:

- [GPLv3 порта](https://github.com/Andiweli/OpenMW-Android/blob/138d8ac496a8c65aba542db92685ce782a64352f/LICENSE), [README](https://github.com/Andiweli/OpenMW-Android/blob/138d8ac496a8c65aba542db92685ce782a64352f/README.md), [лицензии зависимостей](https://github.com/Andiweli/OpenMW-Android/blob/138d8ac496a8c65aba542db92685ce782a64352f/source/3rdparty-licenses.txt).
- [Изменение объединённых эффектов в 0.51.0-22](https://github.com/Andiweli/OpenMW-Android/releases/tag/0.51.0-22), [официальный релиз 0.52.0-1](https://github.com/Andiweli/OpenMW-Android/releases/tag/0.52.0-1). Пояснения автора об эффектах не являются лицензией.
- [README проекта Vtastek](https://gitlab.com/vtastek/omwfx-shaders), [архив upstream Cody Glassman, URL из build.gradle](https://gitlab.com/glassmancody.info/omwfx-shaders/-/tree/main). Публичные страницы `LICENSE` перенаправляли на дерево/не отдали текст лицензии. Ни один из этих адресов не устанавливает разрешение на распространение конкретного файла, собранного из многочисленных эффектов.
- [Спецификация языка OMWFX](https://github.com/OpenMW/openmw/blob/6624b6b9355a58d3f6f79a629c9694d904dc1b3c/docs/source/reference/postprocessing/omwfx.rst) — основание для простого нового диагностического прохода.

## Вариант

Мы **не читаем, не воспроизводим и не вставляем** код отсутствующего шейдера. Добавлен отдельный крошечный `android_stock_neutral.omwfx`: один стандартный проход, который возвращает входное RGBA без изменения. GPL-3.0-or-later (`COPYING`). Стандартное игровое освещение и оригинальные шейдеры движка остаются; никаких god rays, sun glow, flare, bloom, rainlens объединённого пресета stock1 не добавляет. Это не новый графический эффект. Нейтральный проход можно выбрать для проверки самого пути postprocessing, а обычный графический пресет остаётся по умолчанию. В строках лаунчера название соответствует нейтральному проходу; он не включает принудительный transparent postpass. App id **`com.ast.openmw.stock`**, видимое имя **OpenMW Stock**, `versionName 0.52.0-1-stock1`; обычное приложение и его APK нельзя выдавать за этот вариант. Проверка обновлений автора в этом варианте отключена, поскольку upstream APK ему не соответствует. Изменения APK требуют своей подписи, сохранять прежние данные следует вручную и по собственному желанию.

`apply.py` заменяет только исходники Gradle и `MainActivity.kt`, нужные строки в 7 XML и добавляет нейтральный текст; не меняет engine, touch, TES IV parsing, ABI, shaders воды и теней, версионные/хеш-проверки всех native-библиотек. Префлайт проверяет точные уникальные точки изменений; несовпадение или наличие старого бинарного ресурса вызывает отказ. Оригинальный вариант по-прежнему требует original optics resource и его полных проверок. В отдельном stock1-проекте точный SHA нового шейдера проверяется Gradle перед сборкой, затем Kotlin в обеих развёрнутых копиях; Gradle отклоняет лишние `.omwfx` файлы. Идентификаторы и магические строки оригинального шейдера не имитируются.

## Сборочный агент

1. Создать чистый staging-каталог из **закреплённого** исходника порта; перенести туда проверенные результаты native-сборки, не копируя `source/app/src/main/assets/android_omwfx/` и `android_optics_051.omwfx` ни из какого дерева. В stock-вариант также не включать ненужные сгенерированные сторонние OMWFX shader packs.
2. Из корня координационного репозитория запустить:

```sh
python3 -B render/stock_variant/apply.py "$STAGING"  # dry-run, ничего не пишет
python3 -B render/stock_variant/apply.py "$STAGING" --apply
# Стандартная проверка + сборка Android ARM64, по инструкции агента Android.
python3 -B render/stock_variant/check_apk.py "$OPENMW_PINNED" path/to/stock.apk
```

3. Последняя утилита проверяет **полный** набор `.omwfx` путей в APK, отсутствие дубликатов, побайтовое соответствие четырёх шейдеров движка закреплённому исходнику и нейтрального — собственному файлу. Она не устанавливает права на остальные ассеты/библиотеки: это отдельная задача лицензирования APK и обеспечения полного соответствующего исходного кода.

### Фактические тесты

- `test_variant.py`: применили десять изменений в отдельном временном staging, сверили все байты, семь XML валидны; испорченная точка изменения и старый ресурс отвергнуты. Синтетический ZIP с ожидаемыми `.omwfx` принят, три ошибочных (другие байты, лишний ресурс, отсутствующий ресурс) отвергнуты. Реальный APK автора закономерно отвергнут как stock1. `../results/stock-variant-host.txt`, `../results/stock-rejected-reference.json`.
- `test_gradle_gate.py`: **реальный Gradle 8.9**, четыре изолированных прогона точного нового integrity-блока: корректный проходит, подменённый хеш, префикс старых эффектов и неожиданный `.omwfx` отвергнуты. Не Android plugin/полная проверка payload. `../results/stock-gradle-gate.txt`.
- `probe_neutral.py`: GLES2 Mesa llvmpipe на хосте, **8 из 8** пикселей с разными цветовыми значениями и alpha неизменны. Код pass-body компилируется с прямыми GLES-эквивалентами автоматически генерируемого OMWFX header; парсер OMWFX и GL4ES не запускаются. `../results/host-neutral.json`.
- Точный исходный runtime digest-блок проверяется отдельным `test_kotlin_gate.py` в JVM. `../results/stock-kotlin-gate.txt`.

Повтор:

```sh
python3 -B render/stock_variant/test_variant.py "$PORT" "$OPENMW_PINNED"
python3 -B render/stock_variant/test_gradle_gate.py "$PORT" "$GRADLE/bin/gradle"
python3 -B render/stock_variant/test_kotlin_gate.py "$PORT" "$GRADLE/lib"
EGL_PLATFORM=surfaceless LIBGL_ALWAYS_SOFTWARE=1 MESA_SHADER_CACHE_DISABLE=true MESA_GLES_VERSION_OVERRIDE=2.0 \
   python3 -B render/stock_variant/probe_neutral.py "$PORT"
```

**Не подтверждено здесь**: полноценный Gradle Android assembly, Kotlin Activity со всем Android SDK, установка, инсталляционные подписи, парсинг/запуск OMWFX на GL4ES, реальный кадр/частота кадров, использование TES IV. Смотрите итоговый интеграционный отчёт, а не только эти тесты.
