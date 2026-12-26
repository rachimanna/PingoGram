//! How PingoGram users recognise each other: three characters that draw nothing, at the end of "О себе".
//! U+2063 is the important one: Telegram drops texts made only of zero-width spaces and joiners.
pub const MARK: &str = "\u{2063}\u{200c}\u{2063}";

pub fn has(about: &str) -> bool {
    about.contains(MARK)
}

/// What the person wrote, without the mark.
pub fn strip(about: &str) -> String {
    about.replace(MARK, "")
}

/// The text to save, or None when the mark is already there or there is no room for it: words matter more.
/// Counted in UTF-16 units, the strictest way Telegram could count.
pub fn add(about: &str, limit: usize) -> Option<String> {
    let units = |s: &str| s.encode_utf16().count();
    (!has(about) && units(about) + units(MARK) <= limit).then(|| format!("{about}{MARK}"))
}
