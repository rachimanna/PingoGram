//! Chats behind Face ID. Swift asks the system for the face; this remembers what is open.
use std::collections::BTreeSet;

#[derive(Default, Debug)]
pub struct ChatLock {
    chats: BTreeSet<i64>,
    /// Never saved: every launch starts locked.
    open: bool,
}

impl PartialEq for ChatLock {
    fn eq(&self, o: &Self) -> bool {
        self.chats == o.chats
    }
}

impl ChatLock {
    pub fn set(&mut self, peer: i64, locked: bool) {
        if locked {
            self.chats.insert(peer);
        } else {
            self.chats.remove(&peer);
        }
    }
    pub fn contains(&self, peer: i64) -> bool {
        self.chats.contains(&peer)
    }
    pub fn is_locked(&self, peer: i64) -> bool {
        !self.open && self.contains(peer)
    }
    /// Call only after Face ID said yes.
    pub fn unlock(&mut self) {
        self.open = true;
    }
    /// Call when the app leaves the screen.
    pub fn relock(&mut self) {
        self.open = false;
    }
    pub fn chats(&self) -> impl ExactSizeIterator<Item = i64> + '_ {
        self.chats.iter().copied()
    }
}
