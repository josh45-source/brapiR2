## R CMD check results

0 errors | 0 warnings | 0 notes

## Submission

This is a patch release. In 0.2.1, several examples requested record IDs
from the public BrAPI test server that the server no longer has since its
demo data changed, so they failed with HTTP 404 when run with --run-donttest.
In line with the CRAN policy on Internet resources, examples now look up
existing IDs and turn a failed request into an informative message, and the
vignette builds even if the server fails partway through. We are submitting
within two months of 0.2.1 so that the version on CRAN complies.

## Internet resources

Examples and integration tests use the public BrAPI test server only after
`brapi_ping()` receives a successful JSON response; a request that then fails
prints a message instead of an error. Integration tests are skipped on CRAN.
A few \donttest examples can take several seconds of elapsed time, with
negligible CPU time, while waiting on the server's asynchronous search
endpoints.

## Test environments

* local Windows 11, R 4.6.1
* win-builder: R-devel (2026-11-17 r90926) and R 4.6.2
* GitHub Actions: macOS (R release), Windows (R release), Ubuntu (R-devel,
  release, oldrel-1 and 4.1)

## Reverse dependencies

There are no reverse dependencies.