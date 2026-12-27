//! Small streaming tools: a resampler, filters, a Fourier transform, random numbers.
use std::f32::consts::PI;

/// Any rate to any rate, with a windowed sinc read from a table.
pub struct Resampler { step: f64, at: f64, half: usize, table: Vec<f32>, past: Vec<f32> }
const PHASES: usize = 64;
impl Resampler {
    pub fn new(from: f64, to: f64) -> Self {
        let cut = (to / from).min(1.0) as f32 * 0.94;
        let half = (12.0 / cut).ceil() as usize;
        let mut table = Vec::with_capacity((PHASES + 1) * half * 2);
        for phase in 0..=PHASES {
            let row = table.len();
            for i in 0..half * 2 {
                let x = i as f32 - (half as f32 - 1.0) - phase as f32 / PHASES as f32;
                let window = (0.5 * PI * x / half as f32).cos().max(0.0).powi(2);
                table.push(if x.abs() < 1e-6 { cut } else { (PI * x * cut).sin() / (PI * x) } * window);
            }
            let sum: f32 = table[row..].iter().sum();
            for v in &mut table[row..] { *v /= sum }
        }
        Self { step: from / to, at: 0.0, half, table, past: vec![0.0; half - 1] }
    }
    pub fn feed(&mut self, x: impl Iterator<Item = f32>, out: &mut Vec<f32>) {
        self.past.extend(x);
        let width = self.half * 2;
        while self.at as usize + width <= self.past.len() {
            let i = self.at as usize;
            let phase = (self.at - i as f64) as f32 * PHASES as f32;
            let row = (phase as usize).min(PHASES - 1);
            let mix = phase - row as f32;
            let a = &self.table[row * width..][..width];
            let b = &self.table[(row + 1) * width..][..width];
            let y: f32 = self.past[i..i + width].iter().zip(a.iter().zip(b)).map(|(x, (a, b))| x * (a + (b - a) * mix)).sum();
            out.push(y);
            self.at += self.step;
        }
        let used = (self.at as usize).min(self.past.len());
        self.past.drain(..used);
        self.at -= used as f64;
    }
}

/// Second order filter.
#[derive(Clone)]
pub struct Biquad { b: [f32; 3], a: [f32; 2], z: [f32; 2] }
impl Biquad {
    pub fn low(hz: f32, q: f32, rate: f32) -> Self {
        let w = 2.0 * PI * hz / rate; let (s, c) = w.sin_cos(); let k = s / (2.0 * q); let a0 = 1.0 + k;
        Self { b: [(1.0 - c) / 2.0 / a0, (1.0 - c) / a0, (1.0 - c) / 2.0 / a0], a: [-2.0 * c / a0, (1.0 - k) / a0], z: [0.0; 2] }
    }
    pub fn high(hz: f32, q: f32, rate: f32) -> Self {
        let w = 2.0 * PI * hz / rate; let (s, c) = w.sin_cos(); let k = s / (2.0 * q); let a0 = 1.0 + k;
        Self { b: [(1.0 + c) / 2.0 / a0, -(1.0 + c) / a0, (1.0 + c) / 2.0 / a0], a: [-2.0 * c / a0, (1.0 - k) / a0], z: [0.0; 2] }
    }
    /// Louder by `db` above `hz`.
    pub fn bright(hz: f32, db: f32, rate: f32) -> Self {
        let g = (db / 40.0 * std::f32::consts::LN_10).exp(); let w = 2.0 * PI * hz.min(rate * 0.45) / rate; let (s, c) = w.sin_cos();
        let q = (2.0 * g).sqrt() * s; let (p, m) = (g + 1.0, g - 1.0); let a0 = p - m * c + q;
        Self { b: [g * (p + m * c + q) / a0, -2.0 * g * (m + p * c) / a0, g * (p + m * c - q) / a0], a: [2.0 * (m - p * c) / a0, (p - m * c - q) / a0], z: [0.0; 2] }
    }
    #[inline]
    pub fn run(&mut self, x: f32) -> f32 {
        let y = self.b[0] * x + self.z[0];
        self.z[0] = self.b[1] * x - self.a[0] * y + self.z[1];
        self.z[1] = self.b[2] * x - self.a[1] * y;
        y
    }
}

/// Sizes of the 513 frequencies in 1024 samples under a Hann window.
pub struct Spectrum { window: Vec<f32>, turn: Vec<(f32, f32)>, re: Vec<f32>, im: Vec<f32> }
pub const FRAME: usize = 1024;
pub const BINS: usize = FRAME / 2 + 1;
impl Spectrum {
    pub fn new() -> Self {
        let n = FRAME as f32;
        Self {
            window: (0..FRAME).map(|i| 0.5 - 0.5 * (2.0 * PI * i as f32 / n).cos()).collect(),
            turn: (0..FRAME / 2).map(|i| { let (s, c) = (-2.0 * PI * i as f32 / n).sin_cos(); (c, s) }).collect(),
            re: vec![0.0; FRAME], im: vec![0.0; FRAME],
        }
    }
    pub fn run(&mut self, x: &[f32], out: &mut Vec<f32>) {
        for i in 0..FRAME {
            let j = (i as u32).reverse_bits() as usize >> (32 - FRAME.trailing_zeros());
            self.re[j] = x[i] * self.window[i];
            self.im[j] = 0.0;
        }
        let mut half = 1;
        while half < FRAME {
            let stride = FRAME / 2 / half;
            for start in (0..FRAME).step_by(half * 2) {
                for k in 0..half {
                    let (c, s) = self.turn[k * stride];
                    let (a, b) = (start + k, start + k + half);
                    let (r, i) = (self.re[b] * c - self.im[b] * s, self.re[b] * s + self.im[b] * c);
                    self.re[b] = self.re[a] - r; self.im[b] = self.im[a] - i;
                    self.re[a] += r; self.im[a] += i;
                }
            }
            half *= 2;
        }
        out.extend(self.re[..BINS].iter().zip(&self.im).map(|(r, i)| (r * r + i * i + 1e-6).sqrt()));
    }
}

/// Bell-shaped random numbers.
pub struct Noise(u64);
impl Noise {
    pub fn new() -> Self { Self(0x9E37_79B9_7F4A_7C15) }
    pub fn even(&mut self) -> f32 {
        self.0 ^= self.0 << 13; self.0 ^= self.0 >> 7; self.0 ^= self.0 << 17;
        (self.0 >> 40) as f32 / (1u64 << 24) as f32
    }
    pub fn next(&mut self) -> f32 {
        let r = (-2.0 * (1.0 - self.even()).max(1e-7).ln()).sqrt();
        r * (2.0 * PI * self.even()).cos()
    }
}

/// Silence between words stays silent, and the voice is as loud as the person really speaks.
pub struct Leveller { env: Biquad, open: Biquad, peak: f32, heard: f32, made: f32, gain: f32 }
impl Leveller {
    pub fn new(rate: f32) -> Self {
        Self { env: Biquad::low(25.0, 0.7, rate), open: Biquad::low(30.0, 0.6, rate), peak: 1e-6, heard: 0.0, made: 0.0, gain: 1.0 }
    }
    pub fn gain(&self) -> f32 { self.gain }
    #[inline]
    pub fn run(&mut self, original: f32, y: f32) -> f32 {
        let e = self.env.run(y * y).max(0.0);
        self.peak = (self.peak * 0.999_99).max(e).max(1e-6);
        let loud = (e / self.peak).sqrt();
        let open = self.open.run((loud / 0.012 - 1.0).clamp(0.0, 1.0)).clamp(0.0, 1.0);
        if loud > 0.15 {
            self.heard += (original * original - self.heard) * 0.000_1;
            self.made += (y * y - self.made) * 0.000_1;
            let want = (self.heard / self.made.max(1e-9)).sqrt().clamp(0.4, 3.0);
            self.gain += (want - self.gain) * 0.000_3;
        }
        let z = y * open * self.gain;
        // Straight up to half of full scale, then bends instead of cracking.
        if z.abs() < 0.5 { z } else { z.signum() * (0.5 + 0.5 * ((z.abs() - 0.5) / 0.5).tanh()) }
    }
}

/// Finds the sounds made without the voice, such as s, sh, ch and f. They say nothing about who speaks, and the network
/// blurs them, so they are taken from the original.
pub struct Breath { high: Biquad, all: f32, hiss: f32, peak: f32, near: f32, ahead: usize }
impl Breath {
    pub fn new(rate: f32) -> Self {
        let ms = 6.0 * rate / 1000.0;
        Self { high: Biquad::high(2500.0, 0.707, rate), all: 0.0, hiss: 0.0, peak: 1e-6, near: 1.0 / ms, ahead: ms as usize }
    }
    /// It wants to hear so many samples ahead of the one it answers for.
    pub fn ahead(&self) -> usize { self.ahead }
    /// How much of the original to take, up to 1.
    #[inline]
    pub fn run(&mut self, x: f32) -> f32 {
        let h = self.high.run(x);
        self.hiss += (h * h - self.hiss) * self.near;
        self.all += (x * x - self.all) * self.near;
        self.peak = (self.peak * 0.999_99).max(self.all).max(1e-6);
        // Hiss of the room is not speech.
        let loud = ((self.all / self.peak).sqrt() / 0.03 - 0.7).clamp(0.0, 1.0);
        ((self.hiss / (self.all + 1e-9) - 0.25) / 0.3).clamp(0.0, 1.0) * loud
    }
}
