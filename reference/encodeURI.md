# URI encoding and decoding

Encode and decode strings the way browsers do (see MDN's
`encodeURIComponent`). `encodeURI()` leaves the reserved characters
`;,/?:@&=+$#` alone; `decodeURI()` leaves them encoded. Input is
converted to UTF-8 first, and decoded strings are UTF-8.

## Usage

``` r
decodeURI(value)

decodeURIComponent(value)

encodeURI(value)

encodeURIComponent(value)
```

## Arguments

- value:

  A character vector.
