# High-zoom map snapshots

## Round 1 (Antigravity, read-only, 2027-01-01, base 73ebe0c0)

Reviewed the cache implementation and regression tests, including independent
pixel rounding, texture bounds, viewport cropping, child metrics and input
invalidation. Both zoom regressions failed at 3200 × 2622 visible pixels on
the base. The five focused Flutter test files passed after the change.

CLEAN
