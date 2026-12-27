//! C interface. Every call is safe from any thread, tolerates null handles and never unwinds into Swift.
use crate::{deleted::{self, Key}, mark, oneshot, protected, store::{self, Loaded}, stories, tabs::Tab, State};
use std::{collections::{hash_map::DefaultHasher, HashMap}, hash::Hasher, ffi::{c_char, CStr}, panic::{catch_unwind, AssertUnwindSafe}, path::PathBuf, ptr, slice, sync::Mutex};

pub struct Pingo { path: PathBuf, state: Mutex<State>, writing: Mutex<()>, seen: Mutex<Seen> }

/// What the filter said about recent texts: a chat asks again about the same ones whenever it is laid out.
#[derive(Default)]
struct Seen { hidden: HashMap<u64, bool>, rules: u64 }
const MAX_SEEN: usize = 4096;

fn guard<T>(fallback: T, f: impl FnOnce() -> T) -> T { catch_unwind(AssertUnwindSafe(f)).unwrap_or(fallback) }

/// # Safety: `h` is null or came from `pingo_open` and is not closed yet.
unsafe fn with<T>(h: *const Pingo, fallback: T, f: impl FnOnce(&mut State) -> T) -> T {
    let Some(p) = (unsafe { h.as_ref() }) else { return fallback };
    guard(fallback, || f(&mut p.state.lock().unwrap_or_else(|e| e.into_inner())))
}
/// # Safety: `p` is null or points to `len` readable bytes.
unsafe fn text<'a>(p: *const u8, len: usize) -> Option<&'a str> {
    if p.is_null() || len > isize::MAX as usize { return None; }
    std::str::from_utf8(unsafe { slice::from_raw_parts(p, len) }).ok()
}
/// Copies only when everything fits; always returns the size needed.
/// # Safety: `out` is null or points to `cap` writable bytes.
unsafe fn give(s: &str, out: *mut u8, cap: usize) -> usize {
    if !out.is_null() && s.len() <= cap { unsafe { ptr::copy_nonoverlapping(s.as_ptr(), out, s.len()) } }
    s.len()
}

/// `status`: 0 loaded, 1 first launch, 2 the old file was damaged and set aside. Null on a disk error.
#[no_mangle]
pub unsafe extern "C" fn pingo_open(path: *const c_char, status: *mut i32) -> *mut Pingo {
    if path.is_null() { return ptr::null_mut(); }
    let Ok(p) = (unsafe { CStr::from_ptr(path) }).to_str() else { return ptr::null_mut() };
    let path = PathBuf::from(p);
    let (state, code) = match guard(None, || store::load(&path).ok()) {
        Some(Loaded::Ok(s)) => (s, 0),
        Some(Loaded::Fresh) => (State::default(), 1),
        Some(Loaded::Damaged) => (State::default(), 2),
        None => return ptr::null_mut(),
    };
    if !status.is_null() { unsafe { *status = code } }
    Box::into_raw(Box::new(Pingo { path, state: Mutex::new(state), writing: Mutex::new(()), seen: Mutex::default() }))
}
#[no_mangle]
pub unsafe extern "C" fn pingo_close(h: *mut Pingo) { if !h.is_null() { drop(unsafe { Box::from_raw(h) }) } }
/// Call off the main thread. The state is locked only while it is copied, not while the disk works.
#[no_mangle]
pub unsafe extern "C" fn pingo_save(h: *const Pingo) -> bool {
    let Some(p) = (unsafe { h.as_ref() }) else { return false };
    let _one = p.writing.lock().unwrap_or_else(|e| e.into_inner());
    let bytes = unsafe { with(h, Vec::new(), |s| store::encode(s)) };
    !bytes.is_empty() && guard(false, || store::save(&p.path, &bytes).is_ok())
}

/// The settings alone, for a copy that outlives the app. Copies only when everything fits; returns the size needed.
#[no_mangle]
pub unsafe extern "C" fn pingo_settings_export(h: *const Pingo, out: *mut u8, cap: usize) -> usize {
    let bytes = unsafe { with(h, Vec::new(), |s| store::encode_settings(s)) };
    if !out.is_null() && bytes.len() <= cap { unsafe { ptr::copy_nonoverlapping(bytes.as_ptr(), out, bytes.len()) } }
    bytes.len()
}
/// Takes the settings from such a copy and keeps the log of deleted messages. False when the copy is damaged.
#[no_mangle]
pub unsafe extern "C" fn pingo_settings_import(h: *const Pingo, p: *const u8, len: usize) -> bool {
    if p.is_null() || len > isize::MAX as usize { return false; }
    let bytes = unsafe { slice::from_raw_parts(p, len) };
    unsafe { with(h, false, |s| {
        let Some(mut new) = store::decode(bytes) else { return false };
        new.deleted = std::mem::take(&mut s.deleted);
        *s = new;
        true
    }) }
}

/// Switches: 0 keep deleted messages, 1 word filter, 2 chats under Face ID, 3 snow in chats, 4 session copies,
/// 5 keep one-time media, 6 keep stories, 7 ignore "restrict saving content", 8 Pingo on the message field,
/// 9 a verification mark in the user's own profile.
#[no_mangle]
pub unsafe extern "C" fn pingo_switch_get(h: *const Pingo, which: u32) -> bool {
    unsafe { with(h, false, |s| match which { 0 => s.keep_deleted, 1 => s.filter_on, 2 => s.lock_on, 3 => s.chat_snow, 4 => s.session_copies, 5 => s.keep_oneshot, 6 => s.keep_stories, 7 => s.ignore_protected, 8 => !s.chat_pet_off, 9 => s.verified, 10 => s.voice_on, 16 => s.pet_snow, 11..=15 => s.ghost & 1 << (which - 11) != 0, _ => false }) }
}
#[no_mangle]
pub unsafe extern "C" fn pingo_switch_set(h: *const Pingo, which: u32, on: bool) {
    unsafe { with(h, (), |s| match which { 0 => s.keep_deleted = on, 1 => s.filter_on = on, 2 => s.lock_on = on, 3 => s.chat_snow = on, 4 => s.session_copies = on, 5 => s.keep_oneshot = on, 6 => s.keep_stories = on, 7 => s.ignore_protected = on, 8 => s.chat_pet_off = !on, 9 => s.verified = on, 10 => s.voice_on = on, 16 => s.pet_snow = on, 11..=15 => s.ghost = s.ghost & !(1 << (which - 11)) | u8::from(on) << (which - 11), _ => {} }) }
}
#[no_mangle]
pub unsafe extern "C" fn pingo_badge_get(h: *const Pingo) -> u32 { unsafe { with(h, 0, |s| s.badge) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_badge_set(h: *const Pingo, badge: u32) { unsafe { with(h, (), |s| s.badge = badge) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_level_get(h: *const Pingo) -> u32 { unsafe { with(h, 0, |s| u32::from(s.level)) } }
/// Four digits are the most Telegram's level badge has room for.
#[no_mangle]
pub unsafe extern "C" fn pingo_level_set(h: *const Pingo, level: u32) { unsafe { with(h, (), |s| s.level = level.min(9999) as u16) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_seal_get(h: *const Pingo) -> u32 { unsafe { with(h, 0, |s| u32::from(s.seal)) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_seal_set(h: *const Pingo, seal: u32) { unsafe { with(h, (), |s| s.seal = seal.min(7) as u8) } }
/// The chosen voice of the microphone; switch 10 turns it on.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_get(h: *const Pingo) -> u32 { unsafe { with(h, 0, |s| u32::from(s.voice)) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_set(h: *const Pingo, voice: u32) { unsafe { with(h, (), |s| s.voice = voice.min(31) as u8) } }
/// Half semitones the voice is moved by, -12 to 12.
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_pitch_get(h: *const Pingo) -> i32 { unsafe { with(h, 0, |s| i32::from(s.voice_pitch)) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_voice_pitch_set(h: *const Pingo, pitch: i32) { unsafe { with(h, (), |s| s.voice_pitch = pitch.clamp(-12, 12) as i8) } }

#[no_mangle]
pub unsafe extern "C" fn pingo_filter_add(h: *const Pingo, p: *const u8, len: usize) -> bool {
    let Some(t) = (unsafe { text(p, len) }) else { return false };
    unsafe { with(h, false, |s| s.filter.add(t)) }
}
#[no_mangle]
pub unsafe extern "C" fn pingo_filter_remove(h: *const Pingo, i: usize) -> bool { unsafe { with(h, false, |s| s.filter.remove(i)) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_filter_count(h: *const Pingo) -> usize { unsafe { with(h, 0, |s| s.filter.rules().len()) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_filter_get(h: *const Pingo, i: usize, out: *mut u8, cap: usize) -> usize {
    unsafe { with(h, 0, |s| s.filter.rules().get(i).map_or(0, |t| give(t, out, cap))) }
}
#[no_mangle]
pub unsafe extern "C" fn pingo_filter_hides(h: *const Pingo, p: *const u8, len: usize) -> bool {
    let Some(t) = (unsafe { text(p, len) }) else { return false };
    let Some(p) = (unsafe { h.as_ref() }) else { return false };
    let rules = unsafe { with(h, None, |s| s.filter_on.then(|| s.filter.changes())) };
    let Some(rules) = rules else { return false };
    let mut hash = DefaultHasher::new();
    hash.write(t.as_bytes());
    let key = hash.finish();
    let mut seen = p.seen.lock().unwrap_or_else(|e| e.into_inner());
    if seen.rules != rules || seen.hidden.len() >= MAX_SEEN { *seen = Seen { hidden: HashMap::new(), rules } }
    if let Some(hidden) = seen.hidden.get(&key) { return *hidden }
    let hidden = unsafe { with(h, false, |s| s.hides_message(t)) };
    seen.hidden.insert(key, hidden);
    hidden
}

#[no_mangle]
pub unsafe extern "C" fn pingo_reply_add(h: *const Pingo, p: *const u8, len: usize) -> bool {
    let Some(t) = (unsafe { text(p, len) }) else { return false };
    unsafe { with(h, false, |s| s.replies.add(t)) }
}
#[no_mangle]
pub unsafe extern "C" fn pingo_reply_edit(h: *const Pingo, i: usize, p: *const u8, len: usize) -> bool {
    let Some(t) = (unsafe { text(p, len) }) else { return false };
    unsafe { with(h, false, |s| s.replies.edit(i, t)) }
}
#[no_mangle]
pub unsafe extern "C" fn pingo_reply_remove(h: *const Pingo, i: usize) -> bool { unsafe { with(h, false, |s| s.replies.remove(i)) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_reply_move(h: *const Pingo, from: usize, to: usize) -> bool { unsafe { with(h, false, |s| s.replies.move_item(from, to)) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_reply_count(h: *const Pingo) -> usize { unsafe { with(h, 0, |s| s.replies.items().len()) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_reply_get(h: *const Pingo, i: usize, out: *mut u8, cap: usize) -> usize {
    unsafe { with(h, 0, |s| s.replies.items().get(i).map_or(0, |t| give(t, out, cap))) }
}

/// `facts`: 1 secret chat, 2 disappearing, 8 chat with auto-delete.
#[no_mangle]
pub unsafe extern "C" fn pingo_deleted_should_keep(h: *const Pingo, facts: u32) -> bool {
    unsafe { with(h, false, |s| deleted::should_keep(s.keep_deleted, facts)) }
}
/// `account` is the number Telegram keeps the account under on this phone.
/// True when an older message of the same account had to go; `old` then names it and the app deletes it for real.
#[no_mangle]
pub unsafe extern "C" fn pingo_deleted_mark(h: *const Pingo, account: i64, peer: i64, space: i32, id: i32, at: i32, old: *mut PingoKey) -> bool {
    let k = unsafe { with(h, None, |s| s.deleted.mark(account, Key { peer, space, id }, at)) };
    if let (Some(k), false) = (k, old.is_null()) { unsafe { *old = PingoKey { peer: k.peer, space: k.space, id: k.id } } }
    k.is_some()
}
#[repr(C)]
pub struct PingoKey { pub peer: i64, pub space: i32, pub id: i32 }
/// Unix time of the deletion, or 0 when the message is not under the ice.
#[no_mangle]
pub unsafe extern "C" fn pingo_deleted_time(h: *const Pingo, account: i64, peer: i64, space: i32, id: i32) -> i32 {
    unsafe { with(h, 0, |s| s.deleted.time(account, Key { peer, space, id }).unwrap_or(0)) }
}
#[no_mangle]
pub unsafe extern "C" fn pingo_deleted_forget(h: *const Pingo, account: i64, peer: i64, space: i32, id: i32) -> bool {
    unsafe { with(h, false, |s| s.deleted.forget(account, Key { peer, space, id })) }
}
/// The marked messages of one chat. Returns how many there are; copies them only when all fit.
#[no_mangle]
pub unsafe extern "C" fn pingo_deleted_list(h: *const Pingo, account: i64, peer: i64, out: *mut PingoKey, cap: usize) -> usize {
    let keys = unsafe { with(h, Vec::new(), |s| s.deleted.of_peer(account, peer)) };
    if !out.is_null() && keys.len() <= cap { for (i, k) in keys.iter().enumerate() { unsafe { *out.add(i) = PingoKey { peer: k.peer, space: k.space, id: k.id } } } }
    keys.len()
}

#[no_mangle]
pub unsafe extern "C" fn pingo_lock_set(h: *const Pingo, peer: i64, on: bool) { unsafe { with(h, (), |s| s.lock.set(peer, on)) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_lock_contains(h: *const Pingo, peer: i64) -> bool { unsafe { with(h, false, |s| s.lock.contains(peer)) } }
/// If the core fails the chat counts as locked.
#[no_mangle]
pub unsafe extern "C" fn pingo_lock_is_locked(h: *const Pingo, peer: i64) -> bool { unsafe { with(h, true, |s| s.chat_is_locked(peer)) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_lock_unlock(h: *const Pingo) { unsafe { with(h, (), |s| s.lock.unlock()) } }
#[no_mangle]
pub unsafe extern "C" fn pingo_lock_relock(h: *const Pingo) { unsafe { with(h, (), |s| s.lock.relock()) } }

/// Tabs: 0 contacts, 1 calls.
#[no_mangle]
pub unsafe extern "C" fn pingo_tab_hidden(h: *const Pingo, tab: u32) -> bool {
    unsafe { with(h, false, |s| Tab::from_raw(tab).is_some_and(|t| s.tabs.is_hidden(t))) }
}
#[no_mangle]
pub unsafe extern "C" fn pingo_tab_set_hidden(h: *const Pingo, tab: u32, hidden: bool) {
    unsafe { with(h, (), |s| if let Some(t) = Tab::from_raw(tab) { s.tabs.set(t, hidden) }) }
}

#[no_mangle]
pub unsafe extern "C" fn pingo_mark_has(p: *const u8, len: usize) -> bool { unsafe { text(p, len) }.is_some_and(mark::has) }
#[no_mangle]
pub unsafe extern "C" fn pingo_mark_strip(p: *const u8, len: usize, out: *mut u8, cap: usize) -> usize {
    unsafe { text(p, len) }.map_or(0, |t| unsafe { give(&mark::strip(t), out, cap) })
}
/// 0 when the text must stay as it is.
#[no_mangle]
pub unsafe extern "C" fn pingo_mark_add(p: *const u8, len: usize, limit: usize, out: *mut u8, cap: usize) -> usize {
    unsafe { text(p, len) }.and_then(|t| mark::add(t, limit)).map_or(0, |t| unsafe { give(&t, out, cap) })
}

/// `facts`: 1 secret chat, 2 open-once, 4 self-destruct timer, 8 sent by this user.
#[no_mangle]
pub unsafe extern "C" fn pingo_oneshot_should_keep(h: *const Pingo, facts: u32) -> bool {
    unsafe { with(h, false, |s| oneshot::should_keep(s.keep_oneshot, facts)) }
}

/// `facts`: 1 forbids copy, 2 forbids forward, 4 close friends.
#[no_mangle]
pub unsafe extern "C" fn pingo_stories_allow_capture(h: *const Pingo, facts: u32) -> bool {
    unsafe { with(h, false, |s| stories::allow_capture(s.keep_stories, facts)) }
}

/// `facts`: 1 no-forwards flag is on, 2 secret chat.
#[no_mangle]
pub unsafe extern "C" fn pingo_protected_allow(h: *const Pingo, facts: u32) -> bool {
    unsafe { with(h, false, |s| protected::allow(s.ignore_protected, facts)) }
}

/// About when the account with this number was made: year * 100 + month, or 0 when that cannot be told.
#[no_mangle]
pub extern "C" fn pingo_account_made(id: i64) -> i32 {
    crate::age::made(id).map_or(0, |(year, month)| year * 100 + month)
}
