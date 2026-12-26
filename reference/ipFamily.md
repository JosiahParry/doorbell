# Check whether an address is IPv4 or IPv6

Check whether an address is IPv4 or IPv6

## Usage

``` r
ipFamily(ip)
```

## Arguments

|      |                        |
|------|------------------------|
| `ip` | String. An IP address. |

## Value

`4`, `6`, or `-1` for anything else.

## Examples

``` r
ipFamily("127.0.0.1")
ipFamily("::1")
ipFamily("localhost")
```
