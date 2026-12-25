## R CMD check results

0 errors | 0 warnings | 1 note

* This is a new release.

* `mask_httpuv()` and the functions that call it use `unlockBinding()`. They
  replace the functions that a package imports from 'httpuv', so that an app
  runs on doorbell without changing its code. Only an explicit call from the user
  does this, never loading the package, and `unmask_httpuv()` undoes it.

## Before submission

* Vendor the crates with `rextendr::vendor_pkgs()`, and depend on extendr from
  crates.io.
* Publish the pkgdown site, because DESCRIPTION links to it.
