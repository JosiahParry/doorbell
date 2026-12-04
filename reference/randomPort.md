# Find a free TCP port

Tries random ports in `[min, max]`, skipping ports that browsers refuse
to connect to.

## Usage

``` r
randomPort(min = 1024L, max = 49151L, host = "127.0.0.1", n = 20)
```

## Arguments

- min, max:

  Port range.

- host:

  Address to test.

- n:

  Number of ports to try.

## Value

An available port.
