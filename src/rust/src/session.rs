//! Encrypts session cookies. The `cookie` crate binds each value to its name,
//! and a changed value doesn't decrypt.

use cookie::{Cookie, CookieJar, Key};
use extendr_api::prelude::*;
use extendr_api::Result;

/// `Key::derive_from()` panics on a shorter one.
const MIN_KEY_BYTES: usize = 32;

fn derive_key(secret: &str) -> Result<Key> {
    if secret.len() < MIN_KEY_BYTES {
        return Err(Error::Other("the key is too short".into()));
    }
    Ok(Key::derive_from(secret.as_bytes()))
}

/// @noRd
#[extendr]
fn seal_cookie(name: String, value: String, secret: &str) -> Result<String> {
    let mut jar = CookieJar::new();
    jar.private_mut(&derive_key(secret)?)
        .add(Cookie::new(name.clone(), value));
    jar.get(&name)
        .map(|c| c.value().to_string())
        .ok_or_else(|| Error::Other("can't encrypt the session".into()))
}

/// `NULL` if someone changed the value or it has another key.
/// @noRd
#[extendr]
fn open_cookie(name: String, value: String, secret: &str) -> Result<Nullable<String>> {
    let opened = CookieJar::new()
        .private(&derive_key(secret)?)
        .decrypt(Cookie::new(name, value))
        .map(|c| c.value().to_string());
    Ok(opened.map_or(Nullable::Null, Nullable::NotNull))
}

/// @noRd
#[extendr]
fn random_key() -> String {
    Key::generate()
        .master()
        .iter()
        .take(MIN_KEY_BYTES)
        .map(|b| format!("{b:02x}"))
        .collect()
}

extendr_module! {
    mod session;
    fn seal_cookie;
    fn open_cookie;
    fn random_key;
}
