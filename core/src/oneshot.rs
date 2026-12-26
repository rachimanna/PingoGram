//! Which one-time photos, videos, round messages and voice notes stay with you after the sender's copy burns.
//! The timer still runs for the sender; it just does not throw yours away.

/// Facts about a piece of media at the moment it opens.
pub mod fact {
    pub const SECRET_CHAT: u32 = 1;
    /// Open-once photo, video, round message or voice note.
    pub const ONE_TIME: u32 = 2;
    /// A self-destruct timer was set on it.
    pub const SELF_DESTRUCT_TIMER: u32 = 4;
    /// Sent by this user, not somebody else.
    pub const SENT_BY_ME: u32 = 8;
}

/// Hold only what the other side wanted to burn. Secret chats and own outgoing are left alone.
pub fn should_keep(enabled: bool, facts: u32) -> bool {
    enabled
        && facts & fact::SECRET_CHAT == 0
        && facts & fact::SENT_BY_ME == 0
        && facts & (fact::ONE_TIME | fact::SELF_DESTRUCT_TIMER) != 0
}
