# Compatibility no-op

httpuv needs this to restore `.Random.seed` after Rcpp calls; doorbell
does not, so it does nothing.

## Usage

``` r
getRNGState()
```
