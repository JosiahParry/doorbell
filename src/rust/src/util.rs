use std::borrow::Cow;

use extendr_api::prelude::*;
use percent_encoding::{percent_decode_str, utf8_percent_encode, AsciiSet, NON_ALPHANUMERIC};

/// What `encodeURIComponent` escapes: everything but `A-Za-z0-9-_.!~*'()`.
const COMPONENT: &AsciiSet = &NON_ALPHANUMERIC
    .remove(b'-')
    .remove(b'_')
    .remove(b'.')
    .remove(b'!')
    .remove(b'~')
    .remove(b'*')
    .remove(b'\'')
    .remove(b'(')
    .remove(b')');

/// What `encodeURI` escapes: as above, but reserved characters stay.
const URI: &AsciiSet = &COMPONENT
    .remove(b';')
    .remove(b',')
    .remove(b'/')
    .remove(b'?')
    .remove(b':')
    .remove(b'@')
    .remove(b'&')
    .remove(b'=')
    .remove(b'+')
    .remove(b'$')
    .remove(b'#');

const RESERVED: &[u8] = b";,/?:@&=+$#";

fn map_strings(x: Strings, f: impl Fn(&str) -> String) -> Strings {
    x.iter()
        .map(|s| {
            if s.is_na() {
                Rstr::na()
            } else {
                Rstr::from(f(s.as_ref()))
            }
        })
        .collect()
}

fn is_ascii(text: &Robj) -> bool {
    text.as_str_iter().is_none_or(|mut v| v.all(str::is_ascii))
}

fn is_utf8(text: &Robj) -> bool {
    let Some(mut strings) = text.as_str_iter() else {
        return true;
    };
    if is_ascii(text) {
        return true;
    }
    strings.all(|s| std::str::from_utf8(s.as_bytes()).is_ok())
        && call!("Encoding", text).is_ok_and(|e| {
            e.as_str_iter()
                .is_some_and(|mut v| v.all(|e| e != "latin1"))
        })
}

/// Can yyjsonr write `x`? Version 0.1.22 crashes on a one-dimensional array
/// and fails on latin1 text, on a data frame without columns, and on types that
/// JSON doesn't have. It writes a `POSIXlt` as a list of its fields.
/// @noRd
#[extendr]
fn suits_json(x: Robj) -> bool {
    can_write(&x)
}

fn can_write(x: &Robj) -> bool {
    let attribute = |name: Symbol| x.get_attrib(name);
    let text = match x.rtype() {
        Rtype::Strings => is_utf8(x),
        Rtype::Integers => attribute(Symbol::levels()).is_none_or(|levels| is_utf8(&levels)),
        Rtype::List => attribute(Symbol::names()).is_none_or(|names| is_utf8(&names)),
        Rtype::Null | Rtype::Logicals | Rtype::Doubles | Rtype::Raw => true,
        _ => false,
    };
    if !text || attribute(Symbol::dim()).is_some_and(|dim| dim.len() == 1) {
        return false;
    }
    if !x.is_list() {
        return true;
    }
    if x.is_empty() {
        return !x.inherits("data.frame");
    }
    // It has 9 to 11 fields, and `inherits()` costs more than the length.
    if matches!(x.len(), 9..=11) && x.inherits("POSIXlt") {
        return false;
    }
    List::try_from(x).is_ok_and(|list| list.values().all(|value| can_write(&value)))
}

/// `json` without the NUL that yyjsonr 0.1.22 adds. Subsetting in R builds an
/// index as long as the text.
/// @noRd
#[extendr]
fn drop_nul(json: Raw) -> Raw {
    match json.as_slice().strip_suffix(&[0]) {
        Some(text) => Raw::from_bytes(text),
        None => json,
    }
}

/// Does JSON text nest arrays and objects deeper than `limit`? yyjsonr overflows
/// the C stack on deep nesting, which ends the R process.
/// @noRd
#[extendr]
fn nests_deeper(json: Raw, limit: i32) -> bool {
    is_nested_deeper(json.as_slice(), limit)
}

pub fn is_nested_deeper(json: &[u8], limit: i32) -> bool {
    let (mut depth, mut quoted, mut escaped) = (0, false, false);
    for byte in json {
        match byte {
            _ if escaped => escaped = false,
            b'\\' => escaped = quoted,
            b'"' => quoted = !quoted,
            b'[' | b'{' if !quoted => depth += 1,
            b']' | b'}' if !quoted => depth -= 1,
            _ => {}
        }
        if depth > limit {
            return true;
        }
    }
    false
}

/// `text` in UTF-8. extendr reads strings as UTF-8 without checking, and R also
/// has latin1 and native strings.
pub fn to_utf8(text: &Robj) -> Cow<'_, Robj> {
    if is_ascii(text) {
        return Cow::Borrowed(text);
    }
    match call!("enc2utf8", text) {
        Ok(converted) => Cow::Owned(converted),
        Err(_) => Cow::Owned(r!(NULL)),
    }
}

/// Expects UTF-8 input; see `encodeURI()` in R/utils.R.
/// @noRd
#[extendr]
fn encode_uri(value: Strings) -> Strings {
    map_strings(value, |s| utf8_percent_encode(s, URI).to_string())
}

/// Expects UTF-8 input; see `encodeURIComponent()` in R/utils.R.
/// @noRd
#[extendr]
fn encode_uri_component(value: Strings) -> Strings {
    map_strings(value, |s| utf8_percent_encode(s, COMPONENT).to_string())
}

/// Expects UTF-8 input; see `decodeURI()` in R/utils.R.
/// @noRd
#[extendr]
fn decode_uri(value: Strings) -> Strings {
    map_strings(value, |s| {
        // Escapes of reserved characters stay as they are.
        let mut out = String::with_capacity(s.len());
        let mut start = 0;
        for (i, _) in s.match_indices('%') {
            let reserved = s
                .get(i + 1..i + 3)
                .and_then(|h| u8::from_str_radix(h, 16).ok())
                .is_some_and(|b| RESERVED.contains(&b));
            if reserved && i >= start {
                out.push_str(&percent_decode_str(&s[start..i]).decode_utf8_lossy());
                out.push_str(&s[i..i + 3]);
                start = i + 3;
            }
        }
        out.push_str(&percent_decode_str(&s[start..]).decode_utf8_lossy());
        out
    })
}

/// Expects UTF-8 input; see `decodeURIComponent()` in R/utils.R.
/// @noRd
#[extendr]
fn decode_uri_component(value: Strings) -> Strings {
    map_strings(value, |s| {
        percent_decode_str(s).decode_utf8_lossy().into_owned()
    })
}

/// The name of a status code, such as `404 Not Found`.
/// @noRd
#[extendr]
fn status_text(status: i32) -> String {
    let reason = u16::try_from(status)
        .ok()
        .and_then(|s| hyper::StatusCode::from_u16(s).ok())
        .and_then(|s| s.canonical_reason());
    match reason {
        Some(reason) => format!("{status} {reason}"),
        None => status.to_string(),
    }
}

/// The MIME type a file's extension suggests.
/// @noRd
#[extendr]
fn guess_type(path: &str) -> String {
    let mime = mime_guess::from_path(path).first_or_octet_stream();
    if mime.type_() == "text" {
        format!("{mime}; charset=UTF-8")
    } else {
        mime.to_string()
    }
}

/// Check whether an address is IPv4 or IPv6
///
/// @param ip String. An IP address.
/// @return `4`, `6`, or `-1` for anything else.
/// @examples
/// ipFamily("127.0.0.1")
/// ipFamily("::1")
/// ipFamily("localhost")
/// @export
#[extendr(r_name = "ipFamily")]
fn ip_family(ip: &str) -> i32 {
    // IPv6 addresses may carry a zone id, e.g. "fe80::1%en0".
    if let Some((addr, _zone)) = ip.split_once('%') {
        return if addr.parse::<std::net::Ipv6Addr>().is_ok() {
            6
        } else {
            -1
        };
    }
    match ip.parse::<std::net::IpAddr>() {
        Ok(std::net::IpAddr::V4(_)) => 4,
        Ok(std::net::IpAddr::V6(_)) => 6,
        Err(_) => -1,
    }
}

extendr_module! {
    mod util;
    fn suits_json;
    fn drop_nul;
    fn nests_deeper;
    fn status_text;
    fn guess_type;
    fn encode_uri;
    fn encode_uri_component;
    fn decode_uri;
    fn decode_uri_component;
    fn ip_family;
}
