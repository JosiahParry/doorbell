# Convert to a staticPath

Convert to a staticPath

## Usage

``` r
as.staticPath(path)
```

## Arguments

- path:

  String or `staticPath` object.

## Value

A `staticPath` object.

## Examples

``` r
as.staticPath(tempdir())
#> <staticPath>
#>   Local path:        /tmp/RtmpxyWx4i
#>   Use index.html:    <inherit>
#>   Fallthrough to R:  <inherit>
#>   HTML charset:      <inherit>
#>   Extra headers:     <inherit>
#>   Validation params: <inherit>
#>   Exclude path:      FALSE
#> 
```
