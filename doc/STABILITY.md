# What does not change

PTA has not published a release. Until 0.9.0 nothing is frozen: the `.pta`
container (`doc/FORMAT.md`), the codecs `pta1`, `bcx1`, `bch1` and `etx1` and the C interface
may change.

From the first published release on, what a release wrote is read by every
later one. What a later release wrote may not open in an earlier one, which
says so ("written by a newer PTA", `PTA_E_VERSION`) instead of reading it as
something else. When the formats freeze, this page will list what is fixed.

The bytes PTA writes do not depend on the number of threads, the compiler,
its options or the platform.
