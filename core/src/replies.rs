//! Quick replies: a short, ordered list of ready texts.
pub const MAX_REPLIES: usize = 100;
/// Telegram's own limit for one message, counted in UTF-16 units.
pub const MAX_TEXT_UTF16: usize = 4096;

#[derive(Default, Debug, PartialEq)]
pub struct QuickReplies {
    items: Vec<String>,
}

impl QuickReplies {
    pub fn items(&self) -> &[String] {
        &self.items
    }
    fn valid(text: &str) -> bool {
        !text.trim().is_empty() && text.encode_utf16().count() <= MAX_TEXT_UTF16
    }
    pub fn add(&mut self, text: &str) -> bool {
        let ok = Self::valid(text) && self.items.len() < MAX_REPLIES;
        if ok {
            self.items.push(text.to_owned());
        }
        ok
    }
    pub fn edit(&mut self, index: usize, text: &str) -> bool {
        match self.items.get_mut(index) {
            Some(slot) if Self::valid(text) => {
                *slot = text.to_owned();
                true
            }
            _ => false,
        }
    }
    pub fn remove(&mut self, index: usize) -> bool {
        let ok = index < self.items.len();
        if ok {
            self.items.remove(index);
        }
        ok
    }
    pub fn move_item(&mut self, from: usize, to: usize) -> bool {
        let ok = from < self.items.len() && to < self.items.len();
        if ok {
            let x = self.items.remove(from);
            self.items.insert(to, x);
        }
        ok
    }
}
