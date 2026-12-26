# Путь к сборке (не проверен в этом комплекте)

## Проверенные версии baseline
- OpenMW 0.52.0: 6624b6b9355a58d3f6f79a629c9694d904dc1b3c
- Android 0.52.0-1: 138d8ac496a8c65aba542db92685ce782a64352f
- В Android-форке присутствует Gradle Wrapper 8.9.
- Нативная сборка использует Android NDK r26, C++20, ARM64-v8a, android-21, CMake, Ninja, Python, patch, rsync и curl.
- В Android-релизе используется GLES2/GL4ES, не Vulkan как обязательный backend.
- Зависимости: OSG, SDL2, OpenAL Soft, GL4ES, FFmpeg, Bullet, MyGUI, LuaJIT, FreeType, ICU, Boost, RecastNavigation, SQLite3, yaml-cpp. Их версии брать из закреплённой ревизии, а не смешивать наугад.

## Команды
Выполните загрузку репозиториев:
```sh
python3 fetch_sources.py --dry-run
python3 fetch_sources.py
cd sources/OpenMW-Android/source
```

Проверьте source/tools/build-openmw-052.sh, source/tools/build-openmw-052.ps1 и source/buildscripts. Сценарий 0.52 ожидает заранее скомпилированный prefix/arm64 (в частности libosg.a), NDK в buildscripts/toolchain/ndk и существующие fetched-директории RecastNavigation, SQLite3, yaml-cpp. Это главное условие: чистый клон сам по себе может не содержать этих артефактов. Не обходить проверку Gradle; собрать корректные библиотеки из разрешённых upstream-источников и проверить соответствие лицензиям.

Когда prerequisites подтверждены, в WSL/Linux:
```sh
bash tools/build-openmw-052.sh 4
./gradlew tasks --all
```
Выберите реально существующий debug-вариант по списку задач; прежний CI использует assembleNightlyDebug, но не считать его гарантированным для любой ветки. После сборки проверьте, что libopenmw.so и другие библиотеки ARM64 существуют, а версии ресурсов и SHA соответствуют libopenmw-проверкам в app/build.gradle. Прочитайте Gradle, используйте его требования к JDK и SDK (не переносите устаревшие CI-константы вслепую).

Для установки локального тестового APK на своё устройство с включённым ADB: сначала проверьте путь, пакет и ABI, затем adb install <path-to-debug.apk>. Соберите лог ошибок adb logcat для своего устройства.

## Стартовый блокер
Форк предназначен для Morrowind; официальное объявление OpenMW 0.49 описывало поддержку других игр как экспериментальную, на уровне базового перемещения по локациям. Успешная сборка APK не подтверждает работу Oblivion. Проверки из TEST_MATRIX.csv пока не проводились.

## Примечание по сборке
Сценарии скачивания, компиляции и зависимостей upstream содержат собственные предположения о путях Windows/WSL. Проводить аудит перед запуском. Работать в новом каталоге и не изменять существующие пользовательские проекты. Не добавлять файлы коммерческой игры в Git или APK.
