//! Changes the pitch by moving whole periods of a voice about, so nothing is smeared into an echo.
use super::RATE;
use std::collections::VecDeque;

const LOW: f32 = 65.0;
const HIGH: f32 = 400.0;
const HOP: usize = 256;
/// The pitch is looked for at a quarter of the rate, then found exactly.
const COARSE: usize = 4;
const LONGEST: usize = (RATE / LOW) as usize + 1;
/// Of the voice around a moment, what is compared with itself.
const REACH: usize = 340;

/// Finds where each period of the voice begins.
pub struct Periods {
    x: Vec<f32>, start: usize, thin: Vec<f32>, sum: f32, count: usize,
    pitch: VecDeque<(f32, bool)>, first_pitch: usize, last: f32,
    marks: VecDeque<usize>, middle: f32,
}
impl Periods {
    pub fn new() -> Self {
        Self { x: Vec::new(), start: 0, thin: Vec::new(), sum: 0.0, count: 0, pitch: VecDeque::new(), first_pitch: 0, last: 150.0, marks: VecDeque::new(), middle: 0.0 }
    }
    fn end(&self) -> usize { self.start + self.x.len() }
    /// Around which pitch the person usually speaks; 0 before anything was heard.
    pub fn usual(&self) -> f32 { self.middle }
    fn pitch_at(&self, i: usize) -> (f32, bool) {
        let k = (i / HOP).saturating_sub(self.first_pitch).min(self.pitch.len().saturating_sub(1));
        self.pitch.get(k).copied().unwrap_or((150.0, false))
    }
    pub fn push(&mut self, x: &[f32]) {
        for &v in x {
            self.sum += v; self.count += 1;
            if self.count == COARSE { self.thin.push(self.sum / COARSE as f32); self.sum = 0.0; self.count = 0; }
        }
        self.x.extend_from_slice(x);
        while (self.first_pitch + self.pitch.len()) * HOP + REACH + LONGEST + 8 < self.end() { self.find_pitch() }
        self.find_marks();
    }
    fn alike(x: &[f32], a: usize, n: usize, lag: usize) -> f32 {
        let (p, q) = (&x[a..a + n], &x[a + lag..a + lag + n]);
        let (mut pq, mut pp, mut qq) = (0.0f32, 1e-7f32, 1e-7f32);
        for (p, q) in p.iter().zip(q) { pq += p * q; pp += p * p; qq += q * q; }
        pq / (pp * qq).sqrt()
    }
    fn find_pitch(&mut self) {
        let moment = (self.first_pitch + self.pitch.len()) * HOP;
        let from = moment.saturating_sub(REACH).max(self.start);
        let a = (from - self.start) / COARSE;
        let n = REACH * 2 / COARSE / 2 + 40;
        let rate = RATE / COARSE as f32;
        let (short, long) = ((rate / HIGH) as usize, (rate / LOW) as usize + 1);
        let mut found = (0.0f32, 0usize);
        if a + n + long < self.thin.len() {
            let level: f32 = self.thin[a..a + n].iter().map(|v| v * v).sum::<f32>() / n as f32;
            if level > 1e-6 {
                let mut line = [0.0f32; 96];
                for lag in short..=long { line[lag] = Self::alike(&self.thin, a, n, lag); }
                for lag in short..=long {
                    let peak = (lag == short || line[lag] >= line[lag - 1]) && (lag == long || line[lag] >= line[lag + 1]);
                    // Twice the period fits as well as the period, so the short one is preferred; so is the last pitch.
                    let near = ((rate / lag as f32) / self.last).ln().abs().min(1.0);
                    let score = line[lag] - 0.05 * lag as f32 / long as f32 - 0.05 * near;
                    if peak && score > found.0 { found = (score, lag) }
                }
            }
        }
        let mut voiced = found.0 > 0.45;
        if voiced {
            let b = from - self.start; let n = 420.min(self.x.len().saturating_sub(b + LONGEST + 8));
            let around = found.1 * COARSE;
            let mut best = (-1.0f32, around);
            for lag in around.saturating_sub(4)..=around + 4 {
                if b + n + lag <= self.x.len() { let c = Self::alike(&self.x, b, n, lag); if c > best.0 { best = (c, lag) } }
            }
            let f = RATE / best.1 as f32;
            voiced = (LOW * 0.95..=HIGH * 1.05).contains(&f);
            if voiced {
                self.last = f;
                self.middle = if self.middle == 0.0 { f } else { self.middle * ((f / self.middle).ln() * 0.01).exp() };
            }
        }
        self.pitch.push_back((self.last, voiced));
    }
    fn find_marks(&mut self) {
        let known = (self.first_pitch + self.pitch.len()) * HOP;
        if self.marks.is_empty() {
            if self.x.len() < 400 { return }
            let i = (0..400).max_by(|&a, &b| self.x[a].abs().total_cmp(&self.x[b].abs())).unwrap_or(0);
            self.marks.push_back(self.start + i);
        }
        loop {
            let last = *self.marks.back().unwrap_or(&0);
            let (f, voiced) = self.pitch_at(last);
            let p = if voiced { RATE / f } else { RATE / 150.0 };
            let next = last + p as usize;
            let w = (p * 0.5) as usize;
            if next + (p * 0.2) as usize + 2 + w >= self.end() || next >= known { break }
            let mut mark = next;
            if self.pitch_at(next).1 && last >= self.start + w {
                let (lo, hi) = (next - (p * 0.2) as usize, next + (p * 0.2) as usize);
                let reference = &self.x[last - w - self.start..last + w - self.start];
                let fits = |k: usize| self.x[k - w - self.start..k + w - self.start].iter().zip(reference).map(|(a, b)| a * b).sum::<f32>();
                let mut best = f32::MIN;
                for k in lo..=hi { let c = fits(k); if c > best { best = c; mark = k } }
            }
            self.marks.push_back(mark.max(last + 20));
        }
    }
    /// Nothing before `i` will be asked for again.
    fn forget(&mut self, i: usize) {
        let i = i.saturating_sub(LONGEST * 3) / HOP * HOP;
        if i < self.start + 4096 { return }
        self.x.drain(..i - self.start); self.thin.drain(..(i - self.start) / COARSE); self.start = i;
        while (self.first_pitch + 1) * HOP < i && self.pitch.len() > 1 { self.pitch.pop_front(); self.first_pitch += 1 }
        while self.marks.len() > 2 && self.marks[1] < i { self.marks.pop_front(); }
    }
}

/// What to do with the pitch.
#[derive(Clone, Copy)]
pub enum Tune {
    /// So many semitones up, trembling by `depth` semitones `speed` times a second.
    By { semitones: f32, depth: f32, speed: f32 },
    /// The same note all the time.
    Flat(f32),
    /// So that the voice is usually at this pitch.
    To(f32),
}

/// Puts the periods together again at another pitch. A `throat` over 1 makes the mouth smaller.
pub struct Weaver { tune: Tune, throat: f32, at: f64, out: Vec<f32>, weight: Vec<f32>, start: usize }
impl Weaver {
    pub fn new(tune: Tune, throat: f32) -> Self { Self { tune, throat, at: -1.0, out: Vec::new(), weight: Vec::new(), start: 0 } }
    pub fn run(&mut self, p: &Periods, done: &mut Vec<f32>) {
        if p.marks.is_empty() { return }
        if self.at < 0.0 { self.at = p.marks[0] as f64 }
        let mut near = 0;
        while let Some(&last) = p.marks.back() {
            // The next mark has to be known, to tell which one is nearest.
            if self.at >= last as f64 { break }
            let here = self.at;
            while near + 1 < p.marks.len() && (p.marks[near + 1] as f64 - here).abs() <= (p.marks[near] as f64 - here).abs() { near += 1 }
            let mark = p.marks[near];
            let (f, voiced) = p.pitch_at(mark);
            let period = if voiced { RATE / f } else { RATE / 150.0 };
            if mark + period as usize + 2 >= p.end() { break }
            let throat = match self.tune { Tune::To(want) if p.usual() > 0.0 => (want / p.usual()).powf(0.35).clamp(0.84, 1.25), _ => self.throat };
            let half = (period / throat) as isize;
            let middle = here as isize - self.start as isize;
            if (middle + half + 1) as usize >= self.out.len() { self.out.resize((middle + half + 2) as usize, 0.0); self.weight.resize(self.out.len(), 0.0) }
            for i in -half..=half {
                let place = middle + i;
                if place < 0 { continue }
                // Counted from the start of what is kept: a long call has more samples than such a number can tell apart.
                let from = (mark as i64 - p.start as i64) as f32 + i as f32 * throat;
                if from < 0.0 { continue }
                let k = from as usize; let mix = from - k as f32;
                let (a, b) = (p.x.get(k).copied().unwrap_or(0.0), p.x.get(k + 1).copied().unwrap_or(0.0));
                let w = 0.5 + 0.5 * (std::f32::consts::PI * i as f32 / (half + 1) as f32).cos();
                self.out[place as usize] += (a + (b - a) * mix) * w;
                self.weight[place as usize] += w;
            }
            let time = (here / RATE as f64) as f32;
            self.at += (if !voiced { period / throat } else {
                RATE / match self.tune {
                    Tune::By { semitones, depth, speed } => f * ((semitones + depth * (std::f32::consts::TAU * speed * time).sin()) / 12.0).exp2(),
                    Tune::Flat(hz) => hz,
                    Tune::To(want) => if p.usual() > 0.0 { f * want / p.usual() } else { f },
                }.clamp(50.0, 900.0)
            }) as f64;
        }
        // A piece is ready when no later period can reach it.
        let ready = (self.at as usize).saturating_sub(LONGEST * 5 / 4).saturating_sub(self.start).min(self.out.len());
        done.extend(self.out.drain(..ready).zip(self.weight.drain(..ready)).map(|(y, w)| y / w.max(0.6)));
        self.start += ready;
    }
    fn needs(&self) -> usize { self.at.max(0.0) as usize }
}

/// One or two voices made from the same periods.
pub struct Shifter { periods: Periods, weavers: Vec<(Weaver, f32, Vec<f32>)> }
impl Shifter {
    pub fn new(voices: &[(Tune, f32, f32)]) -> Self {
        Self { periods: Periods::new(), weavers: voices.iter().map(|&(t, throat, loud)| (Weaver::new(t, throat), loud, Vec::new())).collect() }
    }
    pub fn run(&mut self, x: &[f32], out: &mut Vec<f32>) {
        self.periods.push(x);
        for (w, _, done) in &mut self.weavers { w.run(&self.periods, done) }
        let n = self.weavers.iter().map(|w| w.2.len()).min().unwrap_or(0);
        let from = out.len();
        out.resize(from + n, 0.0);
        for (_, loud, done) in &mut self.weavers {
            for (o, y) in out[from..].iter_mut().zip(done.drain(..n)) { *o += y * *loud }
        }
        let i = self.weavers.iter().map(|w| w.0.needs()).min().unwrap_or(0);
        self.periods.forget(i);
    }
}
impl Periods { #[cfg(test)] pub fn held(&self) -> usize { self.x.len() } }
impl Shifter { #[cfg(test)] pub fn held(&self) -> usize { self.periods.held() } }
