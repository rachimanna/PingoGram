//! Another voice for the microphone. The sound comes in and goes out in small pieces and never waits for anything:
//! living voices need a neural network, which the app runs aside, and everything else is counted here.
pub mod dsp;
pub mod ffi;
pub mod periods;

use dsp::{Biquad, Leveller, Noise, Resampler, Spectrum, BINS, FRAME};
use periods::{Shifter, Tune};
use std::collections::VecDeque;

/// Samples a second inside.
pub const RATE: f32 = 22050.0;
const HOP: usize = 256;
/// The network sees 48 frames at once: 24 past ones, 16 new ones and 8 to know what comes next.
const PAST: usize = 24;
const NEW: usize = 16;
const NEXT: usize = 8;
pub const WINDOW: usize = PAST + NEW + NEXT;
/// It draws the new frames and 4 more on either side.
const EDGE: usize = 4;
pub const WAVE: usize = (NEW + EDGE * 2) * HOP;
pub const CHANNELS: usize = 192;
/// Numbers that describe how a person sounds.
pub const PERSON: usize = 256;
/// Two seconds of speech are enough to know whose voice it is.
pub const LISTEN: usize = 172;
pub const SPECTRUM: usize = BINS;

static PEOPLE: &[u8] = include_bytes!("people.bin");
fn person(i: usize) -> [f32; PERSON] {
    let at = &PEOPLE[i * PERSON * 4..][..PERSON * 4];
    std::array::from_fn(|k| f32::from_le_bytes([at[k * 4], at[k * 4 + 1], at[k * 4 + 2], at[k * 4 + 3]]))
}
/// Someone average, until the user's own voice is known.
const NOBODY: usize = 8;

enum Finish { Nothing, Soft(f32), Radio }
struct Recipe { person: Option<(usize, f32)>, shift: Vec<(Tune, f32, f32)>, finish: Finish }
pub const COUNT: u32 = 15;

/// The numbers are kept in the settings file.
fn recipe(voice: u32, network: bool, higher: f32) -> Recipe {
    let by = |semitones, throat, loud| (Tune::By { semitones, depth: 0.0, speed: 0.0 }, throat, loud);
    let shake = |semitones, depth, speed, throat| (Tune::By { semitones, depth, speed }, throat, 1.0);
    let alive = |i, pitch| (Some((i, pitch)), vec![], Finish::Nothing);
    let (person, shift, finish) = match voice {
        0 => alive(0, 182.0), 1 => alive(1, 181.0), 2 => alive(2, 226.0),
        3 => alive(3, 110.0), 4 => alive(4, 91.0), 5 => alive(5, 129.0),
        6 => (Some((2, 272.0)), vec![by(3.2, 1.16, 1.0)], Finish::Nothing),
        7 => (Some((6, 178.0)), vec![shake(0.0, 0.35, 5.6, 1.0)], Finish::Nothing),
        8 => (Some((7, 97.0)), vec![shake(-0.5, 0.3, 4.6, 1.0)], Finish::Nothing),
        9 => (None, vec![by(8.0, 1.38, 1.0)], Finish::Nothing),
        10 => (None, vec![by(-7.0, 0.76, 1.0)], Finish::Soft(1.8)),
        11 => (None, vec![by(-4.0, 0.84, 1.0), by(-9.0, 0.78, 0.8)], Finish::Soft(1.3)),
        12 => (None, vec![(Tune::Flat(115.0), 1.0, 1.0)], Finish::Nothing),
        13 => (None, vec![shake(3.0, 2.2, 5.0, 1.16)], Finish::Nothing),
        _ => (None, vec![], Finish::Radio),
    };
    let mut r = match person {
        // Without the network only the pitch changes.
        Some((_, pitch)) if !network => Recipe { person: None, shift: vec![(Tune::To(pitch), 1.0, 1.0)], finish },
        _ => Recipe { person, shift, finish },
    };
    if higher != 0.0 {
        if r.shift.is_empty() { r.shift.push(by(0.0, 1.0, 1.0)) }
        for (tune, ..) in &mut r.shift { match tune { Tune::By { semitones, .. } => *semitones += higher, Tune::Flat(hz) | Tune::To(hz) => *hz *= (higher / 12.0).exp2() } }
    }
    r
}
pub fn needs_network(voice: u32) -> bool { recipe(voice, true, 0.0).person.is_some() }

pub enum Job { None, Convert, Listen }

/// Keeps what the network has to see and joins the pieces it draws.
struct Network {
    wants: [f32; PERSON], mine: [f32; PERSON],
    x: Vec<f32>, spectrum: Spectrum, frames: Vec<f32>, noise: Vec<f32>, rng: Noise,
    held: [f32; HOP], first: bool, busy: bool,
    speech: Vec<f32>, listening: bool, heard: bool, loudest: f32,
}
impl Network {
    fn new(i: usize, mine: Option<[f32; PERSON]>) -> Self {
        let mut n = Self {
            wants: person(i), mine: mine.unwrap_or_else(|| person(NOBODY)), x: vec![0.0; (FRAME - HOP) / 2],
            spectrum: Spectrum::new(), frames: vec![1e-3; PAST * BINS], noise: Vec::new(), rng: Noise::new(), held: [0.0; HOP], first: true, busy: false,
            speech: Vec::new(), listening: false, heard: false, loudest: 0.0,
        };
        n.more_noise(PAST);
        n
    }
    fn more_noise(&mut self, frames: usize) { for _ in 0..frames * CHANNELS { self.noise.push(self.rng.next() * 0.3) } }
    fn count(&mut self) {
        let mut at = 0;
        while at + FRAME <= self.x.len() {
            let from = self.frames.len();
            self.spectrum.run(&self.x[at..at + FRAME], &mut self.frames);
            self.more_noise(1);
            if !self.heard {
                let frame = &self.frames[from..];
                let level: f32 = frame.iter().map(|v| v * v).sum();
                self.loudest = self.loudest.max(level);
                if level > 1.0 && level > self.loudest * 0.003 && self.speech.len() < LISTEN * BINS { self.speech.extend_from_slice(frame) }
            }
            at += HOP;
        }
        self.x.drain(..at);
    }
    /// Channel by channel, as the network wants it.
    fn turn(from: &[f32], width: usize, count: usize, out: &mut [f32]) {
        for (t, frame) in from.chunks_exact(width).take(count).enumerate() { for (c, v) in frame.iter().enumerate() { out[c * count + t] = *v } }
    }
    fn joined(&mut self, wave: &[f32], out: &mut Vec<f32>) {
        let a = &wave[(EDGE - 1) * HOP..][..(NEW + 1) * HOP];
        if !self.first { out.extend((0..HOP).map(|i| { let up = i as f32 / HOP as f32; self.held[i] * (1.0 - up) + a[i] * up })) }
        out.extend_from_slice(&a[HOP..NEW * HOP]);
        self.held.copy_from_slice(&a[NEW * HOP..]);
        self.first = false;
    }
}

pub struct Voice {
    coming: Resampler, going: Resampler, rate: f64, live: bool,
    network: Option<Network>, shifter: Option<Shifter>, finish: Finish, radio: [Biquad; 8], peak: f32,
    level: Leveller, dry: VecDeque<f32>, made: VecDeque<i16>,
    /// Samples of the inside rate that came in, and that went out.
    came: usize, went: usize, ended: bool,
    /// How much a live conversation keeps in reserve.
    reserve: usize, playing: bool,
    inside: Vec<f32>, middle: Vec<f32>, last: Vec<f32>, outside: Vec<f32>,
}
impl Voice {
    /// `live` is a conversation: `pull` always gives as much as asked for. Otherwise nothing is added or lost.
    pub fn new(voice: u32, network: bool, live: bool, rate: f64, mine: Option<[f32; PERSON]>) -> Self { Self::tuned(voice, 0.0, network, live, rate, mine) }
    /// `higher` is in semitones, on top of what the voice does by itself.
    pub fn tuned(voice: u32, higher: f32, network: bool, live: bool, rate: f64, mine: Option<[f32; PERSON]>) -> Self {
        let r = recipe(voice, network, higher.clamp(-6.0, 6.0));
        let band = |f: fn(f32, f32, f32) -> Biquad, hz| [f(hz, 0.541, RATE), f(hz, 1.307, RATE)];
        let ([a, b], [c, d]) = (band(Biquad::high, 350.0), band(Biquad::low, 3200.0));
        let one = [a, b, c, d];
        Self {
            coming: Resampler::new(rate, RATE as f64), going: Resampler::new(RATE as f64, rate), rate, live,
            reserve: (rate * if r.person.is_some() { 0.06 } else { 0.012 }) as usize,
            network: r.person.map(|p| Network::new(p.0, mine)), shifter: (!r.shift.is_empty()).then(|| Shifter::new(&r.shift)),
            finish: r.finish, radio: std::array::from_fn(|i| one[i % 4].clone()), peak: 0.05,
            level: Leveller::new(RATE), dry: VecDeque::new(), made: VecDeque::new(), came: 0, went: 0, ended: false, playing: false,
            inside: Vec::new(), middle: Vec::new(), last: Vec::new(), outside: Vec::new(),
        }
    }
    pub fn rate(&self) -> f64 { self.rate }
    pub fn push(&mut self, x: &[i16]) {
        if self.ended { return }
        self.inside.clear();
        self.coming.feed(x.iter().map(|&v| v as f32 / 32768.0), &mut self.inside);
        self.came += self.inside.len();
        self.take();
    }
    fn take(&mut self) {
        let x = std::mem::take(&mut self.inside);
        self.dry.extend(&x);
        if let Some(n) = &mut self.network {
            n.x.extend_from_slice(&x);
            // The network does not keep up: what was not turned into a voice in time is left out, not piled up.
            let most = NEW * HOP * 4;
            if self.live && n.x.len() > most + FRAME {
                let extra = (n.x.len() - most - FRAME) / HOP * HOP;
                n.x.drain(..extra); self.dry.drain(..extra.min(self.dry.len())); self.came -= extra;
            }
        } else { self.shape(&x) }
        self.inside = x;
    }
    /// After the network, or instead of it.
    fn shape(&mut self, x: &[f32]) {
        self.middle.clear();
        match &mut self.shifter { Some(s) => s.run(x, &mut self.middle), None => self.middle.extend_from_slice(x) }
        self.last.clear();
        let left = if self.ended { self.came.saturating_sub(self.went) } else { usize::MAX };
        for i in 0..self.middle.len().min(left) {
            let mut y = self.middle[i];
            if let Finish::Radio = self.finish { for f in &mut self.radio[..4] { y = f.run(y) } }
            let k = match self.finish { Finish::Nothing => 0.0, Finish::Soft(k) => k, Finish::Radio => 2.2 };
            if k > 0.0 { self.peak = (self.peak * 0.999_95).max(y.abs()).max(0.01); y = (k * y / self.peak).tanh() / k.tanh() * self.peak }
            if let Finish::Radio = self.finish { for f in &mut self.radio[4..] { y = f.run(y) } }
            let dry = self.dry.pop_front().unwrap_or(0.0);
            self.last.push(self.level.run(dry, y));
        }
        self.went += self.last.len();
        self.outside.clear();
        self.going.feed(self.last.iter().copied(), &mut self.outside);
        self.made.extend(self.outside.iter().map(|v| (v * 32767.0) as i16));
    }
    /// Cheap to ask: whether `job` has something for the network.
    pub fn is_due(&self) -> bool {
        self.network.as_ref().is_some_and(|n| !n.busy && !n.listening && n.frames.len() / BINS + (n.x.len() + HOP).saturating_sub(FRAME) / HOP >= WINDOW)
    }
    /// What the network has to do next. The arrays are filled when it is not `None`; then `drawn` or `listened` is due.
    pub fn job(&mut self, spectrum: &mut [f32], noise: &mut [f32], mine: &mut [f32], wants: &mut [f32], heard: &mut [f32]) -> Job {
        let Some(n) = &mut self.network else { return Job::None };
        if n.busy || n.listening { return Job::None }
        n.count();
        if !n.heard && n.speech.len() >= LISTEN * BINS {
            Network::turn(&n.speech, BINS, LISTEN, heard);
            n.listening = true;
            return Job::Listen;
        }
        if n.frames.len() < WINDOW * BINS { return Job::None }
        Network::turn(&n.frames, BINS, WINDOW, spectrum);
        Network::turn(&n.noise, CHANNELS, WINDOW, noise);
        mine.copy_from_slice(&n.mine); wants.copy_from_slice(&n.wants);
        n.busy = true;
        Job::Convert
    }
    /// The network's drawing, `WAVE` samples, or nothing if it failed.
    pub fn drawn(&mut self, wave: Option<&[f32]>) {
        let Some(n) = &mut self.network else { return };
        if !n.busy { return }
        n.busy = false;
        n.frames.drain(..NEW * BINS); n.noise.drain(..NEW * CHANNELS);
        let mut out = Vec::with_capacity(NEW * HOP);
        let silent = [0.0; WAVE];
        n.joined(wave.filter(|w| w.len() == WAVE && w.iter().all(|v| v.is_finite())).unwrap_or(&silent), &mut out);
        self.shape(&out);
    }
    /// Who the user is; returns what is used from now on, to be kept for the next time.
    pub fn listened(&mut self, voice: Option<&[f32]>) -> Option<[f32; PERSON]> {
        let n = self.network.as_mut()?;
        if !n.listening { return None }
        n.listening = false; n.heard = true; n.speech = Vec::new();
        let voice = voice.filter(|v| v.len() == PERSON && v.iter().all(|x| x.is_finite()))?;
        n.mine.copy_from_slice(voice);
        Some(n.mine)
    }
    pub fn pull(&mut self, out: &mut [i16]) -> usize {
        if !self.live {
            let n = out.len().min(self.made.len());
            for (o, v) in out.iter_mut().zip(self.made.drain(..n)) { *o = v }
            return n;
        }
        if !self.playing && self.made.len() >= out.len() + self.reserve { self.playing = true }
        // After a hitch the talk would stay behind for good: quiet moments are cut out until it caught up.
        let most = self.reserve + out.len() + if self.network.is_some() { (NEW * HOP) as f64 / RATE as f64 * self.rate } else { self.rate * 0.02 } as usize;
        if self.made.len() > most + out.len() && self.made.iter().take(out.len()).all(|v| v.unsigned_abs() < 160) { self.made.drain(..out.len()); }
        if !self.playing || self.made.len() < out.len() { self.playing = false; out.fill(0); return out.len() }
        let n = out.len();
        for (o, v) in out.iter_mut().zip(self.made.drain(..n)) { *o = v }
        n
    }
    /// The recording is over. After the jobs that are left, `pull` gives the end of it.
    pub fn finish(&mut self) {
        if self.ended { return }
        self.inside.clear();
        self.coming.feed(std::iter::repeat_n(0.0, (self.rate * 0.01) as usize), &mut self.inside);
        self.came += self.inside.len();
        self.take();
        self.ended = true;
        // Silence pushes out what is still inside.
        let quiet = vec![0.0; if self.network.is_some() { (NEW * 2 + NEXT) * HOP + FRAME } else { 4000 }];
        match &mut self.network { Some(n) => n.x.extend_from_slice(&quiet), None => self.shape(&quiet) }
        if self.shifter.is_some() { if let Some(n) = &mut self.network { n.x.extend_from_slice(&vec![0.0; NEW * HOP]) } }
        if self.network.is_none() { self.flush() }
    }
    /// The last samples still inside the resampler.
    pub fn flush(&mut self) {
        self.outside.clear();
        self.going.feed(std::iter::repeat_n(0.0, 40), &mut self.outside);
        self.made.extend(self.outside.iter().map(|v| (v * 32767.0) as i16));
    }
}
#[cfg(test)] mod tests;
