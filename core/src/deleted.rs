//! Which messages stay "under the ice" after the other person deletes them.
//! Only ids and times live here. The text stays in Telegram's own database.
use std::collections::{HashMap, VecDeque};

pub const MAX_KEPT: usize = 20_000;

/// Facts about a message at the moment it is deleted.
pub mod fact {
    pub const SECRET_CHAT: u32 = 1;
    /// Self-destructing or view-once.
    pub const DISAPPEARING: u32 = 2;
    /// Deleted by this user, on any of their devices.
    pub const DELETED_BY_ME: u32 = 4;
    /// The chat has auto-delete switched on.
    pub const AUTO_DELETE: u32 = 8;
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Key {
    pub peer: i64,
    pub space: i32,
    pub id: i32,
}

#[derive(Default, Debug, PartialEq)]
pub struct DeletedLog {
    at: HashMap<Key, i32>,
    order: VecDeque<Key>,
}

/// Anything the sender meant to vanish really does vanish.
pub fn should_keep(enabled: bool, facts: u32) -> bool {
    enabled && facts & (fact::SECRET_CHAT | fact::DISAPPEARING | fact::DELETED_BY_ME | fact::AUTO_DELETE) == 0
}

impl DeletedLog {
    /// Returns the oldest entry when it had to make room; the app then removes that message for real.
    pub fn mark(&mut self, key: Key, at: i32) -> Option<Key> {
        if self.at.contains_key(&key) {
            return None;
        }
        self.at.insert(key, at);
        self.order.push_back(key);
        if self.order.len() <= MAX_KEPT {
            return None;
        }
        let old = self.order.pop_front()?;
        self.at.remove(&old);
        Some(old)
    }
    pub fn time(&self, key: Key) -> Option<i32> {
        self.at.get(&key).copied()
    }
    pub fn forget(&mut self, key: Key) -> bool {
        let had = self.at.remove(&key).is_some();
        if had {
            self.order.retain(|k| *k != key);
        }
        had
    }
    pub fn forget_peer(&mut self, peer: i64) {
        self.order.retain(|k| k.peer != peer);
        self.at.retain(|k, _| k.peer != peer);
    }
    pub fn len(&self) -> usize {
        self.order.len()
    }
    pub fn is_empty(&self) -> bool {
        self.order.is_empty()
    }
    pub fn iter(&self) -> impl Iterator<Item = (Key, i32)> + '_ {
        self.order.iter().map(|k| (*k, self.at[k]))
    }
}
