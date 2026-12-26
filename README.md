# Frostpine Demo — OpenMW Android 0.52.0

Самостоятельный тестовый фэнтези-мир для Android ARM64, без данных Bethesda. Установите APK и нажмите **Play**. Это экспериментальная сборка, не законченная RPG.

## Скачать
- [Релиз Frostpine Demo 0.52.0-1-demo1](https://github.com/justwelldone29-cmd/dark-fantasy-3d/releases/tag/frostpine-demo-v0.52.0-1-demo1) (после успешной публикации).
- Если релиз ещё не опубликован: скачайте ZIP **этой ветки**, распакуйте и выполните `python3 reconstruct.py` (Windows: `py -3 reconstruct.py`). В `dist/` появятся APK и оба исходных архива, проверенные по SHA-256.

## Исходники
- `source/`: собственный интеграционный код, сборочные сценарии, тесты, лицензии и отчёты.
- `Frostpine_Demo_Source_Data_and_QA.zip`: полные данные демо (включая открытые модели/текстуры), исходники, Git bundle и QA.
- `OpenMW_Phase1_Stock1_Source_and_QA.zip`: закреплённые исходники OpenMW 0.52.0 и Android fork, исходные архивы и сборочные инструкции.
- Точная версия APK: `0.52.0-1-demo1`, пакет `com.ast.openmw.demo`, min API 21, ARM64, debug-подпись.
- Лицензии: исходные лицензии OpenMW и Android fork сохранены; отдельные лицензии моделей и текстур находятся в исходных архивах и манифестах. Не включены файлы Bethesda.

## Фактическая проверка
53/53 автоматизированных тестов, статический аудит APK, запуск девяти ячеек в Linux OpenMW 0.52.0 (SDL offscreen, 30 секунд). Физический Android, FPS и визуальный результат не подтверждены. Предупреждения в [отчёте](source/qa/DEMO_QA_RU.md).

Ветку main и другие проекты не изменяем.
