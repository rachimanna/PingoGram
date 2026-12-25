//! Word filter: ignores case, treats ё as е, matches whole words.
//! `казино*` matches every word that starts with "казино".
use std::collections::HashSet;

pub const MAX_RULES: usize = 500;
pub const MAX_RULE_BYTES: usize = 256;

#[derive(Default, Debug, PartialEq)]
pub struct WordFilter {
    rules: Vec<String>,
    words: HashSet<String>,
    prefixes: Vec<String>,
    phrases: Vec<String>,
    symbols: Vec<String>,
}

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
        let key = |r: &str| (normalize(r), r.ends_with('*'), normalize(r).trim().is_empty().then(|| r.to_owned()));
        if self.rules.iter().any(|r| key(r) == key(rule)) {
            return false;
        }
        self.rules.push(rule.to_owned());
        self.rebuild();
        true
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
        for r in &self.rules {
            let n = normalize(r);
            let t = n.trim();
            if t.is_empty() {
                // emoji and punctuation have no words to compare
                self.symbols.push(r.clone());
            } else if r.ends_with('*') {
                self.prefixes.push(format!(" {t}"));
            } else if t.contains(' ') {
                self.phrases.push(n);
            } else {
                self.words.insert(t.to_owned());
            }
        }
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
