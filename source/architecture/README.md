# OpenMW Android 0.52.0: проверка исходников до сборки

**Фактически подтверждено:** движок и порт имеют именно зафиксированные деревья Git; весь релизный набор патчей порта применяется к чистому движку. Повторный запуск скрипта не меняет ни один файл. Это **не** доказывает компиляцию APK, его установку, скорость работы или запуск Oblivion.

## Какие исходники и зачем

| Вход | Тег | Зафиксированный коммит | Проверка |
|---|---|---|---|
| OpenMW, открытый C++-движок | `openmw-0.52.0` | `6624b6b9355a58d3f6f79a629c9694d904dc1b3c` | 3 783 файла; официальный [GitLab](https://gitlab.com/OpenMW/openmw/-/tree/6624b6b9355a58d3f6f79a629c9694d904dc1b3c) и [зеркало](https://github.com/OpenMW/openmw/tree/6624b6b9355a58d3f6f79a629c9694d904dc1b3c) указали на один SHA |
| OpenMW-Android, сторонний Android-порт | `0.52.0-1` | `138d8ac496a8c65aba542db92685ce782a64352f` | 739 файлов; [репозиторий автора порта](https://github.com/Andiweli/OpenMW-Android/tree/138d8ac496a8c65aba542db92685ce782a64352f) |

Идентификаторы деревьев, лицензий и результата патчей: [source-lock.json](source-lock.json). Проверялись точные Git-объекты; криптографическая подпись издателя не подтверждалась. `README.md` движка указывает GPLv3 и перечисляет отдельные условия шрифтов. У порта есть GPLv3 в корне и `source/3rdparty-licenses.txt`; каждую добавленную библиотеку и пакет ресурсов перед распространением нужно учитывать отдельно. Архивы ниже содержат **отслеживаемые файлы этих двух репозиториев**, не NDK, не сторонний sysroot, не каталоги с установленной игрой и не ключи подписи. Не путать с полным набором входов для воспроизводимой сборки APK.

## Проверить самостоятельно (Linux, Git, Python 3, Bash, GNU tar и patch)

Из корня этого проекта, в чистом каталоге назначения:

```sh
git clone --depth 1 --branch openmw-0.52.0 https://github.com/OpenMW/openmw.git work/engine
git clone --depth 1 --branch 0.52.0-1 https://github.com/Andiweli/OpenMW-Android.git work/port
python3 architecture/tools/verify_baseline.py --engine work/engine --port work/port --patch-test --write-archives dist/src
```

Первая команда аудита проверяет HEAD, тег, дерево, текст лицензии и целостность объектов. Архив берётся из **закреплённого коммита**, а не из рабочего каталога. Далее независимо пересчитываются все имена, содержимое и executable-биты архивных файлов вплоть до корневого идентификатора дерева Git. Для теста патчей распаковываются две временные копии и запускается настоящий `source/buildscripts/patches/openmw052/apply-all.sh`. После него фиксируется отпечаток всего изменённого дерева. До `configure`, линковки, Gradle и Android-устройства этот тест намеренно не доходит.

Проверка **полученных архивов** полностью офлайн, без Git, NDK или телефона:

```sh
python3 architecture/tools/verify_baseline.py \
  --check-engine-archive dist/src/openmw-0.52.0.tar.gz \
  --check-port-archive dist/src/openmw-android-0.52.0-1.tar.gz
```

Контрольный прогон и SHA-256 конкретных сжатых архивов: [source-verification.txt](logs/source-verification.txt). SHA-256 оболочки tar.gz зависит от версии архиватора/библиотеки сжатия. Для соответствия исходников сравнивается само дерево, не только оболочка.

## Карта работающей связки по коду

| Участок | Откуда начинать аудит | Что проверять отдельно |
|---|---|---|
| Android-окружение | Порт: `source/app/src/main/AndroidManifest.xml`, `java/ui/activity/MainActivity.kt` и `GameActivity.kt` под `source/app/src/main/`, `java/org/libsdl/app/SDLActivity.java` | Выбор данных, разрешения, переданные в SDL аргументы, смена фокуса и восстановление процесса. Android здесь поддерживает сторонний порт: README upstream перечисляет Windows, macOS и Linux. |
| Загрузка движка | Движок: `apps/openmw/CMakeLists.txt` создаёт `openmw-lib` (STATIC), а при ANDROID создаёт `openmw` (SHARED) из `main.cpp` и `androidmain.cpp`. В `main.cpp` параметры передаются в `OMW::Engine`; в `androidmain.cpp` видны SDL/JNI-связки. | Загрузка нужных .so и ABI, совпадение нативного движка и его ресурсов, переход из Java в нативную инициализацию. Один экран Android-лаунчера этого не доказывает. |
| Содержимое и мир | `apps/openmw/engine.cpp`, `components/vfs`, `components/bsa`, `components/esm3`, `components/esm4`, `apps/openmw/mwworld/esmstore.cpp` | Регистрация файлов, чтение ESM/ESP/архивов, запись в хранилище мира. `ESMStore::loadESM4` реально существует; прочитать запись и отыграть квест не одно и то же. Bethesda-данные использовать только из предоставленной пользователем лицензионной копии и не включать в исходники/пакет. |
| Рендер, ввод и логика | `apps/openmw/mwrender`, `components/nifosg`, `components/sceneutil`, `apps/openmw/mwinput`, `apps/openmw/mwphysics`, `apps/openmw/mwmechanics`, `apps/openmw/mwscript` | Шейдер/геометрия на реальном драйвере, физика, действия/скрипты, переход ячеек, сохранение/загрузка и сенсорный ввод требуют независимых тестов. |
| Путь в APK | Порт: `source/tools/build-openmw-052.sh` → `source/buildscripts/patches/openmw052/apply-all.sh` → CMake/NDK/Ninja → `app/src/main/jniLibs/arm64-v8a/libopenmw.so` и `app/src/main/assets/libopenmw/` → `source/app/build.gradle` | Нужен собранный ARM64-префикс зависимостей, NDK и данные сборки extern. Не отключать `verifyOpenMwPayload`: чистый тег, успешно применённые патчи и наличие готового опубликованного APK не заменяют чистую сборку. |

### Критерии перехода

1. **Исходники:** этот тест должен пройти с нуля, а изменённый архив должен быть отвергнут.
2. **Сборка:** закрепить все зависимости, инструменты и содержимое генерируемых ресурсов. Сохранить исходную команду и журнал; второй независимый чистый прогон и сравнение APK/неподписанного payload с объяснением любых отличий. Наличие чужой релизной сборки отмечать отдельно.
3. **Устройство:** ABI и подпись → установка → старт Activity → подтверждение нативного движка → мир с независимым тестовым набором → сценарии с лицензионными пользовательскими данными. Только последний путь подтверждает конкретные игровые функции Oblivion.

Проверить сам механизм аудита: `python3 architecture/tools/test_archive_rejection.py dist/src/openmw-0.52.0.tar.gz` создаёт две временные подмены README (один байт содержимого / один режим исполнения). Обе отвергнуты, несмотря на правильный идентификатор коммита в заголовке: [журнал](logs/source-negative-controls.txt).
