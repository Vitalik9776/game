# Scootergame — Godot-версия (Android / iOS)

Это порт HTML5-игры из корня репозитория (`../index.html`, `../js/*.js`) на **Godot 4.8**.
Улица теперь настоящая 3D-сцена на низкополигональных моделях из `../PopRide_CZ` (камера как на макетах),
а игровая логика (полосы, препятствия, батарея, магазин, миссии, звук) перенесена из HTML-версии.
HTML-версия осталась нетронутой; Godot-проект живёт отдельно в этой папке `godot/`.

## Структура

```
godot/
  project.godot          настройки проекта (портрет, растяжение canvas_items, рендер GL Compatibility)
  export_presets.cfg     пресеты экспорта: Android и iOS
  icon.svg               иконка приложения
  scenes/main.tscn       главная сцена (один узел Game)
  scripts/
    game.gd              вся игра: каждый раздел = один бывший JS-файл (core, logic, traffic, hud, ...), те же имена
                         функций и переменных; последний раздел `w3d` — 3D-сцена, камера, монеты и гараж.
                         Разделы world / horizon / intersection / market / curve — старая 2D-отрисовка улицы, сейчас не используется
    canvas2d.gd          класс Ctx2D — аналог HTML Canvas 2D (fillRect, arc, градиенты, clip, drawImage, текст)
                         поверх RenderingServer; офскрин-холсты = SubViewport
    ui.gd                меню, магазин, миссии, статистика, настройки, пауза, «Конец игры» (бывшие index.html + css + menu.js + stats.js)
    audio.gd             синтезированные звуки и музыка (бывший audio.js, без аудиофайлов)
    dev_autotest.gd      инструмент разработчика: автопрогон со скриншотами и замером времени кадра
  models/                3D-модели (GLB) из PopRide_CZ: райдер, самокаты 6 цветов, машины, дома, пальма, дорога, батарея, конус, заграждение
  assets/                картинки: мультяшные прохожие и бутылки (спрайты в 3D-сцене) + assets/ui (логотип и иконки меню)
```

Сохранения (лайки, улучшения, рекорд, настройки) хранятся в `user://storage.cfg`
(на Android — во внутренней памяти приложения, на iOS — в папке приложения).

## 1. Запуск на компьютере

1. Откройте Godot 4.8 (`Godot_v4.8-stable_win64.exe`).
2. **Import** → выберите `godot/project.godot` → **Import & Edit**.
   Первый импорт картинок занимает несколько секунд.
3. Нажмите **F5** (Run Project).

Управление на ПК: ← → / A D — смена полосы, ↑ / W / пробел — прыжок, ↓ / S — быстрое приземление,
Esc / P — пауза. Мышь работает как палец (свайпы и тапы).

Окно по умолчанию 390×844 (портрет телефона). Чтобы посмотреть другой размер — просто растяните окно.

Запуск без редактора из командной строки:
```
Godot_v4.8-stable_win64.exe --path c:\WEBY\Game\game\godot
```

## 2. Сборка для Android

**Готовый отладочный APK уже собран:** `build/android/Scootergame.apk` (arm64 + armv7, проверен в эмуляторе Pixel 9).
Установка на телефон: скопируйте файл на телефон и откройте, либо `adb install -r build/android/Scootergame.apk`.

Пересборка из командной строки:
```
Godot_v4.8-stable_win64_console.exe --headless --path godot --export-debug "Android" build/android/Scootergame.apk
```

На этом компьютере всё для сборки уже настроено (шаблоны экспорта Android, пути к JDK/SDK в настройках редактора,
пакет `cmdline-tools` в Android SDK). На другом компьютере нужно один раз:
1. **Шаблоны экспорта**: Godot → *Editor → Manage Export Templates → Download and Install* (версия 4.8.stable).
2. **Android SDK и JDK 17** (на этом компьютере уже есть: `%LOCALAPPDATA%\Android\Sdk` и `C:\Program Files\Eclipse Adoptium\jdk-17...`).
   В Godot: *Editor → Editor Settings → Export → Android*:
   - `Java SDK Path` = `C:\Program Files\Eclipse Adoptium\jdk-17.0.21.9-hotspot`
   - `Android SDK Path` = `C:\Users\<вы>\AppData\Local\Android\Sdk`
   В SDK должны стоять *Platform-Tools*, *Build-Tools*, *Platform* и *Command-line Tools (latest)* (Android Studio → SDK Manager).
3. **Debug keystore** Godot создаёт сам при первом экспорте. Для публикации в Google Play создайте свой
   release-keystore (`keytool -genkeypair -v -keystore release.keystore -alias scootergame -keyalg RSA -keysize 2048 -validity 10000`)
   и укажите его в пресете *Android → Keystore → Release*.

Сборка:
- **Быстрый запуск на телефоне**: включите на телефоне *Режим разработчика → Отладка по USB*, подключите кабель —
  в правом верхнем углу редактора появится значок Android; нажмите его, игра установится и запустится.
- **APK-файл**: *Project → Export… → Android → Export Project* → `build/android/Scootergame.apk`
  (галочка *Export With Debug* — для теста). Установить: `adb install -r build/android/Scootergame.apk`
  или скопировать APK на телефон.
- **Для Google Play** нужен AAB: в пресете включите *Gradle Build → Use Gradle Build* и *Export Format = AAB*
  (потребуется *Project → Install Android Build Template*).

Имя пакета: `com.scootergame.app` (пресет *Android → Package → Unique Name*) — смените на своё до публикации.

## 3. Сборка для iOS

iOS собирается **только на Mac** с Xcode (ограничение Apple).
1. Скопируйте папку `godot/` на Mac, установите Godot 4.8 для macOS и шаблоны экспорта (как в п. 2.1).
2. Установите Xcode, войдите в Apple ID (*Xcode → Settings → Accounts*). Для установки на свой iPhone хватит
   бесплатного аккаунта; для App Store нужен Apple Developer Program.
3. В Godot: *Project → Export… → iOS* — заполните `App Store Team ID` (10 символов, из developer.apple.com → Membership)
   и `Bundle Identifier` (сейчас `com.scootergame.app`, должен быть уникальным).
4. *Export Project* → получится Xcode-проект (`build/ios/Scootergame.xcodeproj`).
5. Откройте его в Xcode, подключите iPhone, выберите его как цель и нажмите ▶ Run.
   Для App Store: *Product → Archive → Distribute App*.

## 4. Что где менять

- Игровая логика, баланс, графика — `scripts/game.gd` (разделы подписаны именем исходного JS-файла,
  например `# ===================== logic.js =====================`).
- Тексты и вид меню — `scripts/ui.gd`; звуки и музыка — `scripts/audio.gd`.
- Ориентация экрана: *Project Settings → Display → Window → Handheld → Orientation*
  (сейчас Portrait; HTML-версия умела и ландшафт — можно поставить Sensor).

## 5. Автотест (для разработчика)

```
Godot_v4.8-stable_win64_console.exe --path godot -- --autotest=C:/temp/shots
```
Игра сама стартует, едет ~40 с (через поворот, рынок и слепой поворот), сохраняет скриншоты в указанную папку
и печатает статистику времени кадра (`AUTOTEST ... process_ms avg=... p95=...`).

## 6. Как устроена 3D-версия и что в ней пока не сделано

- **Лайки и монеты.** На дороге собираются лайки (сердечки). Монеты — валюта: за заезд начисляется 1 монета за лайк
  и 1 монета за каждые 25 м (`W3_COIN_M` в `game.gd`). Монеты тратятся в магазине и в гараже (цвета самоката).
- **Дистанция** показывается справа вверху во время заезда и в итогах.
- **Не перенесено в 3D:** перекрёстки с поперечным движением, фермерский рынок и повороты улицы (в логике отключены
  пометками «3D version»), анимация падения из спрайтов, пьяница (вместо него низкое заграждение, которое надо перепрыгнуть).
- Прохожие и бутылки — плоские спрайты, всегда повёрнутые к камере; собака, урна, фонарь, лужа масла и яма собраны из примитивов.
- **Производительность:** на ПК 60 FPS; в эмуляторе Android работает. На реальном телефоне не проверялось.
- Эмодзи рисуются системным шрифтом устройства.
