# Обмен наборами практик

Один процесс Rust обслуживает мобильное API, API редактора и готовую статику React. SQLite встроена в бинарный файл. На VPS не нужны Node.js, отдельная СУБД или Flutter.

## Запуск на компьютере

Из корня репозитория с Rust stable, Node.js 22, npm и OpenSSL выполните команды ниже. При первом запуске Cargo и npm загружают зависимости.

```sh
npm ci --prefix admin
./server/local.sh
```

Откройте [редактор](http://127.0.0.1:8787). При создании локальной БД скрипт создаёт логин `admin`, случайный пароль в `.local/admin-password` и настройки приложения в `.local/mobile.json`. Они остаются на компьютере и исключены из Git. База находится в `.local/sadhana.sqlite`. Для подготовки без запуска используйте `./server/local.sh --init`.

Для второго администратора в Bash выполните следующие команды. Введите пароль длиной от 12 до 256 байт. Указывайте технические логины без электронной почты или имени человека.

```bash
read -rsp 'Пароль: ' new_password
printf '%s\n' "$new_password" | SADHANA_DB="$PWD/.local/sadhana.sqlite" server/target/debug/sadhana-server add-admin editor
unset new_password
```

Для отладки React во втором терминале можно запустить `npm run dev --prefix admin`. Vite проксирует запросы на тот же сервер.

## Телефон и эмулятор

Включите отладку по USB и подключите устройство. При нескольких устройствах укажите `adb -s СЕРИЙНЫЙ_НОМЕР reverse tcp:8787 tcp:8787`. После переподключения повторите проброс порта. На компьютере сервер слушает только loopback.

```sh
adb reverse tcp:8787 tcp:8787
cd android-app
flutter build apk --release --dart-define-from-file=../.local/mobile.json
```

В сборке без настроек сервера доступны локальные наборы и файлы. Сборка для внешнего сервера требует свой JSON с полями `SADHANA_URL` (базовый адрес HTTPS без завершающего слеша) и `SADHANA_APP_KEY` (значение с сервера). По HTTP разрешены только localhost и 127.0.0.1. При замене ключа потребуется обновить конфигурацию сборки.

## Права доступа

- Телефон создаёт UID локально и сохраняет на сервер **частную копию с этим же UID**. Повторная отправка с занятым UID возвращает HTTP 409. Изменять серверную копию можно в редакторе. Код позволяет скачать копию, а вошедшему администратору даёт полные права через «Открыть по UID». Администраторы без кода не видят этот набор в редакторе.
- Набор из редактора изначально частный. Его обычный UID даёт только загрузку. Чтобы дать другому администратору полные права, скопируйте админский UID из окна «Доступ». Админский UID никогда не возвращается мобильным API.
- После получения доступа запись в таблице `editors` сохраняется. Все редакторы могут менять содержимое, делиться доступом, публиковать, снимать с публикации и удалять набор. Сохранение устаревшей версии возвращает HTTP 409.
- Публикация открывает загрузку в приложении по **отдельному публичному коду**. Он не даёт прав редактора и перестаёт работать после снятия с публикации. Прежний частный UID остаётся действительным.
- Скачанные копии обновляются вручную по использованному для загрузки UID. Удаление на сервере не удаляет копии на телефонах. В протоколе нет полей дневника, записей, аудио, расписаний, контактов или идентификаторов устройств. Не вводите личные данные в свободный текст набора.

## Формат и HTTP

[Пример JSON](../examples/strength.json) подходит и для импорта из файла. В версии 1 каждая таблица содержит один массив `fields` и двумерный массив `rows`. Порядок полей фиксирован. В `set` одна строка, пустые описание и ссылка передаются как пустые строки. В `practices` идентификаторы уникальны внутри документа. В `steps` указаны идентификатор составной практики, идентификатор обычной практики с таймером и целое число секунд, кратное 60. Порядок строк определяет порядок этапов, повторы допустимы. На сервере данные сохраняются в столбцы таблиц [sets, practices и steps](src/schema.sql) в одной транзакции.

Если хотя бы у одного этапа настроены собственные тики, используется версия 2. В таблице `steps` добавляется четвёртое поле `tickSeconds`. Значение `null` сохраняет поведение таймера отдельной практики, 0 выключает тики, целое число от 1 до 2147483647 задаёт интервал в секундах. Таблица `step_ticks` хранит настройки по позиции этапа, поэтому у повторов могут быть разные интервалы. При скачивании клиент указывает `maxVersion` со значением 2. Если поле пропущено, сервер отдаёт версию 1 без индивидуальных интервалов.

Ограничения для одного набора составляют 512 КиБ распакованного JSON, 500 практик, 500 этапов в одной практике, 200 знаков в названиях, 4000 в описании и 2048 в ссылке. Телефон отправляет наборы с `Content-Encoding: gzip`. Редактор сжимает их в браузерах с CompressionStream. Сервер поддерживает ответы gzip по `Accept-Encoding`.

| Метод и путь | Данные |
|---|---|
| POST /api/mobile/sets | uid (48 строчных шестнадцатеричных символов) и document → тот же UID. Для старых версий поддерживается табличный документ без обёртки → новый UID |
| GET /api/mobile/sets?offset=0 | До 50 публичных наборов с полями uid, name, description, count |
| POST /api/mobile/download | Объект с полем uid и необязательным maxVersion → табличный документ |
| POST /api/admin/login | login и password → сессионная cookie |
| POST /api/admin/logout | Закрыть сессию |
| POST /api/admin/claim | uid → id доступного набора |
| GET /api/admin/sets | Логин и список доступных наборов |
| POST /api/admin/sets | Табличный документ → id нового частного набора |
| GET /api/admin/sets/{id} | Данные, коды доступа и ревизия |
| PUT /api/admin/sets/{id} | revision, public и document |
| DELETE /api/admin/sets/{id} | revision |

Мобильные запросы передают `X-App-Key`. Этот фильтр не доказывает подлинность APK, ключ можно извлечь из сборки. Для дополнительной проверки приложения при распространении через Google Play можно подключить [Play Integrity](https://developer.android.com/google/play/integrity/overview). В этой версии нет авторизации владельцев телефонов. Сервер не сохраняет IP-адреса. Для небольшого сервера действуют общие лимиты за минуту в 600 мобильных обращений, 30 загрузок на сервер и 20 попыток входа. За раз выполняется одна проверка пароля Argon2id.

Админка использует `X-Admin: 1` и HttpOnly cookie с SameSite=Strict на 8 часов. Запросы с других источников через CORS не разрешены. В SQLite хранятся хеши паролей и токенов. Берегите БД и резервные копии, они содержат коды доступа к наборам.

## Сборка и развёртывание

```sh
npm ci --prefix admin
npm run build --prefix admin
cargo build --manifest-path server/Cargo.toml --release --locked
```

На совместимый VPS перенесите `server/target/release/sadhana-server` и `admin/dist`. Запускайте от отдельного пользователя. Задайте переменные окружения `SADHANA_DB` (путь к БД вне каталога статики), `SADHANA_STATIC` (путь к dist) и `SADHANA_APP_KEY` (например, результат `openssl rand -hex 32`). Для первого входа создайте администратора командой `sadhana-server add-admin admin` с паролем из стандартного ввода. Запустите бинарный файл без аргументов. По умолчанию `SADHANA_BIND=127.0.0.1:8787`. Для внешней сети используйте встроенный HTTPS или TLS на входном прокси. Не открывайте HTTP-порт наружу. Оставьте `SADHANA_LOCAL_HTTP` неопределённой, чтобы cookie передавалась только по HTTPS. Исключите запись IP, тел запросов и ключей в журналы прокси.

### Служба на trainer.havus.online

[Редактор и API](https://trainer.havus.online:8443/) обслуживает [sadhana.service](deploy/sadhana.service) на порту 8443. Процесс работает от системного пользователя `sadhana`. Двоичный файл и статика находятся в `/opt/sadhana`, база в `/var/lib/sadhana/sadhana.sqlite`, ключ приложения в `/etc/sadhana/server.env` с правами 0600. Не заменяйте базу и ключ при обновлении файлов программы.

При заданных `SADHANA_TLS_CERT` и `SADHANA_TLS_KEY` сервер сам обслуживает HTTPS. В службе systemd передаёт сертификат и приватный ключ через LoadCredential. После обновления сертификата [обработчик Certbot](deploy/renew-sadhana) из `/etc/letsencrypt/renewal-hooks/deploy/sadhana` перезапускает активную службу для чтения новых файлов.

```sh
systemctl status sadhana.service
systemctl show sadhana.service -p MemoryCurrent -p MainPID -p NRestarts
journalctl -u sadhana.service -n 50 --no-pager
free -h
df -h /var/lib/sadhana
```

Для сборки APK с подключением к VPS укажите в `.local/trainer.havus.online/mobile.json` адрес `"SADHANA_URL": "https://trainer.havus.online:8443"` и ключ `SADHANA_APP_KEY` с VPS. Из `android-app` выполните `flutter build apk --release --target-platform android-arm64 --dart-define-from-file=../.local/trainer.havus.online/mobile.json`. Файлы конфигурации и пароли исключены из Git.

### Настройка сертификата на VPS

Для Sadhana выпущен отдельный сертификат на два имени. Прежний адрес `vpn.havus.ru` нужен для уже установленных APK. Для автоматического продления оба имени должны указывать на VPS, а порт 80 должен быть свободен и доступен из интернета. Продление запускает `certbot.timer`.

Для первичной настройки на новом VPS с установленным Certbot используйте следующую команду. Если порт 80 занят веб-сервером, используйте его плагин Certbot или `--webroot`. Если порт закрыт, подойдёт [проверка DNS-01](https://letsencrypt.org/ru/docs/challenge-types/).

```sh
sudo certbot certonly --standalone --cert-name trainer.havus.online -d trainer.havus.online -d vpn.havus.ru
```

После выпуска сертификата скопируйте на VPS оба файла из `server/deploy` и выполните из каталога с этими файлами следующие команды. Проверьте, что для [Certbot](https://eff-certbot.readthedocs.io/en/stable/using.html#renewing-certificates) включено автоматическое продление.

```sh
sudo install -m 0644 sadhana.service /etc/systemd/system/sadhana.service
sudo install -Dm 0755 renew-sadhana /etc/letsencrypt/renewal-hooks/deploy/sadhana
sudo systemctl daemon-reload
sudo systemctl restart sadhana.service
curl -fsSI https://trainer.havus.online:8443/
sudo certbot renew --cert-name trainer.havus.online --dry-run
```

## Проверка

```sh
npm test --prefix admin
cargo test --manifest-path server/Cargo.toml --locked
cargo clippy --manifest-path server/Cargo.toml --all-targets -- -D warnings
cd android-app
flutter analyze --no-fatal-infos
flutter test
```

Для сквозного теста используйте тестовую БД. Команда из `android-app` создаёт одну частную копию встроенного каталога и скачивает её по UID. Если есть публичные наборы, проверяется и загрузка первого из них.

```sh
flutter test --dart-define-from-file=../.local/mobile.json integration/set_server_test.dart
```
