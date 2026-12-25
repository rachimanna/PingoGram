//! Tabs the user may hide. Chats and Settings are not on the list, so there is always a way back.
#[repr(u32)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Tab {
    Contacts = 0,
    Calls = 1,
}

impl Tab {
    pub fn from_raw(v: u32) -> Option<Self> {
        match v {
            0 => Some(Self::Contacts),
            1 => Some(Self::Calls),
            _ => None,
        }
    }
}

#[derive(Default, Debug, PartialEq, Clone, Copy)]
pub struct HiddenTabs(u32);

impl HiddenTabs {
    pub fn from_bits(bits: u32) -> Self {
        Self(bits & 0b11)
    }
    pub fn bits(self) -> u32 {
        self.0
    }
    pub fn set(&mut self, tab: Tab, hidden: bool) {
        let b = 1 << tab as u32;
        self.0 = if hidden { self.0 | b } else { self.0 & !b };
    }
    pub fn is_hidden(self, tab: Tab) -> bool {
        self.0 & (1 << tab as u32) != 0
    }
}
