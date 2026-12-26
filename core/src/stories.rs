//! Whether PingoGram ignores the author's ban on screenshots and saving in a story.
//! A close-friends story is spared: it was shown out of trust.

/// What the author set on this one story.
pub mod fact {
    pub const FORBIDS_COPY: u32 = 1;
    pub const FORBIDS_FORWARD: u32 = 2;
    pub const CLOSE_FRIENDS: u32 = 4;
}

/// With the switch on, the screenshot blur comes off and the save button is drawn.
pub fn allow_capture(enabled: bool, facts: u32) -> bool {
    enabled
        && facts & fact::CLOSE_FRIENDS == 0
        && facts & (fact::FORBIDS_COPY | fact::FORBIDS_FORWARD) != 0
}
