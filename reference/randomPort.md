# Find a free port

Tries random ports, except those that browsers refuse to open.

## Usage

``` r
randomPort(min = 1024L, max = 49151L, host = "127.0.0.1", n = 20)
```

## Arguments

|              |                                              |
|--------------|----------------------------------------------|
| `min`, `max` | Integer. The lowest and highest port to try. |
| `host`       | String. Address to test.                     |
| `n`          | Integer. How many ports to try.              |

## Value

A port number. It is an error if none of the ports is free.

## Examples

``` r
randomPort()
```
