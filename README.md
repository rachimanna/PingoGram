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

## Сайт

Страница, файл сборки и списки для установщиков лежат на https://rachimanna.github.io/PingoGram/. Чтобы сайт заработал, один раз включите его: Settings → Pages → Source: GitHub Actions. После каждой сборки он обновляется сам.

## Дата создания аккаунта

Telegram не сообщает её обо всех, поэтому PingoGram считает её по номеру аккаунта. У половины проверенных аккаунтов ошибка около месяца, у девяти из десяти до четырёх. Если дату прислал сам Telegram, показывается она.

## Значок в профиле

PingoGram добавляет в конец «О себе» три невидимых символа. По ним другие пользователи PingoGram видят значок пингвина рядом с именем. Текст «О себе» не меняется. Если для символов нет места или «О себе» скрыто настройками приватности, значка не будет. После удаления PingoGram символы остаются, пока «О себе» не сохранят заново в другом приложении без них.

## Смена голоса

Шестнадцать голосов для звонков, голосовых чатов, голосовых сообщений и кружков. Всё считается на телефоне, в сеть ничего не уходит. Живым голосам нужна iOS 16 и достаточно быстрый процессор; на старых телефонах вместо них меняется только высота. Собеседник слышит вас в звонке примерно на треть секунды позже.

## Чего нет в такой установке

Приложение подписывает не Apple, поэтому в сборке нет виджетов, кнопки «Поделиться» из других приложений, Siri и iCloud. Уведомления при закрытом приложении, скорее всего, приходить не будут.

## Авторы и лицензии

- Код: GNU GPL версии 2 или новее, как у Telegram для iOS
- 3D-модель пингвина: «African penguin (Spheniscus demersus) Low poly», автор Major, CC Attribution, [Sketchfab](https://sketchfab.com/3d-models/9e59070815fe451d93398e2ebdb9bb92). Добавлены шапка и шарф
- Фотографии, все CC0, с Wikimedia Commons:
  - северное сияние: Vincent Guth, [фото](https://commons.wikimedia.org/wiki/File:Polar_lights_over_dark_trees_(Unsplash).jpg)
  - гора: Sam Ferrara, [фото](https://commons.wikimedia.org/wiki/File:Matterhorn_sunset_2016_(Unsplash).jpg)
  - лес: Thomas Griesbeck, [фото](https://commons.wikimedia.org/wiki/File:Heavy_fog_above_a_forest_(Unsplash).jpg)
  - море: Kamil Manka, [фото](https://commons.wikimedia.org/wiki/File:Ocean_waves_at_Karwia_beach_(Unsplash).jpg)
  - озеро: Braxton Stuntz, [фото](https://commons.wikimedia.org/wiki/File:Ripples_on_a_mountain_lake_(Unsplash).jpg)
  - зимний фон настроек: Michael Hacker, [фото](https://commons.wikimedia.org/wiki/File:Postalm_-_Austria_(Unsplash).jpg)
- Живые голоса: модель [OpenVoice V2](https://github.com/myshell-ai/OpenVoice), MyShell, лицензия MIT. Уменьшена и переведена в формат Apple
- Образцы живых голосов: дикторы из набора [LibriTTS-R](https://www.openslr.org/141/), CC BY 4.0. Аниме: тембр голоса из [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M), Apache 2.0
- Примеры голосов в списке: прочитаны голосом denis из [Piper](https://github.com/rhasspy/piper), CC0, и изменены этим же движком
- Примерная дата создания аккаунта: данные [telegram-id-age](https://github.com/jobians/telegram-id-age), лицензия MIT
- Снежинки: микрофотографии Уилсона Бентли, общественное достояние
