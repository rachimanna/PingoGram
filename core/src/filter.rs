//! Word filter: ignores case, treats ё as е, matches whole words.
//! `казино*` matches every word that starts with "казино".
use std::{collections::HashSet, sync::atomic::{AtomicU64, Ordering}};

pub const MAX_RULES: usize = 500;
pub const MAX_RULE_BYTES: usize = 256;

#[derive(Default, Debug, PartialEq)]
pub struct WordFilter {
    rules: Vec<String>,
    words: HashSet<String>,
    prefixes: Vec<String>,
    phrases: Vec<String>,
    symbols: Vec<String>,
    /// What makes two rules the same.
    keys: HashSet<(String, bool, Option<String>)>,
    changes: Changes,
}

/// Goes up with every change, so an answer from before can be told apart. Lists with the same rules are still the same.
#[derive(Default, Debug)]
struct Changes(u64);
impl PartialEq for Changes {
    fn eq(&self, _: &Self) -> bool {
        true
    }
}
/// Shared by all lists: the settings can be replaced as a whole.
static LAST_CHANGE: AtomicU64 = AtomicU64::new(0);

fn invisible(c: char) -> bool {
    matches!(c, '\u{ad}' | '\u{200b}'..='\u{200f}' | '\u{2060}' | '\u{feff}' | '\u{300}'..='\u{36f}')
}

/// Lowercased words, each surrounded by single spaces: " привет мир ".
fn normalize(text: &str) -> String {
    let mut out = String::with_capacity(text.len() + 2);
    out.push(' ');
    for c in text.chars().filter(|c| !invisible(*c)) {
        if c.is_alphanumeric() {
            for l in c.to_lowercase().filter(|l| !invisible(*l)) {
                out.push(if l == 'ё' { 'е' } else { l });
            }
        } else if !out.ends_with(' ') {
            out.push(' ');
        }
    }
    if !out.ends_with(' ') {
        out.push(' ');
    }
    out
}

impl WordFilter {
    pub fn rules(&self) -> &[String] {
        &self.rules
    }

    /// False if the rule is empty, too long, already there, or the list is full.
    pub fn add(&mut self, rule: &str) -> bool {
        let rule = rule.trim();
        if rule.is_empty() || rule.len() > MAX_RULE_BYTES || self.rules.len() >= MAX_RULES {
            return false;
        }
        if !self.take(rule) {
            return false;
        }
        self.rules.push(rule.to_owned());
        self.changes = Changes(LAST_CHANGE.fetch_add(1, Ordering::Relaxed) + 1);
        true
    }

    pub fn changes(&self) -> u64 {
        self.changes.0
    }

    pub fn remove(&mut self, index: usize) -> bool {
        if index >= self.rules.len() {
            return false;
        }
        self.rules.remove(index);
        self.rebuild();
        true
    }

    fn rebuild(&mut self) {
        self.words.clear();
        self.prefixes.clear();
        self.phrases.clear();
        self.symbols.clear();
        self.keys.clear();
        self.changes = Changes(LAST_CHANGE.fetch_add(1, Ordering::Relaxed) + 1);
        for r in std::mem::take(&mut self.rules) {
            self.take(&r);
            self.rules.push(r);
        }
    }

    /// Puts one rule where `matches` looks for it. False when it is there already.
    fn take(&mut self, r: &str) -> bool {
        let n = normalize(r);
        let t = n.trim();
        if !self.keys.insert((n.clone(), r.ends_with('*'), t.is_empty().then(|| r.to_owned()))) {
            return false;
        }
        if t.is_empty() {
            // emoji and punctuation have no words to compare
            self.symbols.push(r.to_owned());
        } else if r.ends_with('*') {
            self.prefixes.push(format!(" {t}"));
        } else if t.contains(' ') {
            self.phrases.push(n);
        } else {
            self.words.insert(t.to_owned());
        }
        true
    }

    pub fn matches(&self, text: &str) -> bool {
        if self.rules.is_empty() || text.is_empty() {
            return false;
        }
        if self.symbols.iter().any(|s| text.contains(s.as_str())) {
            return true;
        }
        let n = normalize(text);
        (!self.words.is_empty() && n.split(' ').any(|w| self.words.contains(w)))
            || self.prefixes.iter().chain(&self.phrases).any(|p| n.contains(p.as_str()))
    }
}
