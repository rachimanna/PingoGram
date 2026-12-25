# PingoGram

Неофициальный клиент Telegram для iPhone. Основан на [Telegram для iOS](https://github.com/TelegramMessenger/Telegram-iOS), версия указана в `TELEGRAM_VERSION`.

## Что где лежит

- `core/`: логика функций PingoGram на Rust, с тестами
- `overlay/`: наши файлы и правки поверх исходников Telegram
- `ci/`, `.github/workflows/`: сборка на серверах GitHub

## Как собрать

1. Получите `api_id` и `api_hash` на [my.telegram.org](https://my.telegram.org).
2. Добавьте их в Settings → Secrets and variables → Actions под именами `TG_API_ID` и `TG_API_HASH`.
3. Откройте Actions → Build PingoGram → Run workflow.

Готовые файлы появятся в Releases: `PingoGram.ipa` для ESign, Scarlet, AltStore и SideStore, `PingoGram.tipa` для TrollStore.

## Чего нет в такой установке

Приложение подписывает не Apple, поэтому в сборке нет виджетов, кнопки «Поделиться» из других приложений, Siri и iCloud. Уведомления при закрытом приложении, скорее всего, приходить не будут.

## Авторы и лицензии

- Код: GNU GPL версии 2 или новее, как у Telegram для iOS
- 3D-модель пингвина: «African penguin (Spheniscus demersus) Low poly», автор Major, CC Attribution, [Sketchfab](https://sketchfab.com/3d-models/9e59070815fe451d93398e2ebdb9bb92)
