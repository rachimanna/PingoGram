//! Whether PingoGram ignores a chat's or channel's "restrict saving content" flag.
//! Secret chats keep the flag either way: both sides agreed to it.

pub mod fact {
    /// The chat or channel has "Restrict saving content" turned on.
    pub const NO_FORWARDS: u32 = 1;
    pub const SECRET_CHAT: u32 = 2;
}

/// With the switch on, copying, saving and screenshots work in a protected chat. Forwarding does not: the server refuses it.
pub fn allow(enabled: bool, facts: u32) -> bool {
    enabled && facts & fact::SECRET_CHAT == 0 && facts & fact::NO_FORWARDS != 0
}
