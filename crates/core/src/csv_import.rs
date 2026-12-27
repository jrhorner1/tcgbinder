//! Reading other apps' CSV exports, whatever the game: the file's rows with their line
//! numbers and text, and cleaning up its values (header names, prices, dates, tags,
//! card names). Each game's importer maps the columns and matches the cards.

use anyhow::{Result, bail};
use chrono::{DateTime, Datelike, NaiveDate, NaiveDateTime};

use crate::collection::{MAX_TAGS, clean_user_tag, normalize_tags, same_tag, split_tags};

/// A CSV file's header and rows.
#[derive(Debug)]
pub struct CsvFile {
    /// The header names as written.
    pub headers: Vec<String>,
    /// The header names for matching (see [`normalize_header`]).
    pub normalized: Vec<String>,
    /// The header line as it appears in the file.
    pub header: String,
    pub records: Vec<CsvRecord>,
}

/// One row of a CSV file.
#[derive(Debug)]
pub struct CsvRecord {
    /// The 1-based line it starts on.
    pub line: u64,
    /// The row as it appears in the file.
    pub text: String,
    pub fields: Vec<String>,
}

impl CsvRecord {
    /// A column's value, trimmed; "" when the row is too short to have it.
    pub fn get(&self, column: usize) -> &str {
        self.fields.get(column).map_or("", |v| v.trim())
    }
}

/// Reads a CSV file, skipping malformed rows and a leading "sep=," line. An empty file
/// is an error.
pub fn read_csv(data: &[u8]) -> Result<CsvFile> {
    let data = data.strip_prefix("\u{feff}".as_bytes()).unwrap_or(data);
    let mut r = csv::ReaderBuilder::new().has_headers(false).flexible(true).from_reader(data);
    // A malformed row is skipped rather than abandoning the import.
    let records: Vec<csv::StringRecord> = r.records().filter_map(|rec| rec.ok()).collect();
    // Each record's text in the file: from its start to the next record's.
    // With Windows line endings csv puts a record's start on the previous line's \n,
    // so step past line breaks to where its text begins.
    let starts: Vec<usize> = records
        .iter()
        .map(|rec| {
            let at = rec.position().map_or(0, |p| p.byte() as usize).min(data.len());
            at + data[at..].iter().take_while(|&&b| b == b'\r' || b == b'\n').count()
        })
        .collect();
    let text_of = |i: usize| {
        let end = starts.get(i + 1).copied().unwrap_or(data.len()).min(data.len());
        String::from_utf8_lossy(&data[starts[i].min(end)..end]).trim_end_matches(['\r', '\n']).to_string()
    };
    // Each record's line number, counted from its start. (csv's own count is one short
    // after the first record in a file with Windows line endings.)
    let lines: Vec<u64> = starts
        .iter()
        .scan((0usize, 1u64), |(at, line), &start| {
            let start = start.clamp(*at, data.len());
            *line += data[*at..start].iter().filter(|&&b| b == b'\n').count() as u64;
            *at = start;
            Some(*line)
        })
        .collect();
    let mut first = 0;
    // Dragon Shield (and Excel) exports may start with a "sep=," hint line.
    if records.first().and_then(|h| h.get(0)).is_some_and(|h| h.trim().to_lowercase().starts_with("sep=")) {
        first = 1;
    }
    if records.len() <= first {
        bail!("could not read the header row: the file is empty");
    }
    let fields = |rec: &csv::StringRecord| rec.iter().map(str::to_string).collect::<Vec<_>>();
    let headers = fields(&records[first]);
    Ok(CsvFile {
        normalized: headers.iter().map(|h| normalize_header(h)).collect(),
        headers,
        header: text_of(first),
        records: (first + 1..records.len()).map(|i| CsvRecord { line: lines[i], text: text_of(i), fields: fields(&records[i]) }).collect(),
    })
}

/// A header name for matching: lowercase, '_' and '-' as spaces, single spaces.
pub fn normalize_header(h: &str) -> String {
    let h = h.trim_start_matches('\u{feff}').trim().to_lowercase().replace(['_', '-'], " ");
    h.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Counts a column's non-empty values and the ones that couldn't be read.
#[derive(Default)]
pub struct Misses {
    values: usize,
    failed: usize,
}

impl Misses {
    /// Counts one value: `ok` when it could be read.
    pub fn note(&mut self, raw: &str, ok: bool) {
        if !raw.is_empty() {
            self.values += 1;
            self.failed += usize::from(!ok);
        }
    }

    /// A warning when more than half the non-empty values failed.
    pub fn warning(&self, what: &str, column: &str) -> Option<String> {
        (self.failed * 2 > self.values).then(|| {
            format!("The {what} column \"{column}\" couldn't be read in {} of {} rows; those were left blank.", self.failed, self.values)
        })
    }
}

/// The tags in a cell ("binder A; elves deck"): each cleaned, duplicates (ignoring
/// case) dropped, at most MAX_TAGS. A tag that can't be used (including one starting
/// with a system prefix, such as `lot:`) is dropped and counted in
/// `skipped`, so a bad tag never fails the import.
pub fn read_tags(cell: &str, skipped: &mut usize) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for raw in split_tags(cell) {
        match clean_user_tag(&raw).ok() {
            Some(t) if out.iter().any(|o| same_tag(o, &t)) => {}
            Some(t) if out.len() < MAX_TAGS => out.push(t),
            _ => *skipped += 1,
        }
    }
    normalize_tags(&out).unwrap_or_default()
}

/// A warning for tags [`read_tags`] skipped, if it skipped any.
pub fn skipped_tags_warning(skipped: usize) -> Option<String> {
    (skipped > 0).then(|| format!("{skipped} {} skipped: too long or not valid.", if skipped == 1 { "tag was" } else { "tags were" }))
}

/// Accepts "3", "3.0" and " 3 ".
pub fn parse_int_loose(s: &str) -> i64 {
    let s = s.trim();
    s.parse().unwrap_or_else(|_| s.parse::<f64>().map_or(0, |f| f as i64))
}

/// A price in any common notation; `None` if it can't be read (or is negative).
pub fn try_price(s: &str) -> Option<f64> {
    let mut s = s.to_string();
    for sym in ["$", "€", "£", "USD", "EUR"] {
        s = s.replace(sym, "");
    }
    let s = s.trim();
    let s = if s.contains(',') && !s.contains('.') { s.replace(',', ".") } else { s.replace(',', "") }; // European decimal comma
    s.trim().parse::<f64>().ok().filter(|f| *f >= 0.0 && f.is_finite())
}

const DATE_FORMATS: &[&str] = &["%Y-%m-%d", "%Y/%m/%d", "%m/%d/%Y", "%m/%d/%y", "%b %d, %Y", "%d %b %Y"];
const DATETIME_FORMATS: &[&str] = &["%Y-%m-%d %H:%M:%S", "%Y-%m-%dT%H:%M:%S", "%Y-%m-%dT%H:%M:%S%.fZ"];

/// Converts common export date formats to `YYYY-MM-DD`; anything else gives "".
pub fn parse_date(s: &str) -> String {
    let s = s.trim();
    if s.is_empty() {
        return String::new();
    }
    let fmt = |d: NaiveDate| d.format("%Y-%m-%d").to_string();
    if let Some(d) = DATE_FORMATS.iter().find_map(|f| NaiveDate::parse_from_str(s, f).ok()) {
        // "%m/%d/%Y" also reads two-digit years as the first century; those are "%y".
        if d.year_ce().1 >= 100 || !s.contains('/') {
            return fmt(d);
        }
    }
    if let Ok(d) = NaiveDate::parse_from_str(s, "%m/%d/%y") {
        return fmt(d);
    }
    if let Some(d) = DATETIME_FORMATS.iter().find_map(|f| NaiveDateTime::parse_from_str(s, f).ok()) {
        return fmt(d.date());
    }
    if let Ok(d) = DateTime::parse_from_rfc3339(s) {
        return fmt(d.date_naive());
    }
    // e.g. "2018-08-08 00:00:00 UTC"
    s.get(..10).and_then(|p| NaiveDate::parse_from_str(p, "%Y-%m-%d").ok()).map(fmt).unwrap_or_default()
}

/// Folds common accents to their plain letter.
fn fold_accent(c: char) -> &'static str {
    match c {
        'á' | 'à' | 'â' | 'ä' | 'ã' | 'å' => "a",
        'é' | 'è' | 'ê' | 'ë' => "e",
        'í' | 'ì' | 'î' | 'ï' => "i",
        'ó' | 'ò' | 'ô' | 'ö' | 'õ' => "o",
        'ú' | 'ù' | 'û' | 'ü' => "u",
        'ñ' => "n",
        'ç' => "c",
        'æ' => "ae",
        'œ' => "oe",
        _ => "",
    }
}

/// Keeps only lowercase letters and digits, with common accents folded.
pub fn normalize_name(s: &str) -> String {
    let mut out = String::new();
    for c in s.to_lowercase().chars() {
        match fold_accent(c) {
            "" if c.is_alphanumeric() => out.push(c),
            "" => {}
            folded => out.push_str(folded),
        }
    }
    out
}
