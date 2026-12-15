# Вейра · Перевал Седых Скал

Игровая локация для Godot 4.5.1. От фонаря у заснеженной тропы можно подняться к арке и обойти башню во дворе. Дальние вершины образуют фон. В этой версии доступны исследование перевала и управление персонажем. Заданий и боя пока нет.

![Вид на крепость со старта](docs/pass.png)

## Мику

![Мику на перевале](docs/miku.png)

В версии 0.1.5 используется [модель AZRAEL3D](https://sketchfab.com/3d-models/miku-hatsune-vocaloid-rigged-51dc73810b28440b94b04196e7030113) под CC BY 4.0 с движениями [Quaternius](https://quaternius.com/packs/universalanimationlibrary.html) под CC0. Некоммерческая фанатская сборка. Hatsune Miku © Crypton Future Media, INC. www.piapro.net

В 0.1.5 уменьшен размах рук и разворот плеч. Угол локтя меняется в зависимости от фазы маха. Пятка раньше подтягивается к бедру, голень плавнее разгибается перед касанием. Тест проверяет углы локтя и колена, а также продольное и поперечное смещение носка на опоре.

В 0.1.4 у бега и спринта появились отдельные фазы переноса веса, толчка и выноса ноги. При подъёме пятки носок остаётся на опоре. Плечи разворачиваются навстречу тазу, кисти следуют за локтями с задержкой. Исправлен порядок суставов пальцев, изменены наклон при разгоне и движение волос.

## Прогулка на Android

Установите тестовый APK версии 0.1.5 на Android 7.0 или новее с ARM64 и OpenGL ES 3.0. Игра открывается в альбомной ориентации. При первом запуске дождитесь генерации рельефа и леса.

* Коснитесь левой половины экрана. Джойстик появится под пальцем.
* Внутри малого кольца Мику идёт, между кольцами бежит. За внешним кольцом она делает короткий рывок и переходит в спринт. Для остановки отпустите палец.
* Ведите вторым пальцем по правой половине для поворота камеры.
* На компьютере используйте WASD для бега, Ctrl для ходьбы, Shift для рывка и спринта, перетаскивание с зажатой левой кнопкой для обзора и V для переключения камеры.

## Запуск из исходников

Откройте project.godot в Godot 4.5.1 и нажмите F5. Для запуска из терминала перейдите в каталог проекта.

```sh
godot --headless --editor --import
godot --headless --fixed-fps 60 --script tests/pass.gd
godot
```

Тест подаёт события касания через окно Godot, проходит от старта через арку, проверяет смену анимаций, потерю фокуса и границу рельефа. На Linux с графическим дисплеем следующие команды сохраняют кадры и ролик в /tmp.

```sh
godot --audio-driver Dummy --script tests/photos.gd
godot --resolution 896x504 --audio-driver Dummy --script tests/poses.gd
godot --resolution 704x396 --fixed-fps 30 --audio-driver Dummy --script tests/motion.gd
ffmpeg -framerate 30 -i /tmp/sprint-%03d.png -c:v libx264 -pix_fmt yuv420p -crf 16 -movflags +faststart /tmp/Veira.mp4
godot --resolution 896x504 --fixed-fps 30 --audio-driver Dummy --script tests/profile.gd
ffmpeg -framerate 30 -i /tmp/profile-%03d.png -c:v libx264 -pix_fmt yuv420p -crf 16 -movflags +faststart /tmp/Profile.mp4
```

Для записи с облётом камеры добавьте `-- --orbit` в конец команды запуска tests/profile.gd. Кадры сохранятся как /tmp/orbit-%03d.png.

## Сборка

Установите шаблон Android для Godot 4.5.1, JDK и Android SDK с Build Tools 35.0.0. Укажите пути в настройках редактора и настройте локальный отладочный ключ. Ключ в репозиторий не входит.

```sh
mkdir -p build
godot --headless --export-debug Android build/Veira.apk
apksigner verify --verbose build/Veira.apk
```

[Авторы ресурсов, лицензии и изменения](CREDITS.txt). Готовая модель с семью анимациями и три степени детализации камней включены в проект. Скрипты в tools нужны только для повторной обработки исходных моделей и движений.

## Повторная подготовка Мику

Для изменения анимаций установите NumPy и SciPy. Возьмите miku_vocaloid_animated.glb из Neon Coliseum и пару AnimationLibrary_Godot_Standard.gltf и .bin из Universal Animation Library. Ссылки на конкретные ревизии приведены в CREDITS.txt. Поместите файлы рядом вне проекта, например в /tmp, и выполните из корня проекта

```sh
python3 tools/miku.py /tmp/miku_vocaloid_animated.glb /tmp/AnimationLibrary_Godot_Standard.gltf
godot --headless --editor --import
```

Скрипт сохраняет модель с 60 костями и семью клипами. Цикл бега рассчитан на 2,34 м за 0,65 с, спринта на 3,276 м за 0,56 с. Для смены темпа сохраняется фаза шага. При торможении контроллер выбирает левую или правую опорную ногу. Расчёт опоры выполняется на ровной поверхности. На склонах возможны небольшие пересечения с рельефом.

При настройке темпа и наклона изучались [фрагмент игрового процесса Genshin Impact](https://github.com/tuanminh26596/Genshin-helper/blob/54e6952c046bf94961f78d48548467b7e56defd4/docs/media/guide/ingame-hud-radar-en.mp4) и [заметки KQM](https://github.com/KQM-git/TCL/blob/2619561a63f10927b26a408a27412967c4d27401/docs/evidence/general-mechanics/movement-and-physics.md). Кадры и файлы анимаций Genshin Impact в проект не входят.
