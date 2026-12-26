# Источники и инструменты (проверено 26.12.2026)

## Главные исходники
- [OpenMW — официальный GitHub](https://github.com/OpenMW/openmw)
- [OpenMW — основной GitLab и issues](https://gitlab.com/OpenMW/openmw)
- [OpenMW 0.52.0 — заметки релиза](https://openmw.org/2026/openmw-0-52-0-released/)
- [ZIP исходников OpenMW, закреплённый коммит](https://github.com/OpenMW/openmw/archive/6624b6b9355a58d3f6f79a629c9694d904dc1b3c.zip)
- [OpenMW-Android](https://github.com/Andiweli/OpenMW-Android)
- [Релизы Android, включая 0.52.0-1](https://github.com/Andiweli/OpenMW-Android/releases)
- [ZIP Android-исходников, закреплённый коммит](https://github.com/Andiweli/OpenMW-Android/archive/138d8ac496a8c65aba542db92685ce782a64352f.zip)
- [Экспериментальная поддержка TES IV](https://openmw.org/2025/openmw-0-49-0-released/) — в 0.49 разработчики описывали минимальную возможность загрузки локаций, а не полную игровую совместимость.

## Сценарии и исходная документация
- [README Android](https://github.com/Andiweli/OpenMW-Android/blob/0.52.0-1/README.md)
- [source/tools — сценарии сборки](https://github.com/Andiweli/OpenMW-Android/tree/0.52.0-1/source/tools)
- [Native build PowerShell](https://github.com/Andiweli/OpenMW-Android/blob/0.52.0-1/source/tools/build-openmw-052.ps1)
- [Native build Bash](https://github.com/Andiweli/OpenMW-Android/blob/0.52.0-1/source/tools/build-openmw-052.sh)
- [app/build.gradle — проверка payload и сборка](https://github.com/Andiweli/OpenMW-Android/blob/0.52.0-1/source/app/build.gradle)
- [buildscripts — зависимости и патчи](https://github.com/Andiweli/OpenMW-Android/tree/0.52.0-1/source/buildscripts)
- [Порт CaveBros — базовый проект Android](https://gitlab.com/cavebros/openmw-android/-/releases)
- [openmw-deps](https://gitlab.com/OpenMW/openmw-deps) — сборка зависимостей; проверять конкретный ABI и версии.
- [Android Studio / SDK](https://developer.android.com/studio)
- [Android NDK](https://developer.android.com/ndk)
- [Android platform tools](https://developer.android.com/tools/releases/platform-tools)
- [Документация OpenMW](https://openmw.readthedocs.io/)

Ссылки на ZIP построены из проверенных SHA коммитов; в текущей среде сами архивы не скачивались. Для воспроизводимости проще использовать fetch_sources.py.
