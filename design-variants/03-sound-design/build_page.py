"""Builds index.html: a listening page with every sound embedded."""
import base64
import html
import json
import os

ROOT = os.path.dirname(os.path.abspath(__file__))


def data(path):
    return 'data:audio/wav;base64,' + base64.b64encode(open(path, 'rb').read()).decode()


FINISH = [
    ('singing_bowl', 'bowl', 'Поющая чаша', 'Поющая чаша',
     'Один удар колотушкой, чистый низкий тон и долгое затухание. Звук по умолчанию для окончания практики.'),
    ('gong', 'gong', 'Мягкий гонг', 'Мягкий гонг',
     'Маленький гонг, мягкая колотушка: тёплый удар и мерцающий хвост.'),
    ('bell', 'tingsha', 'Колокольчик', 'Тингша',
     'Две тибетские тарелочки касаются друг друга: чистый звон, хорошо слышен из другой комнаты.'),
    ('bamboo', 'bamboo', 'Бамбуковые трубочки', 'Бамбуковые трубочки',
     'Деревянные трубочки, тронутые рукой: несколько полых тёплых стуков, около трёх секунд.'),
    ('kalimba', 'kalimba', 'Калимба', 'Калимба',
     'Мягкий щипок язычка, деревянный резонанс.'),
]
TICKS = [
    ('wood', 'wood', 'Деревянный стук', 'Деревянный стук',
     'Короткий сухой стук войлочной палочкой по деревянному брусочку. Самый незаметный.'),
    ('soft_bell', 'softbell', 'Тихий колокольчик', 'Тихий колокольчик',
     'A: крошечный ручной колокольчик. B: короткий звон тингши, в пару к звуку окончания.'),
    ('rustle', 'paper', 'Мягкий шорох', 'Шорох бумаги',
     'Лёгкое касание листа плотной крафт-бумаги, в пару к визуальному стилю.'),
    ('marimba', 'marimba', 'Мягкая маримба', 'Мягкая маримба',
     'Одна низкая мягкая нота, почти без атаки.'),
    ('glass', 'drop', 'Стеклянный звон', 'Капля',
     'Капля в керамическую пиалу с водой: круглый мягкий звук вместо резкого стекла.'),
]


UI = [
    ('tap', 'Нажатие', 'Любая кнопка, строка списка, вкладка, переключатель: кончик пальца по плотной крафт-бумаге. Самый тихий и короткий.'),
    ('check', 'Отметка практики', 'Запись сохранена: галочка карандашом, два штриха.'),
    ('save', 'Сохранение', 'Практика, будильник, резервная копия: маленький штамп по бумаге.'),
    ('delete', 'Удаление', 'Запись или будильник удалены: лист смяли в руке.'),
    ('start', 'Старт таймера', 'Стук по деревянному брусочку и крошечный колокольчик.'),
    ('error', 'Ошибка', 'Не удалось сохранить: глухой стук по деревянной коробке.'),
]


def ui_rows():
    out = []
    for key, name, note in UI:
        cells = []
        for take in 'ab':
            path = os.path.join(ROOT, 'ui', f'{key}_{take}.wav')
            if not os.path.exists(path):
                continue
            label = 'Вариант A, уже в приложении' if take == 'a' else 'Вариант B'
            cells.append(f'<figure class="new"><figcaption>{label}</figcaption>'
                         f'<audio controls preload="none" src="{data(path)}"></audio></figure>')
        out.append(f'''<section class="row ui">
<div class="what"><h3>{html.escape(name)}</h3><p>{html.escape(note)}</p></div>
{''.join(cells)}
</section>''')
    return '\n'.join(out)


def rows(items, prefix):
    out = []
    for app_id, new_id, old_name, new_name, note in items:
        old = os.path.join(ROOT, 'old', f'{prefix}_{app_id}.wav')
        a = os.path.join(ROOT, 'new', f'{new_id}_a.wav')
        b = os.path.join(ROOT, 'new', f'{new_id}_b.wav')
        renamed = '' if old_name == new_name else f'<span class="was">было «{html.escape(old_name)}»</span>'
        out.append(f'''<section class="row">
<div class="what"><h3>{html.escape(new_name)}</h3>{renamed}<p>{html.escape(note)}</p></div>
<figure><figcaption>Сейчас</figcaption><audio controls preload="none" src="{data(old)}"></audio></figure>
<figure class="new"><figcaption>Вариант A</figcaption><audio controls preload="none" src="{data(a)}"></audio></figure>
<figure class="new"><figcaption>Вариант B</figcaption><audio controls preload="none" src="{data(b)}"></audio></figure>
</section>''')
    return '\n'.join(out)


page = f'''<!DOCTYPE html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Sadhana: саунддизайн</title>
<meta name="claude:search" content="Страница для прослушивания звуков Android-приложения Sadhana: текущие звуки окончания практики и интервальных тиков рядом с двумя новыми вариантами каждого. Нейтральная серая страница с аудиоплеерами и короткой концепцией звукового стиля.">
<style>
:root{{color-scheme:light dark;--bg:light-dark(#f3f3f1,#161616);--card:light-dark(#fff,#212121);--ink:light-dark(#1c1c1c,#ececec);--soft:light-dark(#5f5f5c,#a3a3a0);--line:light-dark(#dcdcd8,#353535);--accent:light-dark(#a34b26,#e0875c)}}
:root[data-theme=light]{{color-scheme:light}}:root[data-theme=dark]{{color-scheme:dark}}
*{{box-sizing:border-box;min-width:0}}
body{{margin:0;background:var(--bg);color:var(--ink);font:16px/1.55 system-ui,sans-serif}}
.wrap{{max-width:1100px;margin:0 auto;padding:32px 16px 48px}}
h1{{font-size:clamp(30px,5vw,44px);line-height:1.08;margin:0 0 10px}}
h2{{font-size:24px;margin:36px 0 6px}}
h3{{font-size:17px;margin:0 0 4px}}
.lead{{color:var(--soft);max-width:70ch;margin:0}}
.rules{{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,230px),1fr));gap:12px;margin-top:20px}}
.rules div{{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:12px 14px;color:var(--soft);font-size:15px}}
.rules b{{display:block;color:var(--ink)}}
.row{{display:grid;grid-template-columns:minmax(0,1.3fr) repeat(3,minmax(0,1fr));gap:12px;align-items:center;background:var(--card);border:1px solid var(--line);border-radius:12px;padding:14px;margin-top:10px}}
.what p{{margin:0;color:var(--soft);font-size:14px}}
.was{{display:inline-block;font-size:12px;color:var(--accent);margin-bottom:4px}}
figure{{margin:0}}
figcaption{{font-size:12px;font-weight:700;color:var(--soft);margin-bottom:4px}}
figure.new figcaption{{color:var(--accent)}}
audio{{width:100%;height:40px}}
.note{{color:var(--soft);font-size:14px;margin-top:28px}}
.row.ui{{grid-template-columns:minmax(0,1.3fr) repeat(2,minmax(0,1fr))}}
@media(max-width:760px){{.row,.row.ui{{grid-template-columns:1fr}}}}
</style>
</head>
<body><div class="wrap">
<h1>Как звучит Sadhana</h1>
<p class="lead">Звуки — продолжение крафтового стиля: бумага, карандаш, дерево, латунь. Мягкая атака, ничего электронного и резкого. Все звуки сделаны в Magnific и обработаны. Звуки интерфейса уже стоят в приложении (вариант A), их можно выключить в «Ещё → Звуки». Если B нравится больше или что-то надо переделать, скажите.</p>
<div class="rules">
<div><b>Окончание практики</b>Звучит в конце таймера и в «Сигнале пробуждения»; в будильниках практик тот же звук повторяется по кругу, поэтому у всех ровный хвост до тишины.</div>
<div><b>Интервальные тики</b>Короткие, тише окончания (как и сейчас), чтобы не выдёргивать из практики.</div>
<div><b>Та же громкость</b>Новые звуки выровнены по воспринимаемой громкости нынешних: окончания между собой, тики между собой. Бамбук по замеру тише примерно на 6 дБ, калимба и тингша на 2–3 дБ: это короткие удары, поднимать их сильнее значит сплющить атаку.</div>
<div><b>Звуки интерфейса тихие</b>Нажатие заметно тише тика таймера, отметка и удаление чуть громче нажатия. Они следуют за беззвучным режимом и громкостью системы и заменяют системный щелчок Android, а не звучат вместе с ним.</div>
</div>
<h2>Звуки интерфейса</h2>
{ui_rows()}
<h2>Сигналы таймера: окончание и будильники</h2>
<p class="note">Необязательная часть: новые варианты нынешних звуков таймера. В приложение не поставлены.</p>
{rows(FINISH, 'finish')}
<h2>Интервальные тики</h2>
{rows(TICKS, 'tick')}
<p class="note">Форматы как у приложения: окончания WAV 24 кГц моно, тики WAV 16 кГц моно. Идентификаторы звуков остаются прежними, поэтому выбор пользователя в настройках и в резервной копии сохранится.</p>
</div></body></html>
'''
open(os.path.join(ROOT, 'index.html'), 'w', encoding='utf-8').write(page)
print(len(page) // 1024, 'KB')
