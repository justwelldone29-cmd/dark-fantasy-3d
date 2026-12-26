# Android launcher and touch-input baseline

Pin: [Andiweli/OpenMW-Android @ 138d8ac (0.52.0-1)](https://github.com/Andiweli/OpenMW-Android/tree/138d8ac496a8c65aba542db92685ce782a64352f). Paths below are relative to its `source/app/src/main/java/`. The integration repository intentionally keeps this optional change **out of the unmodified baseline**.

| Entry point | What this tag actually does |
|---|---|
| `ui/fragments/FolderChooser.kt`, `GameFilesSetup.kt` | Select a **filesystem directory** using StorageChooser, or run the launcher’s search. On a worker thread, validate access, convert the INI and write the fallback config. Only then commit `game_files` and storage-volume information. Invalid selection does not replace the previously configured path. This is not a generic SAF URI import. |
| `file/GameDataValidator.kt`, `GameFilesLocation.kt` | Case-insensitive `Morrowind.ini` and `Data Files`; tries the master and an archive if present. Can distinguish missing files, unmounted storage and access failure. The master test reads a header of at least four bytes, not its format; the path validator is **not** a TES IV compatibility test. |
| `ui/activity/MainActivity.kt` | Builds the runtime configuration, including ordered enabled data directories, archives and plugins, then starts `GameActivity`. The unmodified TES IV layout does not satisfy the baseline launcher. Do not rename a master or fabricate an INI and interpret success as a playable game. |
| `ui/activity/GameActivity.kt`, `ui/controls/Osc.kt` | Places on-screen views over SDL. The left stick supports finger-centred, free-left-half and fixed-centre modes. `JoystickLeft` maps distance to two analogue axes via `GamepadEmulator` → `SDLControllerManager.onNativeJoy`. |
| `ui/controls/RightLook.kt`, `JoystickRight.kt`, `org/libsdl/app/SDLActivity.java` | Look mode is either the right overlay stick (relative mouse deltas) or free-screen swipe (`SDLSurface.handleSwipeLook`). The latter tracks a pointer ID, accumulates fractional displacement and relinquishes gameplay look when the menu cursor appears. |
| `ui/controls/Osc.kt`, `ButtonTouchListener.kt` | Inventory overlay is mapped to mouse button 3, pause to Escape; the generic button listener releases keys/buttons on cancellation. Visibility is also controlled by the overlay/top bar and preferences. |

## Optional fix and regression

Problem: when Android cancels a held left-stick gesture, the unmodified `Joystick.onTouchEvent` keeps `down = true`. `JoystickLeft.updateStick` sends the previous axis values again. Not seen during an ordinary release. The minimal patch handles ACTION_CANCEL together with ACTION_UP so both reset the knob and send neutral axes; it does not change direction, sensitivity, the launcher, or the native engine.

From this integration checkout, using Bash, Git, Kotlin CLI 1.9.24 and Java 17+:

```sh
touch/test/run.sh /path/to/OpenMW-Android --baseline  # expected to FAIL the interrupted move
touch/test/run.sh /path/to/OpenMW-Android             # temporary patch; should PASS
```

`run.sh` reads pinned blobs via `git show`; it neither alters that checkout nor includes game data. It compiles the **actual** Joystick, JoystickLeft, GamepadEmulator and GameDataValidator Kotlin code. Inert host stubs replace Android rendering, SDL JNI, Context and MotionEvent delivery. A synthetic stream exercises both floating/fixed sticks, cancel, release, renewed input, axes and registration. The second probe reads four synthetic layouts from a temporary directory, including a conventional TES IV-shaped directory and four-byte dummy masters. It does **not** launch, load or parse a playable game. `KOTLINC=/path/to/kotlinc` overrides the compiler command.

After baseline qualification only, an integration maintainer may apply the one-line file in `patches/` with `git -C /path/to/pristine-fork apply /absolute/path/to/0001-reset-joystick-on-cancel.patch`, then build as a distinctly marked, locally modified APK. An unchanged upstream release APK does **not** contain the fix.

## Android tests still required

1. Fresh install, select a personally owned Morrowind game directory. Check normal start, inventory, pause/return, persistence after relaunch. Repeat selection with missing/denied/removed storage; prior path must survive failure. Verify only against the user’s actual Android/storage version.
2. Hold move and drag camera with a second finger, reverse release order, reopen inventory while dragging. Repeat fixed/free-left modes and with external controller disconnected. Verify camera does not jump and inventory taps do not rotate it.
3. Interrupt a held movement via Android system navigation/dialog. Release fingers, return, confirm stationary, then move again. Run on both baseline and patched APK and record Android build, hardware, package identity and outcomes. A broken or missing ACTION_CANCEL from a real View is outside this host regression.
4. Testing actual TES IV assets requires lawful local user data, separate loader support and a dedicated launch/load/render smoke test. Do not bundle the assets or claim this launcher probe proves that stage.
