use base64::Engine;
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

/// Decode everything except escapes of reserved characters, which
/// `decodeURI` must leave as they are.
fn decode_keep_reserved(s: &str) -> String {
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

/// @rdname encodeURI
/// @export
#[extendr(r_name = "decodeURI")]
fn decode_uri(value: Strings) -> Strings {
    map_strings(value, decode_keep_reserved)
}

/// @rdname encodeURI
/// @export
#[extendr(r_name = "decodeURIComponent")]
fn decode_uri_component(value: Strings) -> Strings {
    map_strings(value, |s| percent_decode_str(s).decode_utf8_lossy().into_owned())
}

/// Convert a raw vector to a base64 string
///
/// @param x A raw vector.
/// @export
#[extendr(r_name = "rawToBase64")]
fn raw_to_base64(x: Raw) -> String {
    base64::engine::general_purpose::STANDARD.encode(x.as_slice())
}

/// Is an address IPv4 or IPv6?
///
/// @param ip A single string.
/// @return `4`, `6`, or `-1` if it is neither.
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
    fn encode_uri;
    fn encode_uri_component;
    fn decode_uri;
    fn decode_uri_component;
    fn raw_to_base64;
    fn ip_family;
}
