// How people install. When the signed build is ready, put the address of its manifest here:
// then the button asks iPhone to install at once. Until then it offers the other ways.
const MANIFEST = '';
const FILE = new URL('PingoGram.ipa', location.href).href;
const WAYS = [['ESign', 'esign://install?url=' + FILE], ['Scarlet', 'scarlet://install=' + FILE], ['AltStore', 'altstore://install?url=' + FILE],
  ['SideStore', 'sidestore://install?url=' + FILE], ['TrollStore', 'apple-magnifier://install?url=' + FILE], ['Скачать файл', FILE]];

const $ = s => document.querySelector(s), all = s => [...document.querySelectorAll(s)];
const moves = document.documentElement.classList.contains('moves');
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v)), smooth = v => (v = clamp(v), v * v * (3 - 2 * v));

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

// The iPhone turning around: 60 pictures, six degrees apart, and where the corners of its screen are in each.
const QUADS = [[52.1,48,467.9,48,467.9,952,52.1,952],[51.6,44.3,465.6,51,469.7,945.9,56.8,957.3],[53.4,40.7,461.2,53.5,469,939.5,63.9,962.6],[57.7,37.5,454.9,55.6,465.9,932.8,73.3,968],[64.6,34.5,446.9,57.3,460.5,926,84.7,973.2],[74.2,32,437.4,58.6,452.7,919.1,98.1,978.3],[86.6,29.9,426.4,59.4,442.7,912.1,113.3,983.2],[101.6,28.4,414.2,59.9,430.8,905.2,130,987.7],[119.2,27.4,400.9,60,416.9,898.4,147.9,991.8],[139.2,26.9,386.6,59.8,401.4,891.9,166.9,995.5],[161.4,26.9,371.4,59.4,384.5,885.7,186.8,998.5],[185.5,27.4,355.5,58.7,366.2,880,207.2,1001],[211.1,28.2,339,57.9,347,874.9,227.9,1002.7],[237.7,29.4,321.9,57,326.9,870.4,248.8,1003.8],[264.9,30.8,304.4,56,306.2,866.7,269.6,1004],[292.2,32.3,286.6,55,285.1,863.8,290.1,1003.5],[319,33.9,268.5,54.1,263.9,861.8,310,1002.2],[344.8,35.5,250.3,53.2,242.9,860.7,329.3,1000.1],[369.3,37,232,52.4,222.1,860.7,347.7,997.3],[391.9,38.4,213.7,51.8,201.8,861.6,365.3,993.7],[412.4,39.6,195.5,51.2,182.2,863.6,381.7,989.4],[430.4,40.7,177.6,50.8,163.5,866.5,396.9,984.4],[445.7,41.7,160.1,50.5,145.9,870.4,410.6,978.9],[458.1,42.6,143.1,50.3,129.6,875.2,422.9,972.9],[467.6,43.4,126.8,50.3,114.7,880.7,433.5,966.5],[474.2,44.1,111.3,50.2,101.4,887,442.4,959.7],[477.8,44.9,96.9,50.2,89.8,893.9,449.4,952.8],[478.7,45.8,83.7,50.1,80.1,901.3,454.4,945.7],[476.9,46.8,72,50,72.3,909.1,457.4,938.7],[472.7,47.9,62,49.7,66.6,917.1,458.3,931.8],[466.1,49.2,53.9,49.2,62.9,925.2,457.1,925.2],[458,49.7,47.3,47.9,61.7,931.8,453.4,917.1],[448,50,43.1,46.8,62.6,938.7,447.7,909.1],[436.3,50.1,41.3,45.8,65.6,945.7,439.9,901.3],[423.1,50.2,42.2,44.9,70.6,952.8,430.2,893.9],[408.7,50.2,45.8,44.1,77.6,959.7,418.6,887],[393.2,50.3,52.4,43.4,86.5,966.5,405.3,880.7],[376.9,50.3,61.9,42.6,97.1,972.9,390.4,875.2],[359.9,50.5,74.3,41.7,109.4,978.9,374.1,870.4],[342.4,50.8,89.6,40.7,123.1,984.4,356.5,866.5],[324.5,51.2,107.6,39.6,138.3,989.4,337.8,863.6],[306.3,51.8,128.1,38.4,154.7,993.7,318.2,861.6],[288,52.4,150.7,37,172.3,997.3,297.9,860.7],[269.7,53.2,175.2,35.5,190.7,1000.1,277.1,860.7],[251.5,54.1,201,33.9,210,1002.2,256.1,861.8],[233.4,55,227.8,32.3,229.9,1003.5,234.9,863.8],[215.6,56,255.1,30.8,250.4,1004,213.8,866.7],[198.1,57,282.3,29.4,271.2,1003.8,193.1,870.4],[181,57.9,308.9,28.2,292.1,1002.7,173,874.9],[164.5,58.7,334.5,27.4,312.8,1001,153.8,880],[148.6,59.4,358.6,26.9,333.2,998.5,135.5,885.7],[133.4,59.8,380.8,26.9,353.1,995.5,118.6,891.9],[119.1,60,400.8,27.4,372.1,991.8,103.1,898.4],[105.8,59.9,418.4,28.4,390,987.7,89.2,905.2],[93.6,59.4,433.4,29.9,406.7,983.2,77.3,912.1],[82.6,58.6,445.8,32,421.9,978.3,67.3,919.1],[73.1,57.3,455.4,34.5,435.3,973.2,59.5,926],[65.1,55.6,462.3,37.5,446.7,968,54.1,932.8],[58.8,53.5,466.6,40.7,456.1,962.6,51,939.5],[54.4,51,468.4,44.3,463.2,957.3,50.3,945.9]];
const COUNT = QUADS.length, frames = [];
function load(i) {
  if (frames[i]) return;
  const f = frames[i] = new Image();
  f.onload = () => { f.ready = true; for (const p of phones) p.last = -1; ask(); };
  f.decoding = 'async'; f.src = `phone/${i}.webp`;
}
/// The nearest one that is here already.
function nearest(i) {
  for (let d = 0; d <= COUNT / 2; d++) for (const j of [(i + d) % COUNT, (i - d + COUNT) % COUNT]) if (frames[j]?.ready) return j;
  return -1;
}
/// Bends a w x h picture so that its corners get to `q`.
function bend(w, h, q, kx, ky) {
  const [x0, y0, x1, y1, x2, y2, x3, y3] = q.map((v, i) => v * (i % 2 ? ky : kx));
  const dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3, dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3;
  const det = dx1 * dy2 - dx2 * dy1, g = (dx3 * dy2 - dx2 * dy3) / det, i = (dx1 * dy3 - dx3 * dy1) / det;
  return `matrix3d(${[(x1 - x0 + g * x1) / w, (y1 - y0 + g * y1) / w, 0, g / w, (x3 - x0 + i * x3) / h, (y3 - y0 + i * y3) / h, 0, i / h, 0, 0, 1, 0, x0, y0, 0, 1].join()})`;
}
const phones = [];
class Phone {
  constructor(el, screens) {
    this.el = el; this.last = -1;
    this.screens = Object.fromEntries(screens.map((name, i) => { const s = new Image(); s.className = 'screen'; s.alt = el.dataset.alt || ''; if (i) s.loading = 'lazy'; s.src = `img/${name}.webp`; el.append(s); return [name, s]; }));
    this.now = screens[0];
    this.front = new Image(); this.front.className = 'front'; this.front.alt = ''; this.front.src = 'phone/front.webp'; el.append(this.front);
    if (moves) { this.canvas = document.createElement('canvas'); this.canvas.width = 468; this.canvas.height = 900; el.append(this.canvas); this.pen = this.canvas.getContext('2d'); phones.push(this); }
    this.stand();
  }
  size() { this.w = this.el.clientWidth; this.h = this.el.clientHeight; this.last = -1; }
  show(name) { for (const [n, s] of Object.entries(this.screens)) s.classList.toggle('off', n !== name); }
  stand() { this.show(this.now); this.front.classList.remove('off'); this.canvas?.classList.add('off'); for (const s of Object.values(this.screens)) { s.classList.remove('bent'); s.style.transform = ''; } }
  turn(degrees, name) {
    const i = ((Math.round(degrees / 6) % COUNT) + COUNT) % COUNT, f = i ? nearest(i) : 0;
    if (f === this.last && name === this.now) return;
    this.last = f; this.now = name;
    if (f < 1) return this.stand();
    this.pen.clearRect(0, 0, 468, 900); this.pen.drawImage(frames[f], 0, 0);
    this.front.classList.add('off'); this.canvas.classList.remove('off');
    const isFacing = f < 15 || f > 45, s = this.screens[name];
    this.show(isFacing ? name : '');
    if (isFacing) { s.classList.add('bent'); s.style.transform = bend(this.w * .7996, this.h * .904, QUADS[f], this.w / 520, this.h / 1000); }
  }
}

// The story
const steps = all('.step'), stage = $('.stage'), story = $('.story'), hold = $('.hold');
const names = steps.map(s => s.dataset.screen);
let main, small = false, tall = 0, wide = 0, before = 0, where = 0, asked = false;
const day = $('.day'), dark = $('.dark'), gone = $('#gone'), cap = gone.querySelector('.cap'), said = gone.querySelector('small');
if (moves) main = new Phone($('#hero-phone'), [...new Set(names)]);
else for (const s of steps) { const p = document.createElement('div'); p.className = 'iphone'; s.append(p); new Phone(p, [s.dataset.screen]); }
const turning = all('.turns').map(el => ({ el, phone: new Phone(el, [el.dataset.screen]), from: +el.dataset.from, to: +el.dataset.to }));

/// Which way it looks at each step, and where it stands: x in parts of the free width, y in parts of its height, size.
const LOOKS = [[-24, .235, 0, 1], [0, .2, .13, 1.3], [342, -.235, 0, 1], [738, .235, 0, 1], [1062, -.235, 0, 1]];
function tell() {
  const room = story.offsetHeight - tall, u = clamp(where / room) * (steps.length - .75);
  const i = Math.min(steps.length - 1, Math.floor(u)), t = i < steps.length - 1 ? smooth((u - i - .25) / .75) : 0;
  const a = LOOKS[i], b = LOOKS[Math.min(i + 1, LOOKS.length - 1)], mix = k => a[k] + (b[k] - a[k]) * t;
  main.turn(mix(0), t > .5 ? names[i + 1] : names[i]);
  const lift = Math.sin(t * Math.PI) * -.03;
  hold.style.transform = small ? `translate3d(0,${lift * main.h}px,0)`
    : `translate3d(${mix(1) * Math.min(wide, 1380)}px,${(mix(2) + lift) * main.h}px,0) scale(${mix(3)})`;
  steps.forEach((s, n) => {
    const seen = n === i ? 1 - clamp(t / .3) : n === i + 1 ? clamp((t - .7) / .3) : 0, shift = (n === i ? -1 : 1) * (1 - seen) * 28;
    s.style.opacity = seen; s.style.visibility = seen > .01 ? 'visible' : 'hidden';
    s.style.transform = small ? `translate3d(0,${shift}px,0)` : `translate3d(0,calc(-50% + ${shift}px),0)`;
  });
  // The snow lands on the message a little after the message itself.
  const lie = smooth((u - .82) / .25);
  cap.style.opacity = clamp(lie * 3); cap.style.transform = `translate3d(0,${(1 - lie) * -70}px,0)`; said.style.opacity = lie;
  const night = smooth(1 - Math.abs(u - 2) / .55 + .35), high = day.offsetHeight, y = Math.min(small ? .3 : .31, 1 - tall / high) ;
  const down = Math.min(1 - tall / high, y + (small ? .03 : .11)), at = -(y + (down - y) * clamp(where / room)) * 100;
  day.style.transform = dark.style.transform = `translate3d(-50%,${at}%,0)`; dark.style.opacity = night;
}
/// The ones further down turn to the reader as they come up.
function face() {
  for (const t of turning) {
    const box = t.el.getBoundingClientRect();
    if (box.bottom < -200 || box.top > tall + 200) continue;
    const k = smooth((tall - box.top) / (tall * .5 + box.height * .5));
    t.phone.turn(t.from + (t.to - t.from) * k, t.el.dataset.screen);
  }
}
function ask() { if (moves && !asked) { asked = true; requestAnimationFrame(draw); } }
function draw() {
  asked = false;
  // It catches up with the finger instead of jumping.
  const y = scrollY, far = y - where;
  where = Math.abs(far) < .6 || Math.abs(far) > tall * 2 ? y : where + far * .22;
  if (where < story.offsetHeight) tell();
  face();
  if (where !== y) ask();
}
function measure() {
  small = matchMedia('(max-width:860px)').matches; tall = stage.clientHeight; wide = innerWidth;
  for (const p of phones) p.size();
  for (const r of all('.ridge')) ridge(r);
  ask();
}
addEventListener('scroll', () => { ask(); $('header').classList.toggle('out', scrollY > (moves ? story.offsetHeight - tall + 24 : 40)); }, { passive: true });
addEventListener('resize', () => { if (innerWidth !== wide || !small) measure(); });
if (moves) {
  load(56);
  // The rest comes after the page itself: first every fourth, so that a turn is there early.
  const rest = () => { for (const step of [4, 2, navigator.connection?.saveData ? 2 : 1]) for (let i = 0; i < COUNT; i += step) if (i) load(i); };
  document.readyState === 'complete' ? rest() : addEventListener('load', rest);
}

/// The edge of the snow, in the same squares as in the app.
function ridge(svg) {
  const w = svg.clientWidth, h = svg.clientHeight, dot = 4;
  let d = `M0 ${h}`, y = 5, seed = 7;
  const chance = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  for (let x = 0; x < w;) { const run = dot * (3 + Math.floor(chance() * 9)); d += `V${h - 16 - y * dot * .5}H${x += run}`; y = clamp(y + Math.round((chance() - .5) * 4), 1, Math.max(2, (h - 24) / 2)); }
  svg.setAttribute('viewBox', `0 0 ${w} ${h}`); svg.innerHTML = `<path d="${d}V${h}z"/>`;
}

// Snow in the air
const air = $('.flakes');
if (moves) {
  const pen = air.getContext('2d');
  let flakes = [], on = false, last = 0;
  const fit = () => { const k = Math.min(devicePixelRatio, 2); air.width = air.clientWidth * k; air.height = air.clientHeight * k; pen.scale(k, k);
    flakes = Array.from({ length: innerWidth < 861 ? 28 : 60 }, () => ({ x: Math.random() * innerWidth, y: Math.random() * air.clientHeight, s: 2 + Math.floor(Math.random() * 3), v: 16 + Math.random() * 30, p: Math.random() * 6 })); };
  const fall = t => {
    if (!on) return;
    requestAnimationFrame(fall);
    if (t - last < 30) return;
    const dt = Math.min(.1, (t - last) / 1000); last = t;
    pen.clearRect(0, 0, air.clientWidth, air.clientHeight); pen.fillStyle = '#fff';
    for (const f of flakes) { f.y += f.v * dt; if (f.y > air.clientHeight) { f.y = -6; f.x = Math.random() * innerWidth; } pen.globalAlpha = f.s / 5; pen.fillRect(Math.round(f.x + Math.sin(t / 1400 + f.p) * 14), Math.round(f.y), f.s, f.s); }
  };
  fit(); addEventListener('resize', () => innerWidth !== wide && fit());
  new IntersectionObserver(([e]) => { const was = on; on = e.isIntersecting; if (on && !was) requestAnimationFrame(fall); }).observe(air);
}

// Pingo. Poses in the picture: skates 0-7, hops 8-15, rests 16-25, makes and throws a snowball 26-35, the ball 36, it bursts 37-39, walks 40-43.
const POSES = { skate: [0, 8, 40], hop: [8, 8, 8], rest: [16, 10, 20], scoop: [26, 10, 10], walk: [40, 4, 32] };
class Pingo {
  constructor(el, room) {
    this.el = el; this.room = room; this.x = 0; this.way = 1; this.last = 0; this.order = 0; this.balls = []; this.plan('walk');
    new IntersectionObserver(([e]) => { this.seen = e.isIntersecting; if (this.seen && moves) wake(); }).observe(el);
    this.pose(this.el, 16);
  }
  plan(move) { this.move = move || ['scoop', 'rest', 'walk', 'hop', 'walk'][this.order++ % 5]; this.step = 0; }
  throwAt(x) { this.goal = x; if (x != null) this.way = x < this.x + this.el.offsetWidth / 2 ? -1 : 1; this.plan('scoop'); this.place(); }
  tick(t, dt) {
    const k = this.el.offsetWidth / 42, most = Math.max(0, this.room.clientWidth - this.el.offsetWidth - 12);
    if (this.move === 'walk' || this.move === 'skate') {
      this.x += this.way * dt * k * (this.move === 'walk' ? .011 : .04);
      if (this.x > most) { this.x = most; this.way = -1; } if (this.x < 0) { this.x = 0; this.way = 1; }
      this.place();
    }
    for (const b of this.balls) this.fly(b, dt, k);
    this.balls = this.balls.filter(b => b.el.isConnected);
    if (t - this.last < 120) return;
    this.last = t;
    const [from, count, long] = POSES[this.move];
    this.pose(this.el, from + this.step % count);
    if (this.move === 'scoop' && this.step === 7) this.toss(k);
    if (++this.step >= long) this.plan();
  }
  toss(k) {
    const el = this.el.cloneNode(); el.className = this.el.className.replace('walker', '') + ' ball'; this.pose(el, 36); this.el.after(el);
    const from = this.x + this.way * 11 * k, to = this.goal == null ? clamp(from + this.way * (90 + Math.random() * 60) * k, -8 * k, this.room.clientWidth - 34 * k) : this.goal - 21 * k;
    this.balls.push({ el, from, to, t: 0, long: 420 + Math.abs(to - from) / k * 1.600 }); this.goal = null;
    this.fly(this.balls.at(-1), 0, k);
  }
  fly(b, dt, k) {
    b.t += dt;
    const p = clamp(b.t / b.long), high = 15 * k * (1 - p) + Math.sin(p * Math.PI) * (12 + Math.abs(b.to - b.from) / k * .13) * k;
    b.el.style.transform = `translate3d(${b.from + (b.to - b.from) * p}px,${-high}px,0)`;
    if (p === 1) { const n = Math.floor((b.t - b.long) / 130); if (n > 2) b.el.remove(); else this.pose(b.el, 37 + n); }
  }
  pose(el, i) { el.style.backgroundPositionX = -i * this.el.offsetWidth + 'px'; }
  place() { this.el.style.transform = `translate3d(${this.x.toFixed(1)}px,0,0) scaleX(${this.way})`; }
}
const walker = new Pingo($('.walker'), $('.stage .ground')), big = new Pingo($('.big'), $('.ice')), pets = [walker, big];
walker.x = innerWidth * (innerWidth < 861 ? .1 : .42); big.x = innerWidth * .2; walker.place(); big.place();
let awake = false, tock = 0;
function wake() { if (!awake) { awake = true; tock = performance.now(); requestAnimationFrame(live); } }
function live(t) {
  const seen = pets.filter(p => p.seen);
  if (!seen.length) { awake = false; return; }
  for (const p of seen) p.tick(t, Math.min(50, t - tock));
  tock = t; requestAnimationFrame(live);
}
// While the page moves, he skates along with it.
let from = scrollY;
addEventListener('scroll', () => {
  if (Math.abs(scrollY - from) > 60 && walker.seen) { walker.way = scrollY > from ? 1 : -1; if (walker.move !== 'skate') walker.plan('skate'); else walker.step %= 8; }
  if (Math.abs(scrollY - from) > 60) from = scrollY;
}, { passive: true });
$('#ice').onclick = e => { if (moves) big.throwAt(e.target.closest('#throw') ? big.x + big.el.offsetWidth / 2 + big.way * Math.min(innerWidth * .4, 420) : e.clientX); };
if (!moves) $('#throw').hidden = true;

// Voices
const WAVES = {"alina":"11255531135454545663322114629514665555166341233222111111","anime":"11243311125547454333443111146194124533312412112111111111","babushka":"11287611146666687774612113729315676552375532354143111111","boris":"11255441115565545365441115719413664555155331244222111111","dedushka":"11366511135554646366421211669923566665135441253132111111","demon":"11377761113442654256331116759344874553254312452441111111","geliy":"11464411145564955167441111464973568364414533134244111111","malysh":"11276521116676777354431111879815474766157342244132111111","maxim":"11255521124455555551443111577915465445245442133132111111","me":"11126535511111456737892642231675411554423224322211111111","monstr":"11465511125575756365311111778915685666155451262152111111","prishelec":"11365511124454633241443111152932364344125231143122111111","racia":"11254411113463833598132111176892328744321331116213111111","robot":"11364541113455564136331112619414673544144231153121111111","sonya":"11287441115566554414322114719814465643365432233233111111","timur":"11487551116577655255441111878915674545147232344233111111","vera":"11255541114456565545421116719514554442355321233232111111"};
const VOICES = [
  ['Женские', [['alina', 'Алина', 'мягкий'], ['vera', 'Вера', 'низкий'], ['sonya', 'Соня', 'звонкий']]],
  ['Мужские', [['maxim', 'Максим', 'ровный'], ['boris', 'Борис', 'бас'], ['timur', 'Тимур', 'молодой']]],
  ['По возрасту', [['malysh', 'Малыш', 'тонкий'], ['babushka', 'Бабушка', 'с дрожью'], ['dedushka', 'Дедушка', 'неторопливый']]],
  ['Персонажи', [['anime', 'Аниме', 'звонкая девочка'], ['geliy', 'Гелий', 'из шарика'], ['monstr', 'Монстр', 'рычит'], ['demon', 'Демон', 'из глубины'], ['robot', 'Робот', 'железный'], ['prishelec', 'Пришелец', 'не отсюда'], ['racia', 'Рация', 'с помехами']]],
  ['Для сравнения', [['me', 'Без изменений', 'как было до смены голоса']]]];
$('#groups').innerHTML = VOICES.map(([title, list]) => `<h3>${title}</h3><div>${list.map(([id, name, how]) => `<button class="v" data-v="${id}" data-how="${how}" aria-pressed="false">${name}</button>`).join('')}</div>`).join('');
const audio = new Audio(), play = $('#play'), done = $('.done');
audio.preload = 'none';
let voice = null;
function choose(b) {
  voice = b;
  for (const o of all('.v')) o.setAttribute('aria-pressed', o === b);
  $('#who').innerHTML = `<b>${b.textContent}</b> ${b.dataset.how}`;
  const bars = [...WAVES[b.dataset.v]].map((n, i) => `<rect x="${i * 10}" y="${36 - n * 3.8}" width="6" height="${n * 7.600}" rx="3"/>`).join('');
  $('#wave').innerHTML = $('#wave-done').innerHTML = `<svg viewBox="0 0 556 72" preserveAspectRatio="none">${bars}</svg>`;
  audio.src = `voice/pingo-voice-${b.dataset.v}.mp3`; bar(0); state();
}
function state() { play.classList.toggle('on', !audio.paused); play.setAttribute('aria-label', (audio.paused ? 'Слушать: ' : 'Остановить: ') + voice.textContent); }
function bar(p) { done.style.transform = `translateX(${(p - 1) * 100}%)`; done.firstElementChild.style.transform = `translateX(${(1 - p) * 100}%)`; }
function follow() { if (!audio.paused) { bar(audio.currentTime / audio.duration || 0); requestAnimationFrame(follow); } }
function speak() { audio.play().then(() => { state(); follow(); }, e => { if (e.name !== 'AbortError') $('#who').innerHTML = `<b>${voice.textContent}</b> не загрузился. Проверьте интернет и нажмите ещё раз`; state(); }); }
$('#groups').onclick = e => { const b = e.target.closest('.v'); if (!b) return; if (b === voice && !audio.paused) return audio.pause(); if (b !== voice) choose(b); speak(); };
play.onclick = () => audio.paused ? speak() : audio.pause();
audio.onpause = state; audio.onended = () => { bar(0); state(); };
choose($('.v'));

// Icons
const ICONS = [['penguin', 'с пингвином'], ['black', 'чёрная'], ['white', 'белая'], ['aurora', 'с сиянием'], ['forest', 'с лесом'], ['sunset', 'с закатом']];
$('#icons').innerHTML = ICONS.map(([id, name], i) => `<button role="radio" aria-checked="${!i}" aria-label="Иконка ${name}" data-i="${i}"><img src="img/${id}.webp" alt="" loading="lazy"></button>`).join('');
$('#icons').onclick = e => {
  const b = e.target.closest('button');
  if (!b) return;
  for (const o of b.parentNode.children) o.setAttribute('aria-checked', o === b);
  const [id, name] = ICONS[b.dataset.i];
  $('#icon').src = `img/${id}.webp`; $('#icon').alt = 'Иконка ' + name;
};

measure();
where = scrollY; ask();
