use pingo_core::{deleted::*, filter::WordFilter, lock::ChatLock, pet::*, replies::QuickReplies, store::*, tabs::*, State};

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
    for f in [fact::SECRET_CHAT, fact::DISAPPEARING, fact::DELETED_BY_ME, fact::AUTO_DELETE] { assert!(!should_keep(true, f)); }
}
#[test] fn deleted_makes_room() {
    let mut d = DeletedLog::default(); let k = |id| Key { peer: 1, space: 0, id };
    for i in 0..MAX_KEPT as i32 { assert_eq!(d.mark(k(i), i + 1), None); }
    assert_eq!(d.mark(k(-1), 5), Some(k(0)));
    assert_eq!((d.time(k(0)), d.time(k(-1)), d.len()), (None, Some(5), MAX_KEPT));
    d.mark(k(-1), 99); assert_eq!(d.time(k(-1)), Some(5));
    assert!(d.forget(k(-1)) && !d.forget(k(-1))); d.forget_peer(1); assert!(d.is_empty());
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
    let mut s = State { keep_deleted: true, lock_on: true, chat_snow: true, session_copies: true, chat_pet_off: true, icon: 2, ..Default::default() };
    s.filter.add("казино*"); s.filter.add("🎰"); s.replies.add("Перезвоню 👍\nпозже"); s.lock.set(-100123, true); s.tabs.set(Tab::Calls, true);
    for i in 0..50 { s.deleted.mark(Key { peer: 5 << 33, space: 0, id: i }, 1_766_000_000 + i); } s
}
#[test] fn file_round_trip_and_damage() {
    let b = encode(&sample()); assert_eq!(decode(&b), Some(sample()));
    for i in 0..b.len() { let mut c = b.clone(); c[i] ^= 0x41; assert_eq!(decode(&c), None, "byte {i}"); assert_eq!(decode(&b[..i]), None); }
    let dir = std::env::temp_dir().join(format!("pingo-{}", std::process::id())); std::fs::create_dir_all(&dir).unwrap(); let p = dir.join("state.pingo");
    assert_eq!(load(&p).unwrap(), Loaded::Fresh); save(&p, &b).unwrap(); assert_eq!(load(&p).unwrap(), Loaded::Ok(sample()));
    std::fs::write(&p, b"junk").unwrap(); assert_eq!(load(&p).unwrap(), Loaded::Damaged); assert!(dir.join("state.bad").exists()); assert_eq!(load(&p).unwrap(), Loaded::Fresh);
    std::fs::remove_dir_all(dir).unwrap();
}

const DT: f32 = 1.0 / 120.0; const LEDGES: [f32; 3] = [201.0, 409.0, 500.0];
fn run(p: &mut Pet, secs: f32) -> PetView { let mut v = p.step(0.0); for _ in 0..(secs / DT) as u32 { v = p.step(DT); ok(&v); } v }
fn ok(v: &PetView) { assert!(v.frame < FRAMES && v.x.is_finite() && v.y <= 852.0 && v.x <= 393.0 && (0.0..=1.0).contains(&v.shadow_alpha), "{v:?}"); }
#[test] fn pet_walks_home() { let mut p = Pet::new(393.0, 852.0, &LEDGES, 3); let v = run(&mut p, 6.0); assert_eq!(v.y, 201.0); assert!(v.x > 20.0); }
#[test] fn pet_thrown_is_scared_then_flies_home() {
    let mut p = Pet::new(393.0, 852.0, &LEDGES, 3); run(&mut p, 5.0); p.grab(200.0, 180.0); p.drag(220.0, 300.0); p.step(DT); p.release(500.0, 1200.0);
    let v = run(&mut p, 0.1); assert_eq!(p.mode(), Mode::Throw); assert!((82..102).contains(&v.frame));
    let mut seen = vec![]; for _ in 0..1200 { ok(&p.step(DT)); if seen.last() != Some(&p.mode()) { seen.push(p.mode()); } }
    assert_eq!(seen, [Mode::Throw, Mode::Sit, Mode::Fly, Mode::Walk]); assert_eq!(p.step(DT).y, 201.0);
}
#[test] fn pet_put_down_stays_on_that_card() {
    let mut p = Pet::new(393.0, 852.0, &LEDGES, 3); run(&mut p, 5.0); let v = p.step(0.0); p.grab(v.x, v.y); p.drag(v.x, 360.0);
    assert_eq!(p.step(DT).y, 360.0, "follows the finger with no delay"); p.release(0.0, 0.0); assert_eq!(run(&mut p, 2.0).y, 409.0);
}
#[test] fn pet_never_jumps_and_naps() {
    let mut p = Pet::new(393.0, 852.0, &LEDGES, 11); let mut old = p.step(DT); let mut slept = false;
    for _ in 0..(120.0 / DT) as u32 { let v = p.step(DT); ok(&v); assert!((v.x - old.x).abs() < 1.0, "{old:?} {v:?}"); slept |= (184..200).contains(&v.frame); old = v; }
    assert!(slept);
}
#[test] fn pet_survives_nonsense() {
    let mut p = Pet::new(f32::NAN, 0.0, &[f32::INFINITY, -5.0], 0);
    for i in 0..5000u32 { match i % 7 { 0 => p.grab(f32::NAN, 1.0), 1 => p.grab(i as f32, -9e9), 2 => p.release(f32::NAN, f32::INFINITY), 3 => p.hop(), 4 => p.layout(10.0, 1e9, &[]), 5 => p.enter(), _ => p.drag(9e9, 9e9) } let v = p.step([f32::NAN, -1.0, 99.0, DT][i as usize % 4]); assert!(v.frame < FRAMES && v.x.is_finite() && v.y.is_finite(), "{i} {v:?}"); }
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
#[test] fn settings_outlive_the_app() {
    use pingo_core::ffi::*;
    let copy = encode_settings(&sample());
    let mut wanted = sample(); wanted.deleted = Default::default();
    assert_eq!(decode(&copy), Some(wanted));
    let path = std::env::temp_dir().join(format!("pingo-copy-{}", std::process::id())); let _ = std::fs::remove_file(&path);
    let c = std::ffi::CString::new(path.to_str().unwrap()).unwrap();
    unsafe {
        let h = pingo_open(c.as_ptr(), std::ptr::null_mut());
        let mut old = std::mem::zeroed(); pingo_deleted_mark(h, 5, 0, 9, 77, &mut old);
        assert!(!pingo_settings_import(h, copy.as_ptr(), copy.len() - 1) && !pingo_settings_import(h, std::ptr::null(), 0));
        assert!(pingo_settings_import(h, copy.as_ptr(), copy.len())); assert_eq!(pingo_deleted_time(h, 5, 0, 9), 77);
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
    let mut p = Pet::new(393.0, 852.0, &LEDGES, 3); let t = Instant::now(); for _ in 0..1_000_000 { black_box(p.step(DT)); } println!("penguin {:?} per frame", t.elapsed() / 1_000_000);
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
    let rust = names(include_str!("../src/ffi.rs"), "extern \"C\" fn pingo_");
    let header = names(include_str!("../include/pingo_core.h"), ");");
    assert!(!rust.is_empty()); assert_eq!(rust, header);
}
