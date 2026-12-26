// How people install. When the signed build is ready, put the address of its manifest here:
// then the button asks iPhone to install at once. Until then it offers the other ways.
const MANIFEST = '';
const FILE = 'https://github.com/rachimanna/PingoGram/releases/latest/download/PingoGram.ipa';
const TIPA = FILE.replace('.ipa', '.tipa');
const WAYS = [['ESign', 'esign://install?url=' + FILE], ['Scarlet', 'scarlet://install=' + FILE], ['AltStore', 'altstore://install?url=' + FILE],
  ['SideStore', 'sidestore://install?url=' + FILE], ['TrollStore', 'apple-magnifier://install?url=' + TIPA], ['Скачать файл', FILE]];

const $ = s => document.querySelector(s), all = s => document.querySelectorAll(s);
const calm = matchMedia('(prefers-reduced-motion:reduce)').matches;

// Install
const isPhone = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
if (!isPhone) {
  $('#where').textContent = 'Сейчас вы не на iPhone. Отправьте себе ссылку на эту страницу и откройте её там.';
  $('#ways-note').textContent = 'Эти кнопки сработают на iPhone. Здесь можно скачать файл или скопировать ссылку.';
}
$('#ways-list').innerHTML = WAYS.map(([name, link]) => `<a href="${link}">${name}</a>`).join('');
for (const b of all('[data-install]')) b.onclick = () => {
  if (MANIFEST && isPhone) location.href = 'itms-services://?action=download-manifest&url=' + encodeURIComponent(MANIFEST);
  else $('#ways').showModal();
};
$('#ways').onclick = e => { if (e.target === e.currentTarget) e.currentTarget.close(); };
$('#copy').onclick = async e => {
  const b = e.currentTarget;
  try { await navigator.clipboard.writeText(FILE); b.textContent = 'Ссылка скопирована'; } catch { b.textContent = FILE; b.style.overflowWrap = 'anywhere'; }
};

// The deleted message
const gone = $('#gone'), erase = $('#erase');
function wipe(on) {
  gone.classList.toggle('on', on);
  gone.querySelector('small').textContent = on ? 'удалено, но видно вам' : '';
  erase.textContent = on ? 'Вернуть как было' : 'Удалить сообщение Лены';
}
let touched = false;
erase.onclick = () => { touched = true; wipe(!gone.classList.contains('on')); };
setTimeout(() => touched || wipe(true), calm ? 0 : 1600);

// Voices
const VOICES = [
  ['Женские', [['alina', 'Алина', 'мягкий'], ['vera', 'Вера', 'низкий'], ['sonya', 'Соня', 'звонкий']]],
  ['Мужские', [['maxim', 'Максим', 'ровный'], ['boris', 'Борис', 'бас'], ['timur', 'Тимур', 'молодой']]],
  ['Дети и пожилые', [['malysh', 'Малыш', 'тонкий'], ['babushka', 'Бабушка', 'с дрожью'], ['dedushka', 'Дедушка', 'неторопливый']]],
  ['Персонажи', [['geliy', 'Гелий', 'из шарика'], ['monstr', 'Монстр', 'рычит'], ['demon', 'Демон', 'из глубины'], ['robot', 'Робот', 'железный'], ['prishelec', 'Пришелец', 'не отсюда'], ['racia', 'Рация', 'с помехами']]]];
$('#groups').innerHTML = VOICES.map(([title, list]) => `<div><h3>${title}</h3><div>${list.map(([id, name, how]) =>
  `<button class="v" data-v="${id}" aria-pressed="false"><svg viewBox="0 0 38 38" aria-hidden="true"><path class="play" d="M14 10.5v17a1 1 0 0 0 1.5.9l13.500-8.500a1 1 0 0 0 0-1.700L15.500 9.600a1 1 0 0 0-1.500.9z"/><path class="stop" d="M12 11h5v16h-5zM21 11h5v16h-5z"/></svg><div><b>${name}</b><span>${how}</span></div><i></i></button>`).join('')}</div></div>`).join('');
const audio = new Audio();
audio.preload = 'none';
let now = null;
function quiet() { if (now) { now.classList.remove('on'); now.ariaPressed = 'false'; now.lastChild.style.transform = ''; now = null; } audio.pause(); }
function bar() { if (now) { now.lastChild.style.transform = `scaleX(${audio.currentTime / audio.duration || 0})`; requestAnimationFrame(bar); } }
$('#groups').onclick = e => {
  const b = e.target.closest('.v');
  if (!b) return;
  const again = b === now;
  quiet();
  if (again) return;
  now = b; b.classList.add('on'); b.ariaPressed = 'true';
  audio.src = `voice/pingo-voice-${b.dataset.v}.mp3`;
  audio.play().then(bar, () => { if (now === b) { quiet(); b.querySelector('span').textContent = 'не загрузился, нажмите ещё раз'; } });
};
audio.onended = quiet;

// Icons
const ICONS = [['penguin', 'с пингвином'], ['black', 'чёрный'], ['white', 'белый'], ['aurora', 'с сиянием'], ['forest', 'с лесом'], ['sunset', 'с закатом']];
$('#icons').innerHTML = ICONS.map(([id, name], i) => `<button role="radio" aria-checked="${!i}" aria-label="Значок ${name}" data-i="${i}"><img src="img/${id}.png" alt=""></button>`).join('');
$('#icons').onclick = e => {
  const b = e.target.closest('button');
  if (!b) return;
  for (const o of b.parentNode.children) o.ariaChecked = String(o === b);
  const [id, name] = ICONS[b.dataset.i];
  $('#icon').src = `img/${id}.png`; $('#icon').alt = 'Значок ' + name;
};

// Pingo. Poses in the picture: stands 0, skates 1-7, hops 8-15, blinks 16-25. He faces right.
class Pingo {
  constructor(el, room) { this.el = el; this.room = room; this.x = 0; this.way = 1; this.plan(); this.last = 0; this.seen = false;
    new IntersectionObserver(([e]) => { this.seen = e.isIntersecting; if (this.seen && !calm) wake(); }).observe(el);
    this.draw(0); }
  range() { return this.room ? Math.max(0, this.room.clientWidth - this.el.offsetWidth - 16) : 0; }
  plan(move) { this.move = move || (Math.random() < .6 && this.room ? 'skate' : Math.random() < .4 ? 'hop' : 'rest'); this.step = 0; }
  tick(t, dt) {
    if (this.move === 'skate') {
      this.x += this.way * dt * .07 * (this.el.offsetWidth / 84);
      const most = this.range();
      if (this.x > most) { this.x = most; this.way = -1; } if (this.x < 0) { this.x = 0; this.way = 1; }
      this.place();
    }
    if (t - this.last < 110) return;
    this.last = t;
    const [from, count, long] = { skate: [1, 7, 42], hop: [8, 8, 8], rest: [16, 10, 20] }[this.move];
    this.draw(from + this.step % count);
    if (++this.step >= long) this.plan(this.room ? undefined : this.move === 'hop' ? 'rest' : 'hop');
  }
  draw(i) { this.el.style.backgroundPositionX = -i * this.el.offsetWidth + 'px'; }
  place() { this.el.style.transform = `translateX(${this.x.toFixed(1)}px) scaleX(${this.way})`; }
}
$('.skate').style.right = 'auto'; $('.skate').style.left = '8px';
const pets = [new Pingo($('.skate'), $('.field')), new Pingo($('.rink .pingo'), $('.rink')), new Pingo($('.hop'))];
let awake = false, before = 0;
function wake() { if (!awake) { awake = true; before = performance.now(); requestAnimationFrame(live); } }
function live(t) {
  const seen = pets.filter(p => p.seen);
  if (!seen.length) { awake = false; return; }
  for (const p of seen) p.tick(t, Math.min(50, t - before));
  before = t; requestAnimationFrame(live);
}
pets[1].x = pets[1].range() / 2; pets[1].place();
$('#rink').onclick = () => { if (!calm) pets[1].plan('hop'); };
