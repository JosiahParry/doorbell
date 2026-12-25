//! `multipart/form-data` bodies, which browsers send for forms with files.

use extendr_api::prelude::*;
use extendr_api::Result;
use memchr::memmem;

#[derive(Debug, Default, PartialEq)]
struct Part<'a> {
    field: String,
    filename: Option<String>,
    media_type: Option<String>,
    content: &'a [u8],
}

/// `None` if the body doesn't follow the format.
fn parse_parts<'a>(body: &'a [u8], boundary: &str) -> Option<Vec<Part<'a>>> {
    let opening = format!("--{boundary}");
    let delimiter = format!("\r\n{opening}");
    let start = if body.starts_with(opening.as_bytes()) {
        opening.len()
    } else {
        memmem::find(body, delimiter.as_bytes())? + delimiter.len()
    };
    let mut rest = &body[start..];
    let mut parts = Vec::new();
    while !rest.starts_with(b"--") {
        let line = memmem::find(rest, b"\r\n")?;
        if !rest[..line].iter().all(|b| b" \t".contains(b)) {
            return None;
        }
        // Keeps the line break, so that a part without headers also ends with
        // an empty line.
        rest = &rest[line..];
        let head = memmem::find(rest, b"\r\n\r\n")?;
        let content = &rest[head + 4..];
        let end = memmem::find(content, delimiter.as_bytes())?;
        let mut part = parse_head(std::str::from_utf8(&rest[..head]).ok()?)?;
        part.content = &content[..end];
        parts.push(part);
        rest = &content[end + delimiter.len()..];
    }
    Some(parts)
}

fn parse_head<'a>(head: &str) -> Option<Part<'a>> {
    let mut part = Part::default();
    let mut named = false;
    for line in head.split("\r\n") {
        let Some((name, value)) = line.split_once(':') else {
            continue;
        };
        if name.eq_ignore_ascii_case("content-disposition") {
            part.field = parameter(value, "name")?;
            part.filename = parameter(value, "filename");
            named = true;
        } else if name.eq_ignore_ascii_case("content-type") {
            part.media_type = Some(value.trim().to_string());
        }
    }
    named.then_some(part)
}

/// Can a quote before `rest` close the value? Otherwise it is an escaped quote.
fn ends_value(rest: &str) -> bool {
    let rest = rest.trim_start();
    rest.is_empty() || rest.starts_with(';')
}

/// One parameter of a header value, such as `name="photo"`.
fn parameter(value: &str, wanted: &str) -> Option<String> {
    let mut rest = value.split_once(';')?.1;
    loop {
        let (name, after) = rest.split_once('=')?;
        let after = after.trim_start();
        let (text, next) = match after.strip_prefix('"') {
            Some(quoted) => {
                let mut end = quoted.find('"')?;
                while quoted[..end].ends_with('\\') && !ends_value(&quoted[end + 1..]) {
                    end += 1 + quoted[end + 1..].find('"')?;
                }
                (quoted[..end].replace("\\\"", "\""), &quoted[end + 1..])
            }
            None => {
                let end = after.find(';').unwrap_or(after.len());
                (after[..end].trim().to_string(), &after[end..])
            }
        };
        if name.trim().eq_ignore_ascii_case(wanted) {
            // Browsers escape quotes and line breaks like this.
            let text = text.replace("%22", "\"");
            return (!text.contains('\0')).then_some(text);
        }
        rest = next.split_once(';')?.1;
    }
}

#[derive(IntoList)]
struct RPart {
    field: String,
    filename: Robj,
    media_type: Robj,
    content: Raw,
}

/// The parts of a form, in order.
/// @noRd
#[extendr]
fn parse_multipart(body: Raw, content_type: &str) -> Result<List> {
    let bad = || Error::Other("the body is not a valid multipart form".into());
    let boundary = parameter(content_type, "boundary").ok_or_else(bad)?;
    let parts = parse_parts(body.as_slice(), &boundary).ok_or_else(bad)?;
    let optional = |x: Option<String>| x.map_or_else(|| Robj::from(()), Robj::from);
    Ok(List::from_values(parts.into_iter().map(|part| RPart {
        field: part.field,
        filename: optional(part.filename),
        media_type: optional(part.media_type),
        content: Raw::from_bytes(part.content),
    })))
}

extendr_module! {
    mod multipart;
    fn parse_multipart;
}
