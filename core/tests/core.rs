use pingo_core::{deleted::*, filter::WordFilter, lock::ChatLock, replies::QuickReplies, store::*, tabs::*, State};

fn filter(rules: &[&str]) -> WordFilter { let mut f = WordFilter::default(); for r in rules { assert!(f.add(r), "{r}"); } f }

#[test] fn filter_whole_words_any_case() {
    let f = filter(&["реклама", "Ёлка"]);
    for t in ["РЕКЛАМА!", "это,реклама.", "елка", "ёЛкА", "рекла\u{301}ма", "рек\u{200b}лама"] { assert!(f.matches(t), "{t}"); }
    for t in ["рекламация", "", "привет", "антиреклама"] { assert!(!f.matches(t), "{t}"); }
}
#[test] fn filter_prefix_phrase_emoji() {
    let f = filter(&["казино*", "быстрый заработок", "🎰"]);
    for t in ["в Казиношку", "Быстрый   ЗАРАБОТОК тут", "крути🎰"] { assert!(f.matches(t), "{t}"); }
    for t in ["мегаказино", "быстрый и заработок"] { assert!(!f.matches(t), "{t}"); }
}
#[test] fn filter_rejects_bad_rules() {
    let mut f = filter(&["спам"]);
    assert!(!f.add("  ") && !f.add("СПАМ") && !f.add(&"а".repeat(200)) && !f.remove(5));
    assert!(f.add("спам*") && f.remove(0) && f.matches("спамер"));
    assert!(f.remove(0) && !f.matches("спам"));
}
#[test] fn replies_order_and_limits() {
    let mut r = QuickReplies::default();
    for t in ["а", "б", "в"] { assert!(r.add(t)); }
    assert!(r.move_item(2, 0) && r.items() == ["в", "а", "б"]);
    assert!(!r.add(" \n") && !r.add(&"я".repeat(4097)) && !r.edit(9, "x") && !r.move_item(0, 3));
    assert!(r.add(&"😀".repeat(2048)) && !r.add(&"😀".repeat(2049)));
}
#[test] fn deleted_respects_privacy() {
    assert!(should_keep(true, 0) && !should_keep(false, 0));
    for f in [fact::SECRET_CHAT, fact::DISAPPEARING, fact::AUTO_DELETE] { assert!(!should_keep(true, f)); }
}
#[test]
fn bulk_forget_preserves_order_and_round_trips() {
    let mut state = State::default();
    let key = |id| Key { peer: 9, space: 0, id };
    for id in 0..MAX_KEPT as i32 {
        state.deleted.mark(1, key(id), 20);
    }
    state.deleted.mark(2, key(0), 30);
    for id in (0..MAX_KEPT as i32).step_by(2) {
        assert!(state.deleted.forget(1, key(id)));
    }
    state.deleted.mark(1, key(0), 40);
    let list = state.deleted.of_peer(1, 9);
    assert_eq!(list.len(), MAX_KEPT / 2 + 1);
    assert_eq!(list.first(), Some(&key(1)));
    assert_eq!(list.last(), Some(&key(0)));
    assert_eq!(decode(&encode(&state)).as_ref(), Some(&state));
    state.deleted.forget_peer(1, 9);
    assert_eq!(state.deleted.time(2, key(0)), Some(30));
    assert_eq!(state.deleted.len(), 1);
}

#[test] fn deleted_makes_room() {
    let mut d = DeletedLog::default(); let k = |id| Key { peer: 1, space: 0, id };
    for i in 0..MAX_KEPT as i32 { assert_eq!(d.mark(3, k(i), i + 1), None); }
    assert_eq!(d.mark(3, k(-1), 5), Some(k(0)));
    assert_eq!((d.time(3, k(0)), d.time(3, k(-1)), d.len()), (None, Some(5), MAX_KEPT));
    d.mark(3, k(-1), 99); assert_eq!(d.time(3, k(-1)), Some(5));
    assert!(d.forget(3, k(-1)) && !d.forget(3, k(-1))); d.forget_peer(3, 1); assert!(d.is_empty());
}
#[test] fn filter_remembers_answers_until_the_rules_change() {
    use pingo_core::ffi::*; let c = std::ffi::CString::new("/nonexistent-pingo/x").unwrap(); let t = "купи слона";
    unsafe {
        let h = pingo_open(c.as_ptr(), std::ptr::null_mut()); if h.is_null() { return } let hides = || pingo_filter_hides(h, t.as_ptr(), t.len()); let w = "слона";
        assert!(!hides()); pingo_switch_set(h, 1, true); assert!(!hides() && !hides()); assert!(pingo_filter_add(h, w.as_ptr(), w.len())); assert!(hides() && hides());
        pingo_switch_set(h, 1, false); assert!(!hides()); pingo_switch_set(h, 1, true); assert!(hides()); assert!(pingo_filter_remove(h, 0)); assert!(!hides());
        let mut old = std::mem::zeroed(); for i in 0..3 { pingo_deleted_mark(h, 2, 5, 0, i, 1, &mut old); } let mut keys: [PingoKey; 3] = std::mem::zeroed();
        assert_eq!((pingo_deleted_list(h, 2, 5, std::ptr::null_mut(), 0), pingo_deleted_list(h, 2, 5, keys.as_mut_ptr(), 3), pingo_deleted_list(h, 3, 5, keys.as_mut_ptr(), 3)), (3, 3, 0)); assert_eq!(keys[2].id, 2);
        pingo_close(h);
    }
}
#[test] fn accounts_do_not_mix() {
    let mut d = DeletedLog::default(); let k = |id| Key { peer: 1, space: 0, id };
    d.mark(3, k(7), 70); assert_eq!((d.time(3, k(7)), d.time(4, k(7))), (Some(70), None));
    for i in 0..=MAX_KEPT as i32 { assert_eq!(d.mark(4, k(i), 1).is_some(), i == MAX_KEPT as i32); }
    assert_eq!(d.time(3, k(7)), Some(70)); d.forget_peer(4, 1); assert_eq!((d.len(), d.time(3, k(7))), (1, Some(70)));
}
#[test] fn a_file_of_the_first_version_opens() {
    let mut b = encode_settings(&State { chat_snow: true, ..Default::default() }); b.truncate(b.len() - 12); b.extend(1u32.to_le_bytes()); b.extend(5i64.to_le_bytes()); for v in [0i32, 9, 77] { b.extend(v.to_le_bytes()) }
    let sum = b.iter().fold(0xcbf2_9ce4_8422_2325u64, |h, x| (h ^ u64::from(*x)).wrapping_mul(0x0100_0000_01b3)); b.extend(sum.to_le_bytes());
    let s = decode(&b).unwrap(); let k = Key { peer: 5, space: 0, id: 9 };
    assert!(s.chat_snow && s.deleted.time(1, k) == Some(77) && s.deleted.time(2, k) == Some(77)); assert_eq!(decode(&encode(&s)), Some(s));
}
#[test] fn many_rules_load_at_once() {
    let mut s = State::default(); for i in 0..500 { assert!(s.filter.add(&format!("слово{i}"))); } let b = encode(&s);
    let t = std::time::Instant::now(); let s = decode(&b).unwrap(); assert!(t.elapsed().as_millis() < 100, "{:?}", t.elapsed()); assert!(s.filter.rules().len() == 500 && s.filter.matches("вот слово499"));
}
#[test] fn lock_starts_closed() {
    let mut l = ChatLock::default(); l.set(7, true);
    assert!(l.is_locked(7) && !l.is_locked(8)); l.unlock(); assert!(!l.is_locked(7)); l.relock(); assert!(l.is_locked(7));
}
#[test] fn tabs_cannot_hide_chats_or_settings() {
    assert!(Tab::from_raw(2).is_none()); let mut t = HiddenTabs::from_bits(u32::MAX); assert_eq!(t.bits(), 3);
    t.set(Tab::Calls, false); assert!(t.is_hidden(Tab::Contacts) && !t.is_hidden(Tab::Calls));
}
fn sample() -> State {
    let mut s = State { keep_deleted: true, lock_on: true, chat_snow: true, session_copies: true, chat_pet_off: true, badge: 2, level: 9999, verified: true, seal: 5, voice_on: true, voice: 14, voice_pitch: -12, ghost: 29, ..Default::default() };
    s.filter.add("казино*"); s.filter.add("🎰"); s.replies.add("Перезвоню 👍\nпозже"); s.lock.set(-100123, true); s.tabs.set(Tab::Calls, true);
    for i in 0..50 { s.deleted.mark(if i < 20 { -9 } else { 4 }, Key { peer: 5 << 33, space: 0, id: i }, 1_766_000_000 + i); } s
}
#[test] fn file_round_trip_and_damage() {
    let b = encode(&sample()); assert_eq!(decode(&b), Some(sample()));
    for i in 0..b.len() { let mut c = b.clone(); c[i] ^= 0x41; assert_eq!(decode(&c), None, "byte {i}"); assert_eq!(decode(&b[..i]), None); }
    let dir = std::env::temp_dir().join(format!("pingo-{}", std::process::id())); std::fs::create_dir_all(&dir).unwrap(); let p = dir.join("state.pingo");
    assert_eq!(load(&p).unwrap(), Loaded::Fresh); save(&p, &b).unwrap(); assert_eq!(load(&p).unwrap(), Loaded::Ok(sample()));
    std::fs::write(&p, b"junk").unwrap(); assert_eq!(load(&p).unwrap(), Loaded::Damaged); assert!(dir.join("state.bad").exists()); assert_eq!(load(&p).unwrap(), Loaded::Fresh);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test] fn ffi_round_trip() {
    use pingo_core::ffi::*; use std::ffi::CString;
    let path = std::env::temp_dir().join(format!("pingo-ffi-{}", std::process::id())); let c = CString::new(path.to_str().unwrap()).unwrap(); let t = "Реклама";
    unsafe {
        let mut st = -1; let h = pingo_open(c.as_ptr(), &mut st); assert_eq!(st, 1);
        assert!(pingo_filter_add(h, t.as_ptr(), t.len()) && !pingo_filter_hides(h, t.as_ptr(), t.len())); pingo_switch_set(h, 1, true); assert!(pingo_filter_hides(h, t.as_ptr(), t.len()));
        let mut b = [0u8; 32]; assert_eq!(pingo_filter_get(h, 0, b.as_mut_ptr(), 32), t.len()); assert_eq!(&b[..t.len()], t.as_bytes());
        assert_eq!(pingo_filter_get(h, 0, b.as_mut_ptr(), 3), t.len()); assert!(!pingo_filter_add(h, [0xffu8].as_ptr(), 1));
        assert!(pingo_save(h)); pingo_close(h); let h = pingo_open(c.as_ptr(), &mut st); assert!(st == 0 && pingo_switch_get(h, 1)); pingo_close(h);
        assert!(!pingo_save(std::ptr::null()) && pingo_lock_is_locked(std::ptr::null(), 1)); std::fs::remove_file(path).unwrap();
    }
}
#[test] fn level_fits_and_old_files_have_none() {
    use pingo_core::ffi::*;
    let old = State { badge: 3, ..Default::default() }; assert_eq!(&encode(&old)[12..16], &3u32.to_le_bytes()); assert_eq!(decode(&encode(&old)).unwrap().level, 0);
    let path = std::env::temp_dir().join(format!("pingo-level-{}", std::process::id())); let c = std::ffi::CString::new(path.to_str().unwrap()).unwrap();
    unsafe {
        let h = pingo_open(c.as_ptr(), std::ptr::null_mut()); pingo_badge_set(h, 3); pingo_level_set(h, 50); pingo_seal_set(h, 2); pingo_voice_set(h, 9); pingo_voice_pitch_set(h, -3); pingo_switch_set(h, 9, true); assert!(pingo_level_get(h) == 50 && pingo_save(h)); pingo_close(h);
        let h = pingo_open(c.as_ptr(), std::ptr::null_mut()); assert!(pingo_level_get(h) == 50 && pingo_badge_get(h) == 3 && pingo_seal_get(h) == 2 && pingo_voice_get(h) == 9 && pingo_voice_pitch_get(h) == -3 && !pingo_switch_get(h, 10) && pingo_switch_get(h, 9) && !pingo_switch_get(h, 0));
        pingo_level_set(h, u32::MAX); assert_eq!(pingo_level_get(h), 9999); pingo_close(h); let _ = std::fs::remove_file(path);
    }
}
#[test] fn settings_outlive_the_app() {
    use pingo_core::ffi::*;
    let copy = encode_settings(&sample());
    let mut wanted = sample(); wanted.deleted = Default::default();
    assert_eq!(decode(&copy), Some(wanted));
    let path = std::env::temp_dir().join(format!("pingo-copy-{}", std::process::id())); let _ = std::fs::remove_file(&path);
    let c = std::ffi::CString::new(path.to_str().unwrap()).unwrap();
    unsafe {
        let h = pingo_open(c.as_ptr(), std::ptr::null_mut());
        let mut old = std::mem::zeroed(); pingo_deleted_mark(h, 3, 5, 0, 9, 77, &mut old);
        assert!(!pingo_settings_import(h, copy.as_ptr(), copy.len() - 1) && !pingo_settings_import(h, std::ptr::null(), 0));
        assert!(pingo_settings_import(h, copy.as_ptr(), copy.len())); assert_eq!(pingo_deleted_time(h, 3, 5, 0, 9), 77);
        let mut out = vec![0u8; pingo_settings_export(h, std::ptr::null_mut(), 0)];
        assert_eq!(pingo_settings_export(h, out.as_mut_ptr(), out.len()), copy.len()); assert_eq!(out, copy);
        pingo_close(h);
    }
}
#[test] #[ignore] fn speed() {
    use std::{hint::black_box, time::Instant};
    let mut f = WordFilter::default(); for i in 0..100 { f.add(&format!("слово{i}")); } for i in 0..20 { f.add(&format!("фраза номер {i}")); f.add(&format!("нач{i}*")); }
    let m = "Привет! Как дела, что нового? Завтра встречаемся у метро в семь, не опаздывай ".repeat(3);
    let t = Instant::now(); for _ in 0..20_000 { black_box(f.matches(black_box(&m))); } println!("filter {:?} per message", t.elapsed() / 20_000);
}
#[test] fn mark_comes_and_goes() {
    use pingo_core::{ffi::*, mark};
    let whole = mark::add("Люблю снег 👨‍👩‍👧", 70).unwrap();
    assert!(mark::has(&whole) && mark::strip(&whole) == "Люблю снег 👨‍👩‍👧" && mark::add(&whole, 70).is_none());
    assert_eq!(mark::add("", 70).as_deref(), Some(mark::MARK)); assert_eq!(mark::strip(mark::MARK), "");
    assert!(mark::add(&"я".repeat(67), 70).is_some() && mark::add(&"я".repeat(68), 70).is_none() && mark::add(&"😀".repeat(34), 70).is_none());
    assert!(!mark::has("") && !mark::has("a\u{200c}b\u{2063}"));
    let mut b = [0u8; 16];
    unsafe {
        assert_eq!(pingo_mark_add(b.as_ptr(), 0, 70, std::ptr::null_mut(), 0), 9); let e = 0u8; assert_eq!(pingo_mark_add(&e, 0, 70, b.as_mut_ptr(), 16), 9);
        assert!(pingo_mark_has(b.as_ptr(), 9) && !pingo_mark_has(std::ptr::null(), 0)); assert_eq!(pingo_mark_strip(b.as_ptr(), 9, std::ptr::null_mut(), 0), 0);
    }
}
/// Swift sees only the header: a function missing there stops the app build an hour in.
#[test] fn header_lists_every_function() {
    fn names<'a>(text: &'a str, before: &str) -> std::collections::BTreeSet<&'a str> {
        text.lines().filter(|l| l.contains(before)).filter_map(|l| {
            let l = &l[l.find("pingo_")?..]; l.find('(').map(|end| &l[..end])
        }).collect()
    }
    let rust = names(concat!(include_str!("../src/ffi.rs"), include_str!("../src/voice/ffi.rs")), "extern \"C\" fn pingo_");
    let header = names(include_str!("../include/pingo_core.h"), ");");
    assert!(!rust.is_empty()); assert_eq!(rust, header);
}
#[test] fn account_age() {
    use pingo_core::age::made;
    assert_eq!((made(0), made(-5)), (None, None));
    assert_eq!((made(1), made(500_000_000), made(7_000_000_000), made(i64::MAX)), (Some((2013, 8)), Some((2018, 1)), Some((2024, 4)), Some((2026, 9))));
    let mut last = (0, 0);
    for id in (1..90_000).map(|i| i * 100_003) { let now = made(id).unwrap(); assert!(now >= last && (1..=12).contains(&now.1)); last = now; }
}
