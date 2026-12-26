# Самостоятельная база OpenMW для оригинальной демосцены

Использована только открытая официальная база, **не** данные TES III или TES IV. Репозиторий [OpenMW/example-suite](https://gitlab.com/OpenMW/example-suite), коммит `5cfb3cf53db4e744ef7a2f0b37f59e53719f2ad9`, дерево `game_template/data`: `1c3026f664cef9a863981bf3f9f39c88817f06cf`. Выбор источника подтверждён [официальным руководством OpenMW](https://openmw.readthedocs.io/en/stable/reference/modding/openmw-game-template.html).

Лицензия на ассеты: [CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/); для MyGUI-конфигурации репозиторий отдельно указывает GPLv3. В выбранной ревизии в `game_template/data` нет шрифтов, MyGUI-конфигураций, звуковых файлов или музыки. Pelagiad не включался. Используются собственные стандартные ресурсы открытого движка для UI. Сохранены неизменённые upstream LICENSE и AUTHORS.md в комплекте. Архивируется только `game_template/data` и настройки, а не демонстрации the_hub и не другие части example-suite.

## Воспроизведение

Python 3, Git, curl; Git LFS рекомендуется для штатной загрузки больших объектов. Рабочий каталог лучше держать вне репозитория интеграции; распакованные модели крупные.

```sh
git clone --depth 1 --filter=blob:none --single-branch --no-checkout \
  https://gitlab.com/OpenMW/example-suite.git example-suite
git -C example-suite sparse-checkout init --cone
git -C example-suite sparse-checkout set game_template
git -C example-suite checkout --detach 5cfb3cf53db4e744ef7a2f0b37f59e53719f2ad9
git -C example-suite lfs pull --include='game_template/data/**' --exclude=''
python3 demo-template/tools/prepare_template.py example-suite template-bundle --fetch-missing
python3 demo-template/tools/verify_bundle.py demo-template/template-manifest.json template-bundle
```

Сценарий не доверяет LFS-пойнтерам в качестве игровых данных. Он извлекает точные исходные Git blob, проверяет их SHA-1, для LFS сверяет размер и SHA-256 исходного объекта. Опция `--fetch-missing` загружает только недостающие объекты через официальный GitLab raw по закреплённому коммиту (с тем же контролем размера и SHA-256). На текущем прогоне штатный LFS-клиент задержался на последних объектах; прямые публичные ссылки используются как обычный способ загрузки репозиторных файлов без логина. Без необходимости доступа к GitLab повторная сборка данных может использовать полностью заполненный Git/LFS-кэш. Для назначения требуется отсутствующая папка output; скрипт не трогает существующие данные пользователя.

Единственное дополнение к шаблону — alias `textures/hu_male.dds`, байт-в-байт из открытой текстуры `textures/BasicPlayer.dds`. В исходной `meshes/BasicPlayer.dae` присутствует ссылка на hu_male.dds, которого в закреплённом дереве нет. Нативные DAE модели и мастер-файл сохранены без изменений. Это замыкание пути текстуры, а не подтверждение правильного UV или внешности игрока; требуется визуальный тест на устройстве.

## Конфигурация движка

- База: `data=<demo-dir>/data`, `content=template.omwgame`. Оригинальный новый мир — пользовательский addon после template.omwgame; точную стартовую ячейку задаёт интеграция мира и лаунчера.
- Включить из полученного `settings.cfg` разделы [Models] и [Game] в новый игровой профиль. Не заменять ими общие пользовательские настройки.
- Для автономного демо **не** добавлять `fallback-archive=Morrowind.bsa` / `Tribunal.bsa` / `Bloodmoon.bsa` и их .esm. Не заменять обычный режим импорта лицензионной игры.
- `template.omwgame` (150647 байт, SHA-256 `376ed9ee516e26f05a95aae247eaaff49b5f1e51b8bbd0c334994c22ecb29116`) — TES3-плагин с нулём MAST. Содержит единственную исходную внешнюю ячейку (0,0) без имени, LAND с LTEX индексом 0 `rock_01`, игрока Player с расой DefaultRace и классом DefaultClass, тело BasicBody, маркеры, настройки и стартовые скрипты Main / EnableMenus. Они включают меню и устанавливают CharGenState=-1, но не телепортируют игрока. Содержит 107 записей SOUN без аудиофайлов: полноценной звукосценой этот шаблон не является. Музыку не добавляли.
- Нативному движку нужны реально включённые загрузчики COLLADA/OSGT/DDS. Подтверждение наличия ресурсов, корректных записей и путей не доказывает, что устройство отрисовало сцену.

Фактические проверки см. в `logs/template-verification.txt`; закреплённые SHA каждого файла в `template-manifest.json`. Отсутствие Android-устройства означает: загрузка игрового мира, анимация, звук и реальные кадры/секунду пока не проверены.
