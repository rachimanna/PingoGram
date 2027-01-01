//! One small file with a version and a checksum. A damaged file is reported, never half-loaded.
use crate::{deleted::{Key, ANY_ACCOUNT}, tabs::HiddenTabs, State};
use std::{fs, io, io::Write, path::Path};

const MAGIC: &[u8; 4] = b"PNGO";
/// Files of version 1 did not say whose deleted messages they list.
const VERSION: u32 = 2;

fn checksum(b: &[u8]) -> u64 {
    b.iter().fold(0xcbf2_9ce4_8422_2325, |h, x| (h ^ u64::from(*x)).wrapping_mul(0x0100_0000_01b3))
}

struct Reader<'a>(&'a [u8]);
impl<'a> Reader<'a> {
    fn take(&mut self, n: usize) -> Option<&'a [u8]> {
        if n > self.0.len() {
            return None;
        }
        let (a, b) = self.0.split_at(n);
        self.0 = b;
        Some(a)
    }
    fn u32(&mut self) -> Option<u32> {
        Some(u32::from_le_bytes(self.take(4)?.try_into().ok()?))
    }
    fn i32(&mut self) -> Option<i32> {
        self.u32().map(|v| v as i32)
    }
    fn i64(&mut self) -> Option<i64> {
        Some(i64::from_le_bytes(self.take(8)?.try_into().ok()?))
    }
    fn text(&mut self) -> Option<&'a str> {
        let n = self.u32()? as usize;
        std::str::from_utf8(self.take(n)?).ok()
    }
}

pub fn encode(s: &State) -> Vec<u8> {
    write(s, true)
}

/// Only what the user set, without the log of deleted messages: it can be long and means nothing to a new install.
pub fn encode_settings(s: &State) -> Vec<u8> {
    write(s, false)
}

fn write(s: &State, with_deleted: bool) -> Vec<u8> {
    let deleted = if with_deleted { s.deleted.len() } else { 0 };
    let mut o = Vec::with_capacity(256 + deleted * 28);
    let u = |o: &mut Vec<u8>, v: u32| o.extend_from_slice(&v.to_le_bytes());
    o.extend_from_slice(MAGIC);
    // The copy of the settings has no such list, so older builds can read it too.
    u(&mut o, if with_deleted { VERSION } else { 1 });
    u(&mut o, u32::from(s.keep_deleted) | u32::from(s.filter_on) << 1 | u32::from(s.lock_on) << 2 | u32::from(s.chat_snow) << 3 | u32::from(s.session_copies) << 4 | u32::from(s.keep_oneshot) << 5 | u32::from(s.keep_stories) << 6 | u32::from(s.ignore_protected) << 7 | u32::from(s.chat_pet_off) << 8 | u32::from(s.verified) << 9 | u32::from(s.seal & 7) << 10 | u32::from(s.voice_on) << 13 | u32::from(s.voice & 31) << 14 | (s.voice_pitch as u32 & 31) << 19 | u32::from(s.ghost & 31) << 24 | u32::from(s.pet_snow) << 29);
    // The level sits above the badge: files written before it have zeros there.
    u(&mut o, s.badge & 0xffff | u32::from(s.level) << 16);
    u(&mut o, s.tabs.bits());
    for list in [s.filter.rules(), s.replies.items()] {
        u(&mut o, list.len() as u32);
        for t in list {
            u(&mut o, t.len() as u32);
            o.extend_from_slice(t.as_bytes());
        }
    }
    u(&mut o, s.lock.chats().len() as u32);
    for p in s.lock.chats() {
        o.extend_from_slice(&p.to_le_bytes());
    }
    u(&mut o, deleted as u32);
    for (account, k, at) in s.deleted.iter().take(deleted) {
        o.extend_from_slice(&account.to_le_bytes());
        o.extend_from_slice(&k.peer.to_le_bytes());
        u(&mut o, k.space as u32);
        u(&mut o, k.id as u32);
        u(&mut o, at as u32);
    }
    let c = checksum(&o);
    o.extend_from_slice(&c.to_le_bytes());
    o
}

pub fn decode(bytes: &[u8]) -> Option<State> {
    let (body, sum) = bytes.split_at_checked(bytes.len().checked_sub(8)?)?;
    if checksum(body) != u64::from_le_bytes(sum.try_into().ok()?) {
        return None;
    }
    let mut r = Reader(body);
    if r.take(4)? != MAGIC {
        return None;
    }
    let version = r.u32()?;
    if !(1..=VERSION).contains(&version) {
        return None;
    }
    let mut s = State::default();
    let f = r.u32()?;
    (s.keep_deleted, s.filter_on, s.lock_on, s.chat_snow) = (f & 1 != 0, f & 2 != 0, f & 4 != 0, f & 8 != 0);
    s.session_copies = f & 16 != 0;
    s.keep_oneshot = f & 32 != 0;
    s.keep_stories = f & 64 != 0;
    s.ignore_protected = f & 128 != 0;
    s.chat_pet_off = f & 256 != 0;
    s.verified = f & 512 != 0;
    s.pet_snow = f & 1 << 29 != 0;
    s.ghost = (f >> 24 & 31) as u8;
    s.seal = (f >> 10 & 7) as u8;
    s.voice_on = f & 1 << 13 != 0;
    s.voice = (f >> 14 & 31) as u8;
    s.voice_pitch = ((f as i32) << 8 >> 27).clamp(-12, 12) as i8;
    let looks = r.u32()?;
    (s.badge, s.level) = (looks & 0xffff, (looks >> 16) as u16);
    s.tabs = HiddenTabs::from_bits(r.u32()?);
    for _ in 0..r.u32()? {
        s.filter.add(r.text()?);
    }
    for _ in 0..r.u32()? {
        s.replies.add(r.text()?);
    }
    for _ in 0..r.u32()? {
        s.lock.set(r.i64()?, true);
    }
    for _ in 0..r.u32()? {
        let account = if version > 1 { r.i64()? } else { ANY_ACCOUNT };
        let key = Key { peer: r.i64()?, space: r.i32()?, id: r.i32()? };
        s.deleted.mark(account, key, r.i32()?);
    }
    r.0.is_empty().then_some(s)
}

/// Written beside the real file and then swapped in, so a crash cannot leave half a file.
pub fn save(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let tmp = path.with_extension("tmp");
    let mut f = fs::File::create(&tmp)?;
    f.write_all(bytes)?;
    f.sync_all()?;
    fs::rename(&tmp, path)
}

#[derive(Debug, PartialEq)]
pub enum Loaded {
    Fresh,
    Ok(State),
    /// The bad file was moved aside to `*.bad`.
    Damaged,
}

pub fn load(path: &Path) -> io::Result<Loaded> {
    match fs::read(path) {
        Ok(b) => match decode(&b) {
            Some(s) => Ok(Loaded::Ok(s)),
            None => {
                fs::rename(path, path.with_extension("bad"))?;
                Ok(Loaded::Damaged)
            }
        },
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(Loaded::Fresh),
        Err(e) => Err(e),
    }
}
