# Encode and decode URLs

These match the JavaScript functions with the same names. `encodeURI()`
doesn't encode the characters that separate the parts of a URL, such as `/`,
`⁠?⁠`, `&`, and `⁠#⁠`, and `decodeURI()` doesn't decode them.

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
