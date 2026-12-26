//! C interface of the voices. A null voice means the one of the call that is going on.
use super::{Job, Voice, CHANNELS, COUNT, LISTEN, PERSON, SPECTRUM, WAVE, WINDOW};
use std::{ptr, slice, sync::{Condvar, Mutex, MutexGuard}, time::Duration};

pub struct PingoVoice(Mutex<Voice>);

/// The call that is going on: its sound comes on the system's own thread, the network runs on one of the app's.
struct Live { voice: Option<u32>, higher: f32, network: u32, engine: Option<Voice>, mine: Option<[f32; PERSON]>, called: bool }
static LIVE: Mutex<Live> = Mutex::new(Live { voice: None, higher: 0.0, network: 0, engine: None, mine: None, called: false });
static BELL: Condvar = Condvar::new();

fn live() -> MutexGuard<'static, Live> { LIVE.lock().unwrap_or_else(|e| e.into_inner()) }
fn rate_is_fine(rate: f64) -> bool { (8000.0..=96000.0).contains(&rate) }
/// # Safety: `h` is null or came from `pingo_voice_open` and is not closed yet.
unsafe fn with<T>(h: *const PingoVoice, f: impl FnOnce(&mut Voice) -> T) -> Option<T> {
    match unsafe { h.as_ref() } {
        Some(v) => Some(f(&mut v.0.lock().unwrap_or_else(|e| e.into_inner()))),
        None => live().engine.as_mut().map(f),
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
    if l.voice != voice || l.higher != higher { l.voice = voice; l.higher = higher; l.engine = None; }
    drop(l); BELL.notify_all();
}
/// 0 the networks are not loaded, 1 they are, 2 this phone is too slow for them.
#[no_mangle]
pub extern "C" fn pingo_voice_live_network(state: u32) {
    let mut l = live();
    if l.network != state { l.network = state; if l.voice.is_some_and(super::needs_network) { l.engine = None } }
}
/// Changes the microphone's sound in place. Meant for the thread the sound comes on.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_live_filter(x: *mut i16, n: usize, rate: i32) {
    if x.is_null() || n == 0 || n > 1 << 16 || !rate_is_fine(rate as f64) { return }
    let mut guard = live(); let l = &mut *guard;
    let Some(voice) = l.voice else { return };
    let network = l.network == 1;
    if l.engine.as_ref().is_none_or(|e| e.rate() != rate as f64) { l.engine = Some(Voice::tuned(voice, l.higher, network, true, rate as f64, l.mine)) }
    let Some(engine) = l.engine.as_mut() else { return };
    let x = unsafe { slice::from_raw_parts_mut(x, n) };
    engine.push(x); engine.pull(x);
    let news = !l.called;
    l.called = true;
    if engine.is_due() || (news && l.network == 0) { drop(guard); BELL.notify_all() }
}
/// Waits for work: 1 a call needs the networks loaded, 2 there is a job. 0 after `ms` without any; 0 `ms` waits for ever.
#[no_mangle]
pub extern "C" fn pingo_voice_live_wait(ms: u32) -> u32 {
    let mut l = live();
    loop {
        let needs = l.voice.is_some_and(super::needs_network);
        if needs && l.network == 0 && l.called { l.called = false; return 1 }
        if needs && l.network == 1 && l.engine.as_ref().is_some_and(Voice::is_due) { return 2 }
        if ms == 0 { l = BELL.wait(l).unwrap_or_else(|e| e.into_inner()); continue }
        let (next, late) = BELL.wait_timeout(l, Duration::from_millis(ms.into())).unwrap_or_else(|e| e.into_inner());
        l = next;
        if late.timed_out() { l.called = false; return 0 }
    }
}
