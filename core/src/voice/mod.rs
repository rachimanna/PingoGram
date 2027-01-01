//! Another voice for the microphone. The sound comes in and goes out in small pieces and never waits for anything:
//! living voices need a neural network, which the app runs aside, and everything else is counted here.
pub mod dsp;
pub mod ffi;
pub mod periods;

use dsp::{Biquad, Breath, Leveller, Noise, Resampler, Spectrum, BINS, FRAME};
use periods::{Shifter, Tune};
use std::collections::VecDeque;

/// Samples a second inside.
pub const RATE: f32 = 22050.0;
const HOP: usize = 256;
/// The network sees 48 frames at once: past ones, new ones and a few to know what comes next.
pub const WINDOW: usize = 48;
/// It draws 24 of them, so there is something on either side of the new ones.
pub const WAVE: usize = 24 * HOP;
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

enum Finish { Nothing, Soft(f32), Radio, Bright }
struct Recipe { person: Option<(usize, f32)>, shift: Vec<(Tune, f32, f32)>, finish: Finish }
pub const COUNT: u32 = 16;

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
        15 => (Some((9, 300.0)), vec![], Finish::Bright),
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

/// How much of a new voice one job makes, and how much of what comes after it the network sees, in frames. In a call
/// both are what the other side waits for.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pace { pub new: usize, pub next: usize }
impl Pace {
    /// For recordings, and for phones that need long pieces to keep up.
    pub const CALM: Self = Self { new: 16, next: 8 };
    pub const QUICK: Self = Self { new: 8, next: 5 };
    pub const QUICKER: Self = Self { new: 4, next: 5 };
    pub const QUICKEST: Self = Self { new: 3, next: 5 };
    fn sees(self) -> usize { self.new + self.next }
}
/// The frame of the window where the wave begins that the network draws.
const DRAWN: usize = 20;
/// Everything before the new part that some pace looks at.
const HISTORY: usize = WINDOW - Pace::QUICKEST.new - Pace::QUICKEST.next;

/// How loud the loudest frame of speech should be for the network. It hears quiet speech badly, and telephones are quiet.
const LOUD: f32 = 20000.0;

/// Keeps what the network has to see and joins the pieces it draws.
struct Network {
    wants: [f32; PERSON], mine: [f32; PERSON],
    x: Vec<f32>, spectrum: Spectrum, frames: Vec<f32>, noise: Vec<f32>, rng: Noise,
    held: [f32; HOP], first: bool, busy: Option<Pace>,
    /// Frames of the job that is under way which were covered already, because it came late.
    covered: usize, gain: f32, pace: Pace,
    speech: Vec<f32>, listening: bool, heard: bool, loudest: f32,
    /// Samples it gave out.
    made: usize,
    /// How loud each frame is, and the loudest one, which is slowly forgotten.
    levels: VecDeque<f32>, peak: f32,
}
impl Network {
    fn new(i: usize, mine: Option<[f32; PERSON]>, pace: Pace) -> Self {
        let mut n = Self {
            wants: person(i), mine: mine.unwrap_or_else(|| person(NOBODY)), x: vec![0.0; (FRAME - HOP) / 2],
            spectrum: Spectrum::new(), frames: vec![1e-3; HISTORY * BINS], noise: Vec::new(), rng: Noise::new(), held: [0.0; HOP], first: true, busy: None, covered: 0, gain: 1.0, pace,
            speech: Vec::new(), listening: false, heard: false, loudest: 0.0, made: 0, levels: std::iter::repeat_n(0.0, HISTORY).collect(), peak: 1.0,
        };
        n.more_noise(HISTORY);
        n
    }
    fn more_noise(&mut self, frames: usize) { for _ in 0..frames * CHANNELS { self.noise.push(self.rng.next() * 0.3) } }
    fn count(&mut self) {
        let mut at = 0;
        while at + FRAME <= self.x.len() {
            let from = self.frames.len();
            self.spectrum.run(&self.x[at..at + FRAME], &mut self.frames);
            self.more_noise(1);
            let frame = &self.frames[from..];
            let level: f32 = frame.iter().map(|v| v * v).sum();
            self.levels.push_back(level);
            self.peak = (self.peak * 0.9995).max(level).max(1.0);
            if !self.heard {
                self.loudest = self.loudest.max(level);
                if level > 1.0 && level > self.loudest * 0.003 && self.speech.len() < LISTEN * BINS { self.speech.extend_from_slice(frame) }
            }
            at += HOP;
        }
        self.x.drain(..at);
    }
    /// Frames that came and did not become a voice yet.
    fn waiting(&self) -> usize { self.frames.len() / BINS - HISTORY + (self.x.len() + HOP).saturating_sub(FRAME) / HOP }
    /// A job that comes late takes a longer piece, so nothing has to be left out.
    fn next_job(&self) -> Option<Pace> {
        [Pace::CALM, self.pace].into_iter().find(|p| self.waiting() >= p.sees())
    }
    /// Nothing is said there: half of every call is listening, and the network can rest.
    fn is_quiet(&self, pace: Pace) -> bool {
        self.levels.iter().skip(HISTORY - 4).take(4 + pace.sees()).all(|v| *v < self.peak * 0.000_1)
    }
    fn forget(&mut self, count: usize) {
        self.frames.drain(..count * BINS); self.noise.drain(..count * CHANNELS); self.levels.drain(..count);
    }
    /// Channel by channel, as the network wants it.
    fn turn(from: &[f32], width: usize, count: usize, out: &mut [f32]) {
        for (t, frame) in from.chunks_exact(width).take(count).enumerate() { for (c, v) in frame.iter().enumerate() { out[c * count + t] = *v } }
    }
    /// `a` begins one hop before the new part.
    fn joined(&mut self, a: &[f32], out: &mut Vec<f32>) {
        let end = a.len() - HOP;
        if !self.first { out.extend((0..HOP).map(|i| { let up = i as f32 / HOP as f32; self.held[i] * (1.0 - up) + a[i] * up })) }
        out.extend_from_slice(&a[HOP..end]);
        self.held.copy_from_slice(&a[end..]);
        self.first = false;
        self.made += out.len();
    }
}

pub struct Voice {
    coming: Resampler, going: Resampler, rate: f64, live: bool,
    network: Option<Network>, shifter: Option<Shifter>, finish: Finish, radio: [Biquad; 8], bright: [Biquad; 2], peak: f32,
    level: Leveller, dry: VecDeque<f32>, made: VecDeque<i16>,
    /// Samples of the inside rate that came in, and that went out.
    came: usize, went: usize, ended: bool,
    /// How much a live conversation keeps in reserve.
    reserve: usize, playing: bool,
    /// Counts from 0 to 1 while the sound comes back after a hitch.
    fade: f32, tail: f32, hitches: usize, waited: usize,
    number: u32, breath: Option<Breath>,
    /// In a call the pitch alone is changed all the time too. When the network is late its place is taken by this, so the
    /// voice never stops. `spare` begins at the sample `spare_at` of what came in.
    safe: Option<Shifter>, spare: VecDeque<f32>, spare_at: usize,
    /// Pieces covered lately, and how many samples of silence are still to be put in to be late less often.
    late: f32, owed: usize,
    inside: Vec<f32>, middle: Vec<f32>, last: Vec<f32>, outside: Vec<f32>,
}
/// So long does the sound take to come back after a hitch.
const FADE: f32 = 240.0;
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
            reserve: (rate * if r.person.is_some() { 0.02 } else { 0.012 }) as usize,
            safe: (live && r.person.is_some()).then(|| Shifter::new(&recipe(voice, false, 0.0).shift)), spare: VecDeque::new(), spare_at: 0, late: 0.0, owed: 0,
            fade: 0.0, tail: 0.0, hitches: 0, waited: 0, number: voice, breath: r.person.is_some().then(|| Breath::new(RATE)),
            network: r.person.map(|p| Network::new(p.0, mine, Pace::CALM)), shifter: (!r.shift.is_empty()).then(|| Shifter::new(&r.shift)),
            finish: r.finish, radio: std::array::from_fn(|i| one[i % 4].clone()), bright: [Biquad::bright(2200.0, 5.0, RATE as f32), Biquad::bright(5500.0, 3.0, RATE as f32)], peak: 0.05,
            level: Leveller::new(RATE), dry: VecDeque::new(), made: VecDeque::new(), came: 0, went: 0, ended: false, playing: false,
            inside: Vec::new(), middle: Vec::new(), last: Vec::new(), outside: Vec::new(),
        }
    }
    pub fn rate(&self) -> f64 { self.rate }
    /// For a call. A recording has time for the best quality.
    pub fn set_pace(&mut self, pace: Pace) { if let (true, Some(n)) = (self.live, &mut self.network) { n.pace = pace } }
    /// Whether a call can hear it already.
    pub fn is_playing(&self) -> bool { self.playing }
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
        if let Some(s) = &mut self.safe {
            self.middle.clear();
            s.run(&x, &mut self.middle);
            self.spare.extend(&self.middle);
            let made = self.network.as_ref().map_or(0, |n| n.made);
            let old = made.saturating_sub(self.spare_at + HOP).min(self.spare.len());
            self.spare.drain(..old); self.spare_at += old;
        }
        if let Some(n) = &mut self.network {
            n.x.extend_from_slice(&x);
            // The network does not keep up: what was not turned into a voice in time is left out, not piled up.
            let most = Pace::CALM.new * HOP * 4;
            if self.live && n.x.len() > most + FRAME {
                let extra = (n.x.len() - most - FRAME) / HOP * HOP;
                n.x.drain(..extra); self.dry.drain(..extra.min(self.dry.len())); self.came -= extra;
                self.safe = Some(Shifter::new(&recipe(self.number, false, 0.0).shift)); self.spare.clear(); self.spare_at = self.came;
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
            if let Finish::Bright = self.finish { for f in &mut self.bright { y = f.run(y) } }
            let k = match self.finish { Finish::Nothing | Finish::Bright => 0.0, Finish::Soft(k) => k, Finish::Radio => 2.2 };
            if k > 0.0 { self.peak = (self.peak * 0.999_95).max(y.abs()).max(0.01); y = (k * y / self.peak).tanh() / k.tanh() * self.peak }
            if let Finish::Radio = self.finish { for f in &mut self.radio[4..] { y = f.run(y) } }
            if let Some(b) = &mut self.breath {
                let much = b.run(self.dry.get(b.ahead()).copied().unwrap_or(0.0));
                if much > 0.0 { y += (self.dry.front().copied().unwrap_or(0.0) / self.level.gain() - y) * much }
            }
            let dry = self.dry.pop_front().unwrap_or(0.0);
            self.last.push(self.level.run(dry, y));
        }
        self.went += self.last.len();
        self.outside.clear();
        self.going.feed(self.last.iter().copied(), &mut self.outside);
        self.made.extend(self.outside.iter().map(|v| (v * 32767.0) as i16));
    }
    /// Puts `hops` of the plain voice where the network's has not come. False when even that is not there yet.
    fn cover(&mut self, hops: usize) -> bool {
        let Some(n) = &mut self.network else { return false };
        n.count();
        if n.frames.len() / BINS < HISTORY + hops { return false }
        // As `joined` wants it: one hop from before, unless nothing was before.
        let lead = if n.first { HOP } else { 0 };
        let Some(from) = n.made.checked_sub(self.spare_at) else { return false };
        let count = (hops + 1) * HOP - lead;
        if from + count > self.spare.len() { return false }
        let mut a = vec![0.0; lead];
        a.extend(self.spare.range(from..from + count));
        let mut out = Vec::with_capacity(a.len());
        n.joined(&a, &mut out);
        // The job under way has a copy of its frames.
        if n.busy.is_some() { n.covered += hops }
        n.forget(hops);
        self.shape(&out);
        true
    }
    /// Cheap to ask: whether `job` has something for the network.
    pub fn is_due(&self) -> bool {
        self.network.as_ref().is_some_and(|n| n.busy.is_none() && !n.listening && n.next_job().is_some())
    }
    /// What the network has to do next. The arrays are filled when it is not `None`; then `drawn` or `listened` is due.
    pub fn job(&mut self, spectrum: &mut [f32], noise: &mut [f32], mine: &mut [f32], wants: &mut [f32], heard: &mut [f32]) -> Job {
        let Some(n) = &mut self.network else { return Job::None };
        if n.busy.is_some() || n.listening { return Job::None }
        n.count();
        if !n.heard && n.speech.len() >= LISTEN * BINS {
            Network::turn(&n.speech, BINS, LISTEN, heard);
            n.listening = true;
            return Job::Listen;
        }
        let Some(pace) = n.next_job() else { return Job::None };
        if n.is_quiet(pace) {
            n.forget(pace.new);
            let mut out = Vec::with_capacity(pace.new * HOP);
            n.joined(&vec![0.0; (pace.new + 1) * HOP], &mut out);
            self.shape(&out);
            return self.job(spectrum, noise, mine, wants, heard);
        }
        let from = HISTORY + pace.sees() - WINDOW;
        Network::turn(&n.frames[from * BINS..], BINS, WINDOW, spectrum);
        n.gain = (LOUD / n.peak).sqrt().clamp(0.5, 20.0);
        for v in spectrum.iter_mut() { *v *= n.gain }
        Network::turn(&n.noise[from * CHANNELS..], CHANNELS, WINDOW, noise);
        mine.copy_from_slice(&n.mine); wants.copy_from_slice(&n.wants);
        n.busy = Some(pace); n.covered = 0;
        Job::Convert
    }
    /// The network's drawing, `WAVE` samples. Without one the pitch alone is changed, so no word gets lost and the
    /// user's own voice is not heard.
    pub fn drawn(&mut self, wave: Option<&[f32]>) {
        let Some(n) = &mut self.network else { return };
        let Some(pace) = n.busy.take() else { return };
        let covered = std::mem::take(&mut n.covered);
        // All of it was heard already in the plain voice.
        if covered >= pace.new { return }
        let new = pace.new - covered;
        n.forget(new);
        let size = (new + 1) * HOP;
        let mut out = Vec::with_capacity(size);
        match wave.filter(|w| w.len() == WAVE && w.iter().all(|v| v.is_finite())) {
            Some(w) => {
                let down = 1.0 / n.gain;
                let w: Vec<f32> = w[(WINDOW - pace.sees() - DRAWN - 1 + covered) * HOP..][..size].iter().map(|v| v * down).collect();
                n.joined(&w, &mut out)
            }
            None => {
                let mut said = vec![0.0; if n.first { HOP } else { 0 }];
                said.extend(self.dry.iter().skip(n.made.saturating_sub(self.went)).take(size + (pace.next + 2) * HOP));
                let mut simple = Vec::new();
                Shifter::new(&recipe(self.number, false, 0.0).shift).run(&said, &mut simple);
                simple.resize(size, 0.0);
                n.joined(&simple, &mut out);
            }
        }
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
        self.keep_up(out.len());
        // More is kept ready from now on. Nobody hears a pause get a little longer.
        if self.owed > 0 && self.playing && self.made.len() >= out.len() && self.made.iter().take(out.len()).all(|v| v.unsigned_abs() < 160) {
            self.owed = self.owed.saturating_sub(out.len());
            out.fill(0); self.tail = 0.0;
            return out.len();
        }
        // The first piece waits a little, so the next ones can be a little late.
        if !self.playing && self.made.len() >= out.len() {
            // After a hitch the wait is already behind.
            let enough = if self.hitches == 0 { self.reserve } else { (self.rate * 0.01) as usize };
            if self.waited >= enough { self.playing = true; self.waited = 0 } else { self.waited += out.len() }
        }
        // After a hitch the talk would stay behind for good: quiet moments are cut out until it caught up.
        let piece = self.network.as_ref().map_or(self.rate * 0.02, |n| (n.pace.new * HOP) as f64 / RATE as f64 * self.rate) as usize;
        if self.made.len() > self.reserve + piece + out.len() * 2 && self.made.iter().take(out.len()).all(|v| v.unsigned_abs() < 160) { self.made.drain(..out.len()); }
        let n = if self.playing { out.len().min(self.made.len()) } else { 0 };
        for (o, v) in out.iter_mut().zip(self.made.drain(..n)) {
            self.fade = (self.fade + 1.0 / FADE).min(1.0);
            self.tail = v as f32 * self.fade;
            *o = self.tail as i16;
        }
        // The sound did not come in time: it dies away instead of cracking, and from now on more is kept ready.
        for o in &mut out[n..] { self.tail *= 0.98; *o = self.tail as i16 }
        if self.playing && n < out.len() { self.playing = false; self.fade = 0.0; self.hitches += 1 }
        // As late as it was once it may be again.
        if self.hitches > 0 && !self.playing && self.network.is_some() {
            self.reserve = (self.reserve + out.len() - n).min((self.rate * 0.15) as usize);
        }
        out.len()
    }
    /// A call goes on even when the network does not.
    fn keep_up(&mut self, count: usize) {
        self.late *= 1.0 - (count as f64 / self.rate / 4.0) as f32;
        let Some(n) = &self.network else { return };
        // It is late from the very beginning: the network was not loaded in time.
        if !self.playing && n.waiting() >= n.pace.sees() + n.pace.new + 3 { self.playing = true; self.waited = 0 }
        let mut is_late = false;
        while self.playing && self.made.len() < count {
            let need = (count - self.made.len()) as f64 / self.rate * RATE as f64 / HOP as f64;
            if !self.cover(need.ceil().clamp(1.0, 4.0) as usize) && !self.cover(1) { break }
            is_late = true;
        }
        if is_late {
            self.late += 1.0;
            let most = (self.rate * 0.06) as usize;
            if self.late > 2.5 && self.reserve < most {
                let more = ((self.rate * 0.01) as usize).min(most - self.reserve);
                self.reserve += more; self.owed += more; self.late = 0.0;
            }
        }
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
        let quiet = vec![0.0; if self.network.is_some() { (Pace::CALM.new * 2 + Pace::CALM.next) * HOP + FRAME } else { 4000 }];
        match &mut self.network { Some(n) => n.x.extend_from_slice(&quiet), None => self.shape(&quiet) }
        if self.shifter.is_some() { if let Some(n) = &mut self.network { n.x.extend_from_slice(&vec![0.0; Pace::CALM.new * HOP]) } }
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
