use super::*;
/// A buzz with formants, rather like a voice.
fn buzz(hz: f32, rate: f32, seconds: f32) -> Vec<i16> {
    let mut phase = 0.0f32; let mut f = [Biquad::low(700.0, 4.0, rate), Biquad::low(2500.0, 1.0, rate)];
    (0..(rate * seconds) as usize).map(|i| {
        phase += hz * (1.0 + 0.02 * (i as f32 / rate * 12.0).sin()) / rate; let mut x = 0.0;
        if phase >= 1.0 { phase -= 1.0; x = 40.0 }
        x = f[0].run(x); x = f[1].run(x); (x * 6000.0).clamp(-32000.0, 32000.0) as i16
    }).collect()
}
fn pitch(x: &[i16], rate: f32) -> f32 {
    let x: Vec<f32> = x.iter().map(|v| *v as f32).collect(); let n = 4000; let a = x.len() / 2 - n;
    let c = |l: usize| { let (mut p, mut q, mut r) = (0.0, 1.0, 1.0); for i in a..a + n { p += x[i] * x[i + l]; q += x[i] * x[i]; r += x[i + l] * x[i + l] } p / f32::sqrt(q * r) };
    let all: Vec<(usize, f32)> = ((rate / 900.0) as usize..(rate / 50.0) as usize).map(|l| (l, c(l))).collect();
    let top = all.iter().map(|v| v.1).fold(0.0, f32::max);
    rate / all.windows(3).find(|w| w[1].1 > top * 0.93 && w[1].1 >= w[0].1 && w[1].1 >= w[2].1).map_or(1, |w| w[1].0) as f32
}
fn all(mut v: Voice, x: &[i16], step: usize) -> Vec<i16> {
    let mut out = Vec::new(); let mut b = [0i16; 777];
    for c in x.chunks(step) { v.push(c); draw(&mut v); loop { let n = v.pull(&mut b); out.extend(&b[..n]); if n == 0 { break } } }
    v.finish(); draw(&mut v); v.flush(); loop { let n = v.pull(&mut b); out.extend(&b[..n]); if n == 0 { break } }
    out
}
/// A stand-in for the network: gives the sound back.
fn draw(v: &mut Voice) { draw_with(v, Some(&[0.1; WAVE])) }
fn draw_with(v: &mut Voice, wave: Option<&[f32]>) {
    let (mut s, mut n, mut a, mut b, mut h) = (vec![0.0; WINDOW * BINS], vec![0.0; WINDOW * CHANNELS], vec![0.0; PERSON], vec![0.0; PERSON], vec![0.0; LISTEN * BINS]);
    loop { let job = v.job(&mut s, &mut n, &mut a, &mut b, &mut h); assert!(!matches!(job, Job::None) || !v.is_due()); match job { Job::None => break, Job::Convert => v.drawn(wave), Job::Listen => { assert!(v.listened(Some(&[0.5; PERSON])).is_some()) } } }
}
#[test] fn characters_change_the_pitch() {
    for rate in [48000.0f32, 16000.0] {
        let x = buzz(120.0, rate, 2.0);
        for (voice, want) in [(9, 190.5), (10, 80.1), (12, 115.0), (14, 120.0), (109, 134.7), (114, 169.7)] {
            let y = all(Voice::tuned(voice % 100, if voice == 109 { -6.0 } else if voice > 99 { 6.0 } else { 0.0 }, false, false, rate as f64, None), &x, 480);
            let got = pitch(&y, rate); assert!((got / want - 1.0).abs() < 0.05, "voice {voice} at {rate}: {got}, not {want}");
        }
        let y = all(Voice::new(0, false, false, rate as f64, None), &x, 480); let got = pitch(&y, rate);
        assert!((got / 182.0 - 1.0).abs() < 0.08, "light voice {got}");
    }
}
#[test] fn a_recording_keeps_its_length() {
    let x = buzz(140.0, 48000.0, 3.0);
    for voice in 0..COUNT { for network in [false, true] {
        let y = all(Voice::new(voice, network, false, 48000.0, None), &x, 1024);
        assert!((y.len() as isize - x.len() as isize).abs() < 1100, "voice {voice} {network}: {} of {}", y.len(), x.len());
    } }
    for x in [&[][..], &[5; 3], &[0; 48000]] { let _ = all(Voice::new(9, false, false, 48000.0, None), x, 480); let _ = all(Voice::new(6, true, false, 48000.0, None), x, 480); }
}
#[test] fn a_call_never_waits_and_never_grows() {
    let x = buzz(130.0, 48000.0, 20.0); let mut b = [0i16; 480];
    for voice in 0..COUNT {
        let mut v = Voice::new(voice, true, true, 48000.0, None); let mut silent = 0; let mut most = 0;
        for (i, c) in x.chunks_exact(480).enumerate() {
            v.push(c); if i % 3 == 0 && !(900..960).contains(&i) { draw(&mut v) }
            assert_eq!(v.pull(&mut b), 480); if i > 60 && b.iter().all(|v| *v == 0) { silent += 1 } most = most.max(v.made.len() + v.dry.len());
        }
        assert!(silent < 90, "voice {voice}: {silent} silent pieces"); assert!(most < 96000, "voice {voice} keeps {most}");
        if let Some(s) = &v.shifter { assert!(s.held() < 20000) }
    }
}
#[test] fn noise_and_loud_sound_do_no_harm() {
    let mut r = Noise::new(); let x: Vec<i16> = (0..96000).map(|i| if i < 48000 { (r.next() * 20000.0) as i16 } else if i / 50 % 2 == 0 { i16::MAX } else { i16::MIN }).collect();
    for voice in 0..COUNT { let y = all(Voice::new(voice, false, false, 48000.0, None), &x, 333); assert!(!y.is_empty()) }
}
#[test] fn spectrum_finds_a_tone() {
    let mut s = Spectrum::new(); let x: Vec<f32> = (0..FRAME).map(|i| (std::f32::consts::TAU * 40.0 * i as f32 / FRAME as f32).sin()).collect();
    let mut o = Vec::new(); s.run(&x, &mut o); assert_eq!(o.len(), BINS); assert!((o[40] - 256.0).abs() < 1.0 && (o[41] - 128.0).abs() < 1.0 && o[60] < 0.1);
}
#[test] fn any_sizes_and_rates_do_no_harm() {
    let mut r = Noise::new(); let mut few = |most: usize| (r.next().abs() * most as f32 / 2.0) as usize % most;
    for i in 0..60 {
        let rate = [8000.0, 11025.0, 16000.0, 24000.0, 44100.0, 48000.0, 96000.0][i % 7]; let x = buzz(60.0 + few(500) as f32, rate as f32, 1.5);
        let mut v = Voice::new(few(COUNT as usize) as u32, i % 3 != 0, i % 2 == 0, rate, None); let mut at = 0; let mut b = vec![0; 5000];
        while at < x.len() { let n = (1 + few(4000)).min(x.len() - at); v.push(&x[at..at + n]); if few(3) > 0 { draw(&mut v) } v.pull(&mut b[..n]); at += n }
        v.finish(); draw(&mut v); v.flush(); v.pull(&mut b);
    }
}
fn level(x: &[i16]) -> f32 { (x.iter().map(|v| (*v as f32).powi(2)).sum::<f32>() / x.len().max(1) as f32).sqrt() }
/// When a call first hears something, in milliseconds.
#[test] fn short_pieces_come_sooner() {
    let x = buzz(130.0, 48000.0, 3.0);
    let late = |pace: Option<Pace>| {
        let mut v = Voice::new(0, true, true, 48000.0, None); if let Some(p) = pace { v.set_pace(p) } let mut b = [0i16; 480]; let mut first = None;
        for (i, c) in x.chunks_exact(480).enumerate() { v.push(c); draw(&mut v); v.pull(&mut b); if v.is_playing() && first.is_none() { first = Some(i * 10) } if first.is_some() { assert!(v.is_playing(), "a hitch at {i} with {pace:?}") } }
        first.unwrap()
    };
    let (calm, quick, quickest) = (late(None), late(Some(Pace::QUICK)), late(Some(Pace::QUICKEST)));
    println!("{calm} {quick} {quickest}"); assert!(calm < 330 && quick < 200 && quickest < 150, "{calm} {quick} {quickest}");
}
#[test] fn a_network_that_fails_leaves_no_silence() {
    let x = buzz(120.0, 48000.0, 4.0); let mut out = Vec::new(); let mut b = [0i16; 960];
    let mut v = Voice::new(0, true, false, 48000.0, None);
    for c in x.chunks(960) { v.push(c); draw_with(&mut v, None); let n = v.pull(&mut b); out.extend(&b[..n]) }
    v.finish(); draw_with(&mut v, None); v.flush(); loop { let n = v.pull(&mut b); out.extend(&b[..n]); if n == 0 { break } }
    assert!((out.len() as isize - x.len() as isize).abs() < 1100);
    for (i, c) in out[24000..out.len() - 9600].chunks(2400).enumerate() { assert!(level(c) > level(&x) * 0.2, "silence at {i}: {} of {}", level(c), level(&x)) }
    let got = pitch(&out, 48000.0); assert!((got / 182.0 - 1.0).abs() < 0.12, "{got}");
}
#[test] fn a_late_network_catches_up_without_losing_words() {
    let x = buzz(120.0, 48000.0, 6.0); let mut v = Voice::new(0, true, true, 48000.0, None); v.set_pace(Pace::QUICKEST); let mut b = [0i16; 480]; let mut silent = 0;
    for (i, c) in x.chunks_exact(480).enumerate() { v.push(c); if !(200..240).contains(&i) { draw(&mut v) } v.pull(&mut b); if i > 280 && level(&b) == 0.0 { silent += 1 } }
    assert_eq!((v.hitches, silent), (0, 0));
}
/// The network is late, away for seconds, or never there: whoever talks is heard without a stop, and no later than before.
#[test] fn a_call_never_stops_when_the_network_does() {
    let x = buzz(120.0, 48000.0, 12.0); let mut r = Noise::new();
    for voice in [0, 3, 6, 7, 15] { for (kind, pace) in [Pace::CALM, Pace::QUICK, Pace::QUICKER, Pace::QUICKEST, Pace::QUICKEST].into_iter().enumerate() {
        let mut v = Voice::new(voice, true, true, 48000.0, None); v.set_pace(pace); let mut b = [0i16; 480]; let (mut began, mut most) = (None, 0); let mut wait = 0usize; let mut busy = false;
        let mut s = [vec![0f32; WINDOW * BINS], vec![0.0; WINDOW * CHANNELS], vec![0.0; PERSON], vec![0.0; PERSON], vec![0.0; LISTEN * BINS]];
        for (i, c) in x.chunks_exact(480).enumerate() {
            v.push(c);
            let away = kind == 4 || (300..500).contains(&i);
            if busy && wait == 0 && !away { v.drawn(Some(&(0..WAVE).map(|k| ((k % 110) as f32 / 110.0 - 0.5) * 0.8).collect::<Vec<_>>())); busy = false }
            if !busy && !away { let [a, n, m, w, h] = &mut s; match v.job(a, n, m, w, h) { Job::Convert => { busy = true; wait = if r.even() < 0.2 { 15 } else { 1 } } Job::Listen => { v.listened(None); } Job::None => {} } }
            wait = wait.saturating_sub(1);
            v.pull(&mut b);
            if v.is_playing() && began.is_none() { began = Some(i) }
            if let Some(from) = began { if i > from + 5 { assert!(level(&b) > 60.0, "voice {voice}, way {kind}: silence at {i}, {}", level(&b)); assert!(v.is_playing(), "voice {voice}, way {kind}: stopped at {i}, made {} spare to {} came {} frames {} went {}", v.network.as_ref().unwrap().made, v.spare_at + v.spare.len(), v.came, v.network.as_ref().unwrap().waiting(), v.went) } }
            most = most.max(v.came - v.went);
        }
        assert!(began.unwrap() < 55, "{began:?}"); assert_eq!(v.hitches, 0); assert!(most as f32 / RATE < 0.62, "voice {voice}, way {kind}: {} s behind", most as f32 / RATE);
    } }
}
#[test] fn quiet_words_after_a_loud_one_are_heard() {
    let loud = buzz(120.0, 48000.0, 1.0); let quiet: Vec<i16> = buzz(120.0, 48000.0, 1.0).iter().map(|v| v / 28).collect();
    for voice in [9, 10, 12] { let mut v = Voice::new(voice, false, true, 48000.0, None); let mut b = [0i16; 480]; let mut heard = 0.0; for (i, c) in loud.iter().chain(&quiet).copied().collect::<Vec<_>>().chunks_exact(480).enumerate() { v.push(c); v.pull(&mut b); if i > 140 { heard += level(&b) / 60.0 } } assert!(heard > level(&quiet) * 0.4, "voice {voice}: {heard} of {}", level(&quiet)) }
}
#[test] fn the_network_rests_while_nothing_is_said() {
    let mut x = buzz(120.0, 48000.0, 2.0); let said = x.len(); x.resize(said * 3, 3); let mut v = Voice::new(0, true, false, 48000.0, None); let (mut jobs, mut out) = (vec![], 0); let mut o = [0i16; 960];
    let (mut s, mut n, mut a, mut b, mut h) = (vec![0.0; WINDOW * BINS], vec![0.0; WINDOW * CHANNELS], vec![0.0; PERSON], vec![0.0; PERSON], vec![0.0; LISTEN * BINS]);
    for (i, c) in x.chunks(960).enumerate() { v.push(c); loop { match v.job(&mut s, &mut n, &mut a, &mut b, &mut h) { Job::None => break, Job::Convert => { jobs.push(i * 960); v.drawn(Some(&[0.1; WAVE])) } Job::Listen => { v.listened(None); } } } out += v.pull(&mut o) }
    assert!(jobs.len() > 8 && *jobs.last().unwrap() < said + 24000 && out > x.len() - 24000, "{} {:?} {out}", jobs.len(), jobs.last());
}
#[test] fn hiss_comes_from_the_original() {
    let mut n = Noise::new(); let mut high = Biquad::high(4000.0, 0.7, RATE); let mut b = Breath::new(RATE); let mut much = [0.0f32; 3];
    let voice: Vec<f32> = buzz(120.0, RATE, 1.0).iter().map(|v| *v as f32 / 32768.0).collect();
    for v in &voice { much[0] = much[0].max(b.run(*v)) }
    let mut sum = 0.0; for i in 0..4000 { let u = b.run(high.run(n.next()) * 0.1); if i > 1000 { sum += u } } much[1] = sum / 3000.0;
    for i in 0..4000 { let u = b.run(high.run(n.next()) * 0.0005); if i > 2000 { much[2] = much[2].max(u) } }
    assert!(much[0] < 0.4 && much[1] > 0.9 && much[2] == 0.0, "{much:?}");
}
#[test] fn the_call_loads_the_network_and_works() {
    use super::ffi::*;
    let mut b = [0i16; 480]; let x = buzz(120.0, 48000.0, 6.0);
    unsafe {
        b[0] = 7; pingo_voice_live_filter(b.as_mut_ptr(), 480, 48000); assert_eq!(b[0], 7);
        pingo_voice_live_set(9, 0.0, std::ptr::null()); pingo_voice_live_filter(b.as_mut_ptr(), 480, 48000); assert_eq!(pingo_voice_live_wait(5), 0);
        pingo_voice_live_set(0, 0.0, std::ptr::null()); pingo_voice_live_filter(b.as_mut_ptr(), 480, 48000); assert_eq!(pingo_voice_live_wait(5), 1);
        pingo_voice_live_network(1);
        let mut s = [vec![0f32; WINDOW * BINS], vec![0.0; WINDOW * CHANNELS], vec![0.0; PERSON], vec![0.0; PERSON], vec![0.0; LISTEN * BINS]]; let (mut jobs, mut heard) = (0, 0);
        for c in x.chunks_exact(480) {
            b.copy_from_slice(c); pingo_voice_live_filter(b.as_mut_ptr(), 480, 48000);
            while pingo_voice_live_wait(1) == 2 {
                let [a, n, m, w, h] = &mut s;
                match pingo_voice_job(std::ptr::null(), a.as_mut_ptr(), n.as_mut_ptr(), m.as_mut_ptr(), w.as_mut_ptr(), h.as_mut_ptr()) {
                    1 => { jobs += 1; pingo_voice_drawn(std::ptr::null(), vec![0.1; WAVE].as_ptr()) } 2 => { heard += 1; assert!(pingo_voice_listened(std::ptr::null(), [0.2; PERSON].as_ptr())) } _ => panic!("no job") }
            }
        }
        assert!(jobs > 25 && heard == 1, "{jobs} {heard}"); assert!(b.iter().any(|v| *v != 0));
        // Another voice, the user's own and back: always some sound. The noise of the last choice is not in the next call.
        let mut quiet = 0;
        for (k, c) in x.chunks_exact(480).take(400).enumerate() {
            match k { 100 => pingo_voice_live_set(3, 0.0, std::ptr::null()), 200 => pingo_voice_live_set(-1, 0.0, std::ptr::null()), 300 => pingo_voice_live_set(0, 0.0, std::ptr::null()), 350 => { pingo_voice_live_network(2) } _ => {} }
            b.copy_from_slice(c); pingo_voice_live_filter(b.as_mut_ptr(), 480, 48000);
            while pingo_voice_live_wait(1) == 2 { let [a, n, m, w, h] = &mut s; match pingo_voice_job(std::ptr::null(), a.as_mut_ptr(), n.as_mut_ptr(), m.as_mut_ptr(), w.as_mut_ptr(), h.as_mut_ptr()) { 1 => pingo_voice_drawn(std::ptr::null(), vec![0.1; WAVE].as_ptr()), 2 => { pingo_voice_listened(std::ptr::null(), std::ptr::null()); } _ => break } }
            if k > 40 && b.iter().all(|v| *v == 0) { quiet += 1; print!("q{k} ") }
        }
        assert_eq!(quiet, 0);
        pingo_voice_live_network(0); pingo_voice_live_set(-1, 0.0, std::ptr::null());
    }
}
