# 02 · Kraft paper

Крафтовый редизайн, 13.12.2026: бумажный фон, кремовые карточки с неровными рамками «от руки», рукописные заголовки и рисованные иконки. Структура экранов та же, что в [01-ui-refresh](../01-ui-refresh/). Откройте [index.html](index.html) (или самостоятельный [sadhana-kraft-comparison.html](sadhana-kraft-comparison.html), в нём все картинки внутри, его можно переслать одним файлом): 11 экранов «до», «после» и «после, тёмная тема».

- Иконки (29 шт.) в рисованной стилистике, одной толщины линии: рисунки из Magnific переведены в SVG по средней линии (скрипт `tools/centerline.py raw.jpg out.svg`: бинаризация → утончение Чжана–Суэня → трассировка → сглаживание; stroke-width 1.7 на сетке 24, round caps; проверка набора — `tools/render_iconset_test.dart`). Лежат в `icons/` и в `android-app/assets/doodles/`, в приложении рисуются через flutter_svg и красятся цветом темы. Текстура бумаги тоже из Magnific.
- Шрифты: Caveat (заголовки) и Lora (текст), OFL, вшиты в `android-app/assets/fonts`.
- Код: `android-app/lib/craft.dart` (SketchBorder, Doodle, Paper, палитра Kraft), тема и общие виджеты в `lib/ui.dart`.
- Картинки отрисованы тестом `render_shots_test.dart`: скопируйте его в `android-app/test/` и запустите `flutter test test/render_shots_test.dart --update-goldens` (для тёмной темы с переменной `SHOTS_DARK=1`).
- Опубликованная копия страницы: https://claude.ai/artifact/WT7Q8dQYcDVBHWbkoNV4Kb
