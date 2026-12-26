# Frostpine Demo: фактический независимый QA

APK **Frostpine-Demo-0.52.0-1-demo1-arm64-debug.apk**, 88 808 973 байт, SHA‑256 `b04df5dbf4a395ede47a569eaec9f77c09947bc70de669d7563dfa33bd1e024b`.

## Что проверено

- [Статический аудит APK](logs/demo1-apk-static.json) — PASS, нет failures или incomplete. Идентификатор com.ast.openmw.demo, название Frostpine Demo, versionName 0.52.0-1-demo1/code 5201, min SDK 21, ARM64. Подпись действительна, локальный libopenmw.so имеет тот же отдельно проверенный SHA `635b151c33ad99d81f22fddfb202ed89c16eb73286ed318b8aabb0a3904c99e0`, что stock1.
- [Совпадение local JNI/engine assets](logs/demo1-apk-native-payload.json) — PASS: шесть самостоятельно staged JNI, receipts и 385 engine resource files побайтно совпадают. Сохранилась строгая проверка пяти stock1 OMWFX; старый bundled optics отсутствует.
- [Asset provenance непосредственно из готового APK](logs/demo1-apk-provenance.json) — PASS: 407 независимых source-file сопоставлений. 382 исходных template data files (13 Git blobs, 369 LFS OIDs) из закреплённого [example-suite 5cfb3cf](https://gitlab.com/OpenMW/example-suite/-/tree/5cfb3cf53db4e744ef7a2f0b37f59e53719f2ad9), settings и credits, документированный CC0 texture alias, 18 оригинальных/CC0 art files + два art credits, оригинальный .omwaddon с SHA `14e117e571f1002b9769784dd5dbc948f7ded4bd0e4e104a67e51325e593e378`. Никаких extra/missing/different у data.
- Bundle data: 410 exact size/SHA members совпадают с отдельно зафиксированным manifest SHA `75587c9ff1dc52f8338746c5ce84dc81f1dfc1cbe4116be2f82e98f34264a199`; 409 проверенных license rows, никакого известных Bethesda имени/неожиданного plugin или archive entry, неразрешённых Git LFS pointers. Названия/declared license/provenance не доказывают авторство любого скрытого переименованного файла, но здесь дополнительно проведено покомпонентное сравнение с исходными объектами.
- TES3 structure: standalone template без мастеров, новый addon зависит ровно от template; 9 exterior CELL и 9 соответствующих LAND, именованная стартовая (0,0) Frostpine Village. Все direct MODL/LTEX paths и обязательные player/sky settings aliases найдены.
- [Фактические source route checks](logs/demo1-stage-source-review.json): отдельная Play button, bypass legacy Morrowind.ini converter, старые fallback-archive/content aliases удаляются из config; private bundle install сверяет SHA и размер; explicit ordered content/start, skip-menu=1/new-game=0. В APK есть соответствующие DEX string markers (consistency, не доказательство call graph).
- [53/53 unit tests](logs/demo1-unit.txt), [исходный stock1 по-прежнему PASS](logs/demo1-regression-stock1.json), [stock1 правильно отвергается новым demo1 профилем](logs/demo1-reject-stock1.json).
- **Реальный host smoke**: официальный Linux OpenMW 0.52.0, revision 6624b6b935, скачан из [официального релиза](https://github.com/OpenMW/openmw/releases/tag/openmw-0.52.0), проверен SHA. В изолированной временной среде SDL offscreen + software Mesa движок запущен с теми же финальными оригинальными demo данными, загрузил игру и все 9 cells. После ограничения 30 секунд корректно записал user Lua storage и завершился. [Лог настоящего движка](logs/demo1-host-offscreen-smoke.txt), [метаданные](logs/demo1-host-smoke-metadata.txt).

## Что не подтверждено и какие риски наблюдаются

Установка/запуск на Android, управление, визуальная корректность, анимация, игровой FPS и квесты не проверены (ADB device list пуст). Полная поддержка 16 КиБ page size не подтверждена прежним 4 КиБ ELF. Повторный запуск Linux host не эквивалентен Android GL4ES. Host log обнаружил предупреждения об отсутствующих необязательных погодных моделях ashcloud, blightcloud, snow, blizzard (marker fallback), COLLADA CHANNEL1 binding и неизвестной текстуре ShaderVisitor. Движок загрузился, но визуальную сцену не зафиксировали: Xvfb download недоступен через проверенные официальные зеркала, dummy headless Xorg не смог открыть локальные сокеты. Нет результата в виде игрового screenshot или доказательства полной игровой совместимости. Не выдавать это за Oblivion: это самостоятельно собранный демонстрационный игровой мир.

## Как повторить

```sh
python3 -m unittest discover -s qa -p 'test_*.py' -v
python3 qa/audit_apk.py Frostpine-Demo.apk --profile demo1 --build-tools "$ANDROID_HOME/build-tools/35.0.0" --expected-sha256 b04df5dbf4a395ede47a569eaec9f77c09947bc70de669d7563dfa33bd1e024b --expected-demo-manifest-sha256 75587c9ff1dc52f8338746c5ce84dc81f1dfc1cbe4116be2f82e98f34264a199 --out demo-audit.json
python3 qa/check_demo_provenance.py Frostpine-Demo.apk path/to/pinned/example-suite.git path/to/verified/art/data path/to/Frostpine.omwaddon
python3 qa/check_demo_sources.py path/to/demo-launcher-stage
bash qa/host_smoke_demo.sh path/to/verified/official-linux-runtime path/to/demo_world new-host-logs
# Только на разрешённом физическом тестовом ARM64 устройстве:
bash qa/device_smoke.sh "$ANDROID_HOME/platform-tools/adb" SERIAL Frostpine-Demo.apk new-device-logs demo1
```
