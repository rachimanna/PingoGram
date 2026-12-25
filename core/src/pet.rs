//! Pingo the penguin: where he is, what he is doing and which picture to show.
//! Swift calls `step` once per screen refresh and moves one layer. Nothing here allocates.
use std::f32::consts::TAU;

pub const FRAMES: u32 = 207;
const WALK: u32 = 0; // 24 frames, side view
const TURN: u32 = 24; // 8 frames, three-quarter -> side
const REST: u32 = TURN;
const LOOK_LEFT: u32 = 32; // 15
const LOOK_RIGHT: u32 = 47; // 15
const HOLD: u32 = 62; // 20
const SCARED: u32 = 82; // 20
const FLY: u32 = 102; // 20
const SHAKE: u32 = 122; // 44
const LIE: u32 = 166; // 18
const SLEEP: u32 = 184; // 16
const FRONT: u32 = 200; // 7, three-quarter -> facing you

const SPEED: f32 = 54.0;
const NAP_AFTER: f32 = 22.0;
const MAX_LEDGES: usize = 16;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Mode { Walk, Hold, Drop, Throw, Sit, Fly }

#[derive(Clone, Copy, Debug, PartialEq)]
enum Act { Look(u32), Shake, Nap }

/// What to draw. `x`,`y` is the point under his feet.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct PetView {
    pub x: f32,
    pub y: f32,
    pub degrees: f32,
    pub shadow_y: f32,
    pub shadow_alpha: f32,
    pub frame: u32,
    pub mirrored: u32,
}

pub struct Pet {
    w: f32, h: f32, floor: f32,
    ledges: [f32; MAX_LEDGES], count: usize,
    mode: Mode, act: Option<Act>, act_t: f32,
    x: f32, y: f32, vx: f32, vy: f32,
    top: f32, target: f32, wait: f32, gag: f32, calm: f32, t: f32,
    heading: f32, dir: f32, go: f32, phase: f32, rot: f32, spin: f32,
    drag: (f32, f32), grip: (f32, f32), drag_v: f32,
    from: (f32, f32), land_x: f32, shaken: bool, rng: u32,
}

fn approach(a: f32, b: f32, k: f32, d: f32) -> f32 { a + (b - a) * (1.0 - (-k * d).exp()) }
fn ease(t: f32) -> f32 { let t = t.clamp(0.0, 1.0); t * t * t * (t * (t * 6.0 - 15.0) + 10.0) }

fn act_frame(a: Act, t: f32) -> Option<u32> {
    let step = |k: f32, n: f32, base: u32| match (ease(k) * n).round() as u32 { 0 => REST, v => base + v - 1 };
    match a {
        Act::Look(base) => (t <= 2.1).then(|| step(if t < 0.6 { t / 0.6 } else if t < 1.5 { 1.0 } else { 1.0 - (t - 1.5) / 0.6 }, 15.0, base)),
        Act::Shake => { let n = (t * 36.0) as u32; (n < 44).then_some(SHAKE + n) }
        Act::Nap => {
            if t < 1.1 { Some(step(t / 1.1, 18.0, LIE)) }
            else if t < 11.0 { Some(SLEEP + ((t - 1.1) * 3.0) as u32 % 16) }
            else if t < 12.1 { Some(step(1.0 - (t - 11.0) / 1.1, 18.0, LIE)) }
            else { None }
        }
    }
}

impl Pet {
    /// `ledges` are the tops of the cards, from top to bottom. The first one is home.
    pub fn new(w: f32, h: f32, ledges: &[f32], seed: u32) -> Self {
        let mut p = Pet {
            w: 0.0, h: 0.0, floor: 0.0, ledges: [0.0; MAX_LEDGES], count: 0,
            mode: Mode::Walk, act: None, act_t: 0.0, x: -40.0, y: 0.0, vx: 0.0, vy: 0.0,
            top: 0.0, target: 0.0, wait: 0.0, gag: 0.0, calm: 0.0, t: 0.0,
            heading: 77.0, dir: 1.0, go: 1.0, phase: 0.0, rot: 0.0, spin: 0.0,
            drag: (0.0, 0.0), grip: (0.0, 0.0), drag_v: 0.0, from: (0.0, 0.0), land_x: 0.0,
            shaken: false, rng: seed | 1,
        };
        p.layout(w, h, ledges);
        p.enter();
        p
    }

    /// Screen size or card positions changed.
    pub fn layout(&mut self, w: f32, h: f32, ledges: &[f32]) {
        let (w, h) = (if w.is_finite() { w.max(120.0) } else { 390.0 }, if h.is_finite() { h.max(200.0) } else { 844.0 });
        (self.w, self.h, self.floor) = (w, h, h - 16.0);
        self.count = 0;
        for l in ledges.iter().filter(|l| l.is_finite()).take(MAX_LEDGES) {
            self.ledges[self.count] = l.clamp(0.0, self.floor);
            self.count += 1;
        }
        self.top = self.ledge_below(self.top);
    }

    fn home(&self) -> f32 { if self.count == 0 { self.floor } else { self.ledges[0] } }
    fn ledge_below(&self, y: f32) -> f32 {
        self.ledges[..self.count].iter().copied().filter(|l| *l >= y - 14.0).fold(self.floor, f32::min)
    }
    fn random(&mut self) -> f32 {
        self.rng ^= self.rng << 13; self.rng ^= self.rng >> 17; self.rng ^= self.rng << 5;
        (self.rng >> 8) as f32 / 16_777_216.0
    }
    fn play(&mut self, a: Act) { self.act = Some(a); self.act_t = 0.0; }

    /// Walks in from the left edge, as when the page opens.
    pub fn enter(&mut self) {
        (self.mode, self.act, self.x, self.wait, self.rot, self.dir, self.calm) = (Mode::Walk, None, -50.0, 0.0, 0.0, 1.0, 0.0);
        self.top = self.home();
        self.y = self.top;
        self.target = self.w / 2.0;
    }
    pub fn mode(&self) -> Mode { self.mode }

    pub fn grab(&mut self, x: f32, y: f32) {
        if !(x.is_finite() && y.is_finite()) { return; }
        (self.mode, self.act, self.calm, self.phase, self.drag_v) = (Mode::Hold, None, 0.0, 0.0, 0.0);
        self.grip = (x - self.x, y - self.y);
        self.drag = (x, y);
    }
    pub fn drag(&mut self, x: f32, y: f32) {
        if self.mode == Mode::Hold && x.is_finite() && y.is_finite() { self.drag = (x, y); }
    }
    /// Finger lifted; velocity in points per second.
    pub fn release(&mut self, vx: f32, vy: f32) {
        if self.mode != Mode::Hold { return; }
        let (vx, vy) = (if vx.is_finite() { vx } else { 0.0 }, if vy.is_finite() { vy } else { 0.0 });
        self.t = 0.0;
        if vx.hypot(vy) > 650.0 {
            self.mode = Mode::Throw;
            (self.vx, self.vy) = (vx.clamp(-1500.0, 1500.0), vy.clamp(-1300.0, 1700.0));
            self.spin = (vx / 3.0).clamp(-420.0, 420.0);
            if self.spin == 0.0 { self.spin = 200.0; }
        } else {
            (self.mode, self.vx, self.vy) = (Mode::Drop, 0.0, 0.0);
            self.top = self.ledge_below(self.y);
        }
    }
    /// A tap makes him hop.
    pub fn hop(&mut self) {
        if matches!(self.mode, Mode::Throw | Mode::Sit | Mode::Fly) { return; }
        (self.mode, self.act, self.calm, self.vx, self.vy) = (Mode::Drop, None, 0.0, 0.0, -430.0);
        self.top = self.ledge_below(self.y);
    }

    pub fn step(&mut self, dt: f32) -> PetView {
        let d = if dt.is_finite() { dt.clamp(0.0, 0.034) } else { 0.0 };
        let (mut walking, mut lean, mut rate) = (false, 0.0, 0.0);
        self.t += d;
        match self.mode {
            Mode::Walk => {
                self.calm += d;
                self.y = self.top;
                if self.act.is_some() {
                } else if self.wait > 0.0 {
                    self.wait -= d;
                    if self.wait <= 0.0 { self.target = 46.0 + self.random() * (self.w - 92.0); }
                } else {
                    let q = self.target - self.x;
                    if q.abs() < 2.0 {
                        self.wait = 1.0 + self.random();
                        self.gag = 0.5;
                    } else {
                        // turn first, then step, so he never slides sideways
                        (self.dir, walking, rate) = (q.signum(), true, 11.5);
                        self.go = approach(self.go, if self.heading * self.dir > 60.0 { 1.0 } else { 0.0 }, 8.0, d);
                        self.x += self.dir * (SPEED * self.go * d).min(q.abs());
                    }
                }
            }
            Mode::Hold => {
                let old = self.x;
                self.x = (self.drag.0 - self.grip.0).clamp(24.0, self.w - 24.0);
                self.y = (self.drag.1 - self.grip.1).clamp(140.0_f32.min(self.h - 10.0), self.h - 10.0);
                if d > 0.0 { self.drag_v = approach(self.drag_v, (self.x - old) / d, 10.0, d); }
                (lean, rate) = ((self.drag_v * 0.04).clamp(-26.0, 26.0), 11.5);
            }
            Mode::Drop => {
                self.vy += 1500.0 * d;
                self.y += self.vy * d;
                rate = 11.5;
                if self.y >= self.top && self.vy > 0.0 { (self.y, self.mode, self.wait) = (self.top, Mode::Walk, 0.8); }
            }
            Mode::Throw => {
                self.vy += 1700.0 * d;
                self.x += self.vx * d;
                self.y += self.vy * d;
                self.rot += self.spin * d;
                rate = 22.0;
                if self.x < 26.0 || self.x > self.w - 26.0 {
                    self.x = self.x.clamp(26.0, self.w - 26.0);
                    self.vx *= -0.6;
                    self.spin *= -0.7;
                }
                if self.y < 140.0 && self.vy < 0.0 { (self.y, self.vy) = (140.0, self.vy.abs() * 0.3); }
                if self.y > self.floor {
                    self.y = self.floor;
                    self.vx *= 0.6;
                    if self.vy < 230.0 {
                        (self.mode, self.t, self.shaken) = (Mode::Sit, 0.0, false);
                        self.rot = (self.rot + 180.0).rem_euclid(360.0) - 180.0;
                    } else { self.vy *= -0.42; }
                }
            }
            Mode::Sit => {
                if self.t > 0.45 && !self.shaken { self.play(Act::Shake); self.shaken = true; }
                if self.t > 1.85 {
                    (self.mode, self.t, self.act, self.from) = (Mode::Fly, 0.0, None, (self.x, self.y));
                    self.land_x = (self.w / 2.0 + (self.random() - 0.5) * 120.0).clamp(60.0, self.w - 60.0);
                }
            }
            Mode::Fly => {
                let k = (self.t / 1.5).clamp(0.0, 1.0);
                let z = k * k * (3.0 - 2.0 * k);
                self.x = (self.from.0 + (self.land_x - self.from.0) * z + (k * TAU).sin() * 34.0).clamp(24.0, self.w - 24.0);
                self.y = self.from.1 + (self.home() - self.from.1) * z - (k * TAU / 2.0).sin() * 46.0;
                (lean, rate) = ((k * TAU).cos() * 7.0, 19.0);
                if k >= 1.0 { (self.mode, self.top, self.wait) = (Mode::Walk, self.home(), 1.2); }
            }
        }
        if self.mode != Mode::Throw { self.rot = approach(self.rot, lean, 11.0, d); }
        self.heading = approach(self.heading, self.dir * if walking { 77.0 } else { 28.0 }, 8.0, d);
        if !walking { self.go = 0.0; }
        let side = self.heading.abs();
        self.phase = if walking && side < 73.0 { 0.0 } else { (self.phase + d * rate) % TAU };

        if self.gag > 0.0 && self.mode == Mode::Walk && !walking && (side - 28.0).abs() < 2.0 {
            self.gag -= d;
            if self.gag <= 0.0 {
                let r = self.random();
                self.play(if self.calm > NAP_AFTER { Act::Nap } else if r < 0.25 { Act::Look(LOOK_LEFT) } else if r < 0.75 { Act::Look(LOOK_RIGHT) } else { Act::Shake });
            }
        }
        let mut acting = None;
        if let Some(a) = self.act {
            self.act_t += d;
            acting = act_frame(a, self.act_t);
            if acting.is_none() {
                if a == Act::Nap { self.calm = 0.0; }
                self.act = None;
            }
        }
        let p = self.phase / TAU;
        let cycle = |base: u32, n: u32| base + ((p * n as f32) as u32).min(n - 1);
        let frame = match self.mode {
            Mode::Throw => cycle(SCARED, 20),
            Mode::Sit if self.t < 0.3 => cycle(SCARED, 20),
            Mode::Hold => cycle(HOLD, 20),
            Mode::Fly | Mode::Drop => cycle(FLY, 20),
            _ => acting.unwrap_or_else(|| {
                if side > 73.0 { cycle(WALK, 24) }
                else if side >= 26.0 { TURN + (((side - 28.0) / 6.0).round().max(0.0) as u32).min(7) }
                else { FRONT + (((28.0 - side) / 4.0).round() as u32).clamp(1, 7) - 1 }
            }),
        };
        let ground = match self.mode { Mode::Walk | Mode::Drop => self.top, Mode::Fly => self.home(), _ => self.floor };
        PetView {
            x: self.x, y: self.y, degrees: self.rot, shadow_y: ground, frame,
            shadow_alpha: if self.mode == Mode::Hold { 0.0 } else { (1.0 - (ground - self.y).max(0.0) / 90.0).max(0.0) },
            mirrored: u32::from(self.heading < 0.0),
        }
    }
}
