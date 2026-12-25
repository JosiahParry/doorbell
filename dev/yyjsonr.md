# yyjsonr findings

doorbell works around these problems in yyjsonr 0.1.22.

- `write_json_raw(array(1:3))` crashes R or never returns.
  So do `table(x)` and `tapply()` results, at any depth.
- `write_json_raw(list(a = x))` fails if `x` is latin1.
  It could translate strings with `Rf_translateCharUTF8()`.
- `write_json_raw(data.frame())` fails with `attempt access index 0/0 in VECTOR_ELT`.
- `write_json_raw()` returns the string's final NUL byte.
- `read_json_str()` overflows the C stack on deeply nested arrays, around 100,000 levels.
  R exits, so doorbell rejects JSON with more than 500 levels.
