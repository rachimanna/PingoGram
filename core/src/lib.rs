//! PingoGram feature logic. Swift draws, Rust decides.
#![deny(unsafe_op_in_unsafe_fn)]
pub mod age;
pub mod deleted;
pub mod ffi;
pub mod filter;
pub mod lock;
pub mod mark;
pub mod oneshot;
pub mod protected;
pub mod replies;
pub mod stories;
pub mod store;
pub mod tabs;
pub mod voice;

use deleted::DeletedLog;
use filter::WordFilter;
use lock::ChatLock;
use replies::QuickReplies;
use tabs::HiddenTabs;

/// Everything the PingoGram settings page can change, plus what it has to remember.
#[derive(Default, Debug, PartialEq)]
pub struct State {
    /// Off until the user turns it on.
    pub keep_deleted: bool,
    pub filter_on: bool,
    pub lock_on: bool,
    pub chat_snow: bool,
    /// Copies of the logins in the Keychain.
    pub session_copies: bool,
    /// Keep open-once photos, videos, round messages and voice notes.
    pub keep_oneshot: bool,
    /// Ignore the author's ban on screenshots and saving in stories.
    pub keep_stories: bool,
    /// Ignore the "restrict saving content" flag in chats and channels.
    pub ignore_protected: bool,
    /// Pingo on the message field was turned off. The other way round from the rest: files written before him show him.
    pub chat_pet_off: bool,
    /// Pingo gathers snow in chats and throws it.
    pub pet_snow: bool,
    /// Which badge waits behind the camera cutout. The app knows what the numbers mean.
    pub badge: u32,
    /// The level the user's own profile shows on this phone; 0 is the real one.
    pub level: u16,
    /// The user's own profile shows a verification mark on this phone.
    pub verified: bool,
    /// Ghost mode: what the server is not told. Bits: 1 online, 2 read, 4 typing, 8 stories, 16 screenshots.
    pub ghost: u8,
    /// Whose mark. The app knows what the numbers mean; three bits are kept.
    pub seal: u8,
    pub voice_on: bool,
    /// Which of the voices, even while they are off.
    pub voice: u8,
    pub voice_pitch: i8,
    pub filter: WordFilter,
    pub replies: QuickReplies,
    pub deleted: DeletedLog,
    pub lock: ChatLock,
    pub tabs: HiddenTabs,
}

impl State {
    pub fn hides_message(&self, text: &str) -> bool {
        self.filter_on && self.filter.matches(text)
    }
    pub fn chat_is_locked(&self, peer: i64) -> bool {
        self.lock_on && self.lock.is_locked(peer)
    }
}
