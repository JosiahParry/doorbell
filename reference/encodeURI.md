# Encode and decode URLs

Use these like the JavaScript functions with the same names. The characters that
separate the parts of a URL, such as `/`, `⁠?⁠`, `&`, and `⁠#⁠`, aren't encoded by
`encodeURI()` or decoded by `decodeURI()`.

## Usage

``` r
encodeURI(value)

encodeURIComponent(value)

decodeURI(value)

decodeURIComponent(value)
```

## Arguments

|         |                   |
|---------|-------------------|
| `value` | Character vector. |

## Value

A UTF-8 character vector.

## Examples

``` r
encodeURI("/caf\u00e9?x=a b")
encodeURIComponent("a/b")
decodeURIComponent("a%2Fb")
```
