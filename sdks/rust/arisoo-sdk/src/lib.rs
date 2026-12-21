//! Standard-library helpers for Arisoo external jobs.

use std::env;
use std::fmt::Write as _;
use std::io::{self, Write};

/// Returns the Arisoo job context as UTF-8 JSON.
pub fn context_json() -> Result<String, env::VarError> {
    env::var("ARISOO_CONTEXT_JSON")
}

/// Reads a secret injected under the given environment variable.
pub fn get_secret(name: &str) -> Option<String> {
    env::var(name).ok()
}

/// Writes the final structured result line to stdout.
pub fn emit_result(
    ok: bool,
    summary: Option<&str>,
    rows_processed: Option<u64>,
    error_detail: Option<&str>,
) -> io::Result<()> {
    let mut stdout = io::stdout().lock();
    writeln!(
        stdout,
        "{}",
        result_json(ok, summary, rows_processed, error_detail)
    )?;
    stdout.flush()
}

fn result_json(
    ok: bool,
    summary: Option<&str>,
    rows_processed: Option<u64>,
    error_detail: Option<&str>,
) -> String {
    let mut json = format!(r#"{{"ok":{ok}"#);
    if let Some(summary) = summary {
        json.push_str(r#","summary":"#);
        push_json_string(&mut json, summary);
    }
    if let Some(rows) = rows_processed {
        write!(json, r#","rowsProcessed":{rows}"#).expect("writing to String cannot fail");
    }
    if let Some(detail) = error_detail {
        json.push_str(r#","errorDetail":"#);
        push_json_string(&mut json, detail);
    }
    json.push('}');
    json
}

fn push_json_string(output: &mut String, value: &str) {
    output.push('"');
    for character in value.chars() {
        match character {
            '"' => output.push_str(r#"\""#),
            '\\' => output.push_str(r"\\"),
            '\n' => output.push_str(r"\n"),
            '\r' => output.push_str(r"\r"),
            '\t' => output.push_str(r"\t"),
            '\0'..='\u{001f}' => {
                write!(output, r"\u{:04x}", character as u32).expect("writing to String cannot fail");
            }
            _ => output.push(character),
        }
    }
    output.push('"');
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_result_and_escapes_control_characters() {
        assert_eq!(
            result_json(false, Some("hé\n\"x\"\\"), Some(42), Some("\u{0001}")),
            r#"{"ok":false,"summary":"hé\n\"x\"\\","rowsProcessed":42,"errorDetail":"\u0001"}"#
        );
        assert_eq!(result_json(true, None, None, None), r#"{"ok":true}"#);
    }
}
