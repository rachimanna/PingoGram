//! Which messages stay "under the ice" after they are deleted, by the other person or by this user.
//! Only ids and times live here. The text stays in Telegram's own database.
use std::collections::{BTreeMap, HashMap};

/// For one account.
pub const MAX_KEPT: usize = 20_000;

/// Facts about a message at the moment it is deleted.
pub mod fact {
    pub const SECRET_CHAT: u32 = 1;
    /// Self-destructing or view-once.
    pub const DISAPPEARING: u32 = 2;
    /// The chat has auto-delete switched on.
    pub const AUTO_DELETE: u32 = 8;
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Key {
    pub peer: i64,
    pub space: i32,
    pub id: i32,
}

/// Each account has a list of its own: two people can have the same chat with different message numbers.
#[derive(Default, Debug)]
pub struct DeletedLog(BTreeMap<i64, List>);

/// Entries from before accounts were told apart. They answer for every account.
pub const ANY_ACCOUNT: i64 = 0;

#[derive(Default, Debug, PartialEq)]
struct List {
    at: HashMap<Key, (i32, u64)>,
    // Sequence numbers are local to this run. Removing many messages no longer
    // scans the whole account once per message.
    order: BTreeMap<u64, Key>,
    next: u64,
}

impl PartialEq for DeletedLog {
    fn eq(&self, other: &Self) -> bool {
        self.iter().eq(other.iter())
    }
}

/// Anything the sender meant to vanish really does vanish.
pub fn should_keep(enabled: bool, facts: u32) -> bool {
    enabled && facts & (fact::SECRET_CHAT | fact::DISAPPEARING | fact::AUTO_DELETE) == 0
}

impl DeletedLog {
    /// Returns the account's oldest entry when it had to make room; the app then removes that message for real.
    pub fn mark(&mut self, account: i64, key: Key, at: i32) -> Option<Key> {
        if self.time(account, key).is_some() {
            return None;
        }
        let list = self.0.entry(account).or_default();
        let seq = list.next;
        list.next += 1;
        list.at.insert(key, (at, seq));
        list.order.insert(seq, key);
        if list.order.len() <= MAX_KEPT {
            return None;
        }
        let (_, old) = list.order.pop_first()?;
        list.at.remove(&old);
        Some(old)
    }
    pub fn time(&self, account: i64, key: Key) -> Option<i32> {
        [account, ANY_ACCOUNT].iter().find_map(|a| self.0.get(a)?.at.get(&key).map(|entry| entry.0))
    }
    pub fn forget(&mut self, account: i64, key: Key) -> bool {
        let mut had = false;
        for a in [account, ANY_ACCOUNT] {
            if let Some(list) = self.0.get_mut(&a) {
                if let Some((_, seq)) = list.at.remove(&key) {
                    list.order.remove(&seq);
                    had = true;
                }
            }
        }
        had
    }
    /// The marked messages of one chat.
    pub fn of_peer(&self, account: i64, peer: i64) -> Vec<Key> {
        [account, ANY_ACCOUNT].iter().filter_map(|a| self.0.get(a)).flat_map(|l| l.order.values().copied().filter(|k| k.peer == peer)).collect()
    }
    pub fn forget_peer(&mut self, account: i64, peer: i64) {
        for a in [account, ANY_ACCOUNT] {
            if let Some(list) = self.0.get_mut(&a) {
                list.order.retain(|_, k| k.peer != peer);
                list.at.retain(|k, _| k.peer != peer);
            }
        }
    }
    pub fn len(&self) -> usize {
        self.0.values().map(|l| l.order.len()).sum()
    }
    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }
    /// Account by account, the oldest first.
    pub fn iter(&self) -> impl Iterator<Item = (i64, Key, i32)> + '_ {
        self.0.iter().flat_map(|(a, l)| l.order.values().map(move |k| (*a, *k, l.at[k].0)))
    }
}
