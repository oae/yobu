const MAX_PREVIEW_CHARS: usize = 1200;
const TAB_WIDTH: usize = 4;

pub fn prettify_code_preview(preview: &str, language: Option<&str>) -> String {
    let normalized = preview.replace("\r\n", "\n").replace('\r', "\n");
    let mut lines = normalized.lines().map(expand_tabs).collect::<Vec<_>>();
    while lines.first().is_some_and(|line| line.trim().is_empty()) {
        lines.remove(0);
    }
    while lines.last().is_some_and(|line| line.trim().is_empty()) {
        lines.pop();
    }

    let common_indent = lines
        .iter()
        .filter(|line| !line.trim().is_empty())
        .map(|line| line.len() - line.trim_start_matches(' ').len())
        .min()
        .unwrap_or(0);
    let mut compact = Vec::with_capacity(lines.len());
    let mut previous_blank = false;
    for line in lines {
        let line = line.get(common_indent..).unwrap_or(&line).trim_end();
        let blank = line.is_empty();
        if blank && previous_blank {
            continue;
        }
        compact.push(line.to_owned());
        previous_blank = blank;
    }
    let compact = compact.join("\n");

    let json = serde_json::from_str::<serde_json::Value>(&compact)
        .ok()
        .filter(|value| value.is_array() || value.is_object());
    let presented = if language.is_some_and(|language| matches!(language, "json" | "jsonl"))
        || json.is_some()
    {
        json.and_then(|value| serde_json::to_string_pretty(&value).ok())
            .unwrap_or(compact)
    } else {
        compact
    };
    bounded(&presented, MAX_PREVIEW_CHARS)
}

fn expand_tabs(line: &str) -> String {
    let mut expanded = String::with_capacity(line.len());
    let mut column = 0;
    for character in line.chars() {
        if character == '\t' {
            let spaces = TAB_WIDTH - column % TAB_WIDTH;
            expanded.extend(std::iter::repeat_n(' ', spaces));
            column += spaces;
        } else {
            expanded.push(character);
            column += 1;
        }
    }
    expanded
}

fn bounded(value: &str, max_chars: usize) -> String {
    let mut characters = value.chars();
    let mut output = characters.by_ref().take(max_chars).collect::<String>();
    if characters.next().is_some() {
        output.pop();
        output.push('…');
    }
    output
}

#[cfg(test)]
mod tests {
    use super::prettify_code_preview;

    #[test]
    fn normalizes_indent_tabs_and_blank_runs() {
        assert_eq!(
            prettify_code_preview(
                "\r\n\tfn main() {\r\n\t\tlet x = 1;\r\n\r\n\r\n\t}\r\n",
                Some("rust")
            ),
            "fn main() {\n    let x = 1;\n\n}"
        );
    }

    #[test]
    fn pretty_prints_complete_json_only() {
        assert_eq!(
            prettify_code_preview("{\"name\":\"yobu\",\"ok\":true}", Some("json")),
            "{\n  \"name\": \"yobu\",\n  \"ok\": true\n}"
        );
        assert_eq!(
            prettify_code_preview("{\"name\":", Some("json")),
            "{\"name\":"
        );
    }

    #[test]
    fn keeps_unicode_within_wire_bound() {
        let preview = "😀".repeat(1300);
        let output = prettify_code_preview(&preview, Some("rust"));
        assert_eq!(output.chars().count(), 1200);
        assert!(output.ends_with('…'));
    }
}
