# Changelog

## 1.0.0

First Wally release of AyoPrismatic’s fork of `sleitnick/quaternion@0.2.3`. The original API and exported `Quaternion` type are retained.

- Reuse frozen inputs for unchanged interpolation endpoints, repeated rotations, zero angular steps and normalization of exactly unit-length values. A flipped endpoint still returns the negated quaternion.
- Compute the dot product and inverse cosine once in `RotateTowards`. Preserve the short arc, near-parallel threshold and extrapolation behavior.
- Read each component once when multiplying quaternions or rotating vectors. Use local helpers for construction, multiplication and dot products.
- Skip reading a zero vector when constructing a CFrame at the origin.
- Add independent rotation checks, seeded comparisons with the upstream code and a benchmark in the source repository. Only the runtime, manifest, documentation and MIT license ship through Wally.
