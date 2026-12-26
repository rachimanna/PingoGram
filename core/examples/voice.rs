//! voice <number> <in.raw> <out.raw> <rate>: one voice without the network, 16-bit mono, and how fast it was.
use pingo_core::voice::Voice;
fn main() {
    let a: Vec<String> = std::env::args().collect(); let rate: f64 = a[4].parse().unwrap();
    let x: Vec<i16> = std::fs::read(&a[2]).unwrap().chunks_exact(2).map(|b| i16::from_le_bytes([b[0], b[1]])).collect();
    let mut v = Voice::new(a[1].parse().unwrap(), false, false, rate, None); let mut out = vec![]; let mut b = [0i16; 4096];
    let start = std::time::Instant::now(); let mut worst = 0.0f64;
    for c in x.chunks((rate / 100.0) as usize) { let t = std::time::Instant::now(); v.push(c); let n = v.pull(&mut b); worst = worst.max(t.elapsed().as_secs_f64()); out.extend(b[..n].iter().flat_map(|v| v.to_le_bytes())); }
    v.finish(); loop { let n = v.pull(&mut b); if n == 0 { break } out.extend(b[..n].iter().flat_map(|v| v.to_le_bytes())); }
    println!("{} of real time, worst 10 ms: {:.2} ms", start.elapsed().as_secs_f64() / (x.len() as f64 / rate), worst * 1000.0);
    std::fs::write(&a[3], out).unwrap();
}
