//! About when a Telegram account was made, judged by its number: numbers are given out in order, more or less.
//! The points come from the MIT-licensed data of github.com/jobians/telegram-id-age, smoothed so that a higher number
//! is never older. Half of the accounts there are within about a month of this, nine out of ten within four.

/// Account number, and tenths of a month since January 2013.
const KNOWN: [(i64, i64); 31] = [
    (0, 74), (2768409, 100), (11538514, 130), (38015510, 140), (54845238, 206), (101260938, 262), (103204956, 290),
    (143445125, 350), (181783990, 393), (278941742, 443), (297621225, 475), (352940995, 497), (400169472, 550),
    (805158066, 785), (1974255900, 1054), (5027173742, 1072), (5058656439, 1099), (5265465317, 1109), (5579299366, 1169),
    (5694304508, 1172), (5830579892, 1208), (6326011828, 1262), (6540611293, 1320), (6912423865, 1334), (7089384263, 1374),
    (7827228080, 1451), (7864120329, 1494), (8581974293, 1565), (8625334644, 1602), (8947299429, 1628), (8976922282, 1641),
];

/// Year and month, 1 to 12. Numbers past the last known one get its month: they are at least that new.
pub fn made(id: i64) -> Option<(i32, i32)> {
    if id <= 0 {
        return None;
    }
    let next = KNOWN.partition_point(|k| k.0 <= id);
    let (from, at) = KNOWN[next - 1];
    let tenths = match KNOWN.get(next) {
        Some((to, end)) => at + (end - at) * (id - from) / (to - from),
        None => at,
    };
    let month = (tenths / 10) as i32;
    Some((2013 + month / 12, month % 12 + 1))
}
