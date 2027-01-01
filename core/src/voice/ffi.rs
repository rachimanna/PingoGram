//! C interface of the voices. A null voice means the one of the call that is going on.
use super::{Job, Pace, Voice, CHANNELS, COUNT, LISTEN, PERSON, SPECTRUM, WAVE, WINDOW};
use std::{ptr, slice, sync::{Condvar, Mutex, MutexGuard}, time::{Duration, Instant}};

pub struct PingoVoice(Mutex<Voice>);

/// The call that is going on: its sound comes on the system's own thread, the network runs on one of the app's.
struct Live {
    voice: Option<u32>, higher: f32, network: u32, pace: Pace, engine: Option<Voice>, mine: Option<[f32; PERSON]>, called: bool,
    /// What sounded before the choice changed goes on until the new voice is ready. The number counts its samples.
    old: Option<(Option<Voice>, usize)>, spare: Vec<i16>,
    /// Counts engines, so an answer for one never reaches another.
    count: u64, asked: Option<u64>,
    /// When the microphone was last heard.
    last: Option<Instant>,
}
static LIVE: Mutex<Live> = Mutex::new(Live {
    voice: None, higher: 0.0, network: 0, pace: Pace::CALM, engine: None, mine: None, called: false, old: None, spare: Vec::new(), count: 0, asked: None, last: None,
});
static BELL: Condvar = Condvar::new();
impl Live {
    /// The next sound makes a new engine. A call that is going on hears the old one until then.
    fn renew(&mut self) {
        let was = self.engine.take();
        if self.is_talking() && self.old.is_none() { self.old = Some((was, 0)) }
        self.count += 1;
    }
    fn is_talking(&self) -> bool { self.last.is_some_and(|t| t.elapsed() < Duration::from_millis(300)) }
    /// The engine the job belongs to: the new one, or the old one while it still speaks.
    fn asked(&mut self) -> Option<&mut Voice> {
        if self.asked == Some(self.count) { return self.engine.as_mut() }
        if self.asked == Some(0) { return self.old.as_mut()?.0.as_mut() }
        None
    }
    fn is_due(&self) -> bool {
        self.engine.as_ref().is_some_and(Voice::is_due) || self.old.as_ref().is_some_and(|o| o.0.as_ref().is_some_and(Voice::is_due))
    }
}

fn live() -> MutexGuard<'static, Live> { LIVE.lock().unwrap_or_else(|e| e.into_inner()) }
fn rate_is_fine(rate: f64) -> bool { (8000.0..=96000.0).contains(&rate) }
/// # Safety: `h` is null or came from `pingo_voice_open` and is not closed yet.
unsafe fn with<T>(h: *const PingoVoice, f: impl FnOnce(&mut Voice) -> T) -> Option<T> {
    match unsafe { h.as_ref() } {
        Some(v) => Some(f(&mut v.0.lock().unwrap_or_else(|e| e.into_inner()))),
        None => live().asked().map(f),
    }
}
/// # Safety: `p` is null or points to `PERSON` numbers.
unsafe fn someone(p: *const f32) -> Option<[f32; PERSON]> {
    if p.is_null() { return None }
    let mut who = [0.0; PERSON];
    who.copy_from_slice(unsafe { slice::from_raw_parts(p, PERSON) });
    who.iter().all(|v| v.is_finite()).then_some(who)
}

#[no_mangle]
pub extern "C" fn pingo_voice_needs_network(voice: u32) -> bool { voice < COUNT && super::needs_network(voice) }
/// For a recording: `higher` is in semitones; what goes in comes out as long as it was. `mine` is how the user sounds, or null.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_open(voice: u32, higher: f32, network: bool, rate: f64, mine: *const f32) -> *mut PingoVoice {
    if voice >= COUNT || !higher.is_finite() || !rate_is_fine(rate) { return ptr::null_mut() }
    Box::into_raw(Box::new(PingoVoice(Mutex::new(Voice::tuned(voice, higher, network, false, rate, unsafe { someone(mine) })))))
}
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_close(h: *mut PingoVoice) { if !h.is_null() { drop(unsafe { Box::from_raw(h) }) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_push(h: *const PingoVoice, x: *const i16, n: usize) {
    if h.is_null() || x.is_null() || n == 0 || n > isize::MAX as usize / 2 { return }
    unsafe { with(h, |v| v.push(slice::from_raw_parts(x, n))) };
}
/// Returns how many samples were ready.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_pull(h: *const PingoVoice, out: *mut i16, cap: usize) -> usize {
    if h.is_null() || out.is_null() || cap == 0 || cap > isize::MAX as usize / 2 { return 0 }
    unsafe { with(h, |v| v.pull(slice::from_raw_parts_mut(out, cap))) }.unwrap_or(0)
}
/// The recording is over; do the jobs that are left, call `flush`, then pull the end.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_finish(h: *const PingoVoice) { if !h.is_null() { unsafe { with(h, Voice::finish) }; } }
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_flush(h: *const PingoVoice) { if !h.is_null() { unsafe { with(h, Voice::flush) }; } }
/// 0 nothing to do. 1 the voice network is due: `spectrum` 513 x 48, `noise` 192 x 48, `mine` and `wants` 256 numbers.
/// 2 the network that knows who speaks: `heard` 513 x 172.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_job(h: *const PingoVoice, spectrum: *mut f32, noise: *mut f32, mine: *mut f32, wants: *mut f32, heard: *mut f32) -> u32 {
    if [spectrum, noise, mine, wants, heard].iter().any(|p| p.is_null()) { return 0 }
    if h.is_null() {
        let mut l = live();
        l.asked = if l.engine.as_ref().is_some_and(Voice::is_due) { Some(l.count) } else { Some(0) };
    }
    let job = unsafe { with(h, |v| v.job(
        slice::from_raw_parts_mut(spectrum, WINDOW * SPECTRUM), slice::from_raw_parts_mut(noise, WINDOW * CHANNELS),
        slice::from_raw_parts_mut(mine, PERSON), slice::from_raw_parts_mut(wants, PERSON), slice::from_raw_parts_mut(heard, LISTEN * SPECTRUM))) };
    match job { Some(Job::Convert) => 1, Some(Job::Listen) => 2, _ => 0 }
}
/// The answer to job 1: 6144 samples, or null when the network failed.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_drawn(h: *const PingoVoice, wave: *const f32) {
    let wave = (!wave.is_null()).then(|| unsafe { slice::from_raw_parts(wave, WAVE) });
    unsafe { with(h, |v| v.drawn(wave)) };
}
/// The answer to job 2: 256 numbers, or null. True when they are good to keep for the next time.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_listened(h: *const PingoVoice, who: *const f32) -> bool {
    let who = unsafe { someone(who) };
    let known = unsafe { with(h, |v| v.listened(who.as_ref().map(|w| &w[..]))) }.flatten();
    if known.is_some() { live().mine = known }
    known.is_some()
}

/// The voice of calls: its number, or anything negative for the user's own. `mine` may be null.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_live_set(voice: i32, higher: f32, mine: *const f32) {
    let voice = u32::try_from(voice).ok().filter(|v| *v < COUNT);
    let mut l = live();
    if let Some(m) = unsafe { someone(mine) } { l.mine = Some(m) }
    let higher = if higher.is_finite() { higher } else { 0.0 };
    if l.voice != voice || l.higher != higher { l.voice = voice; l.higher = higher; l.renew() }
    drop(l); BELL.notify_all();
}
/// 0 the networks are not loaded, 1 they are, 2 this phone is too slow for them.
#[no_mangle]
pub extern "C" fn pingo_voice_live_network(state: u32) {
    let mut l = live();
    if l.network != state {
        // While they load, the pitch alone is changed, and that is also what is left when they go.
        let is_other = (l.network == 1) != (state == 1);
        l.network = state;
        if is_other && l.voice.is_some_and(super::needs_network) { l.renew() }
    }
}
/// How short the pieces of a call are: from 0, long ones, to 3, the shortest, for the least delay.
#[no_mangle]
pub extern "C" fn pingo_voice_live_pace(quick: u32) {
    let mut l = live();
    l.pace = match quick { 0 => Pace::CALM, 1 => Pace::QUICK, 2 => Pace::QUICKER, _ => Pace::QUICKEST };
    let pace = l.pace;
    if let Some(e) = &mut l.engine { e.set_pace(pace) }
}
/// Whether a call with a living voice goes on: the networks have to stay, also while the user only listens.
#[no_mangle]
pub extern "C" fn pingo_voice_live_goes_on() -> bool {
    let l = live();
    l.voice.is_some_and(super::needs_network) && l.last.is_some_and(|t| t.elapsed() < Duration::from_secs(20))
}
/// Changes the microphone's sound in place. Meant for the thread the sound comes on.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_live_filter(x: *mut i16, n: usize, rate: i32) {
    if x.is_null() || n == 0 || n > 1 << 16 || !rate_is_fine(rate as f64) { return }
    let mut guard = live(); let l = &mut *guard;
    // What is left of an earlier call has no place in this one.
    if !l.is_talking() { l.old = None }
    l.last = Some(Instant::now());
    if l.voice.is_none() && l.old.is_none() { return }
    let x = unsafe { slice::from_raw_parts_mut(x, n) };
    let rate = rate as f64;
    if l.old.as_ref().is_some_and(|o| o.0.as_ref().is_some_and(|e| e.rate() != rate)) { l.old = None }
    let mut spare = std::mem::take(&mut l.spare);
    if let Some((was, _)) = &mut l.old {
        spare.clear(); spare.extend_from_slice(x);
        if let Some(e) = was { e.push(&spare); e.pull(&mut spare); }
    }
    let mut is_ready = true;
    if let Some(voice) = l.voice {
        if l.engine.as_ref().is_none_or(|e| e.rate() != rate) {
            let mut e = Voice::tuned(voice, l.higher, l.network == 1, true, rate, l.mine);
            e.set_pace(l.pace);
            l.engine = Some(e);
            l.count += 1;
        }
        if let Some(engine) = l.engine.as_mut() { engine.push(x); engine.pull(x); is_ready = engine.is_playing() }
    }
    if let Some((_, waited)) = &mut l.old {
        *waited += n;
        // The new voice is there, or never comes: one sound goes over into the other.
        let is_last = is_ready || *waited as f64 > rate * 1.5;
        for (i, (new, old)) in x.iter_mut().zip(&spare).enumerate() {
            let up = if is_last { (i + 1) as f32 / n as f32 } else { 0.0 };
            *new = (*new as f32 * up + *old as f32 * (1.0 - up)) as i16;
        }
        if is_last { l.old = None }
    }
    l.spare = spare;
    let news = !l.called;
    l.called = true;
    if l.is_due() || (news && l.network == 0) { drop(guard); BELL.notify_all() }
}
/// Waits for work: 1 a call needs the networks loaded, 2 there is a job. 0 after `ms` without any; 0 `ms` waits for ever.
#[no_mangle]
pub extern "C" fn pingo_voice_live_wait(ms: u32) -> u32 {
    let mut l = live();
    loop {
        let needs = l.voice.is_some_and(super::needs_network);
        if needs && l.network == 0 && l.called { l.called = false; return 1 }
        if l.network == 1 && l.is_due() { return 2 }
        if ms == 0 { l = BELL.wait(l).unwrap_or_else(|e| e.into_inner()); continue }
        let (next, late) = BELL.wait_timeout(l, Duration::from_millis(ms.into())).unwrap_or_else(|e| e.into_inner());
        l = next;
        if late.timed_out() { l.called = false; return 0 }
    }
}
