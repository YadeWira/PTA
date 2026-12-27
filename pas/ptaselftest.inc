{ The expected .pta of each selftest sample (size and BLAKE3-128). They
  change only when the codec or the container does: take the new values from
  the failure lines of `pta selftest`. }
const
  SELFTEST_COUNT = 6;
  SELFTEST_NAMES: array[0..SELFTEST_COUNT - 1] of string = ('raw', 'dds-array', 'ktx1-cube', 'ktx2-array', 'bc7-modes', 'dds-noise');
  SELFTEST_PTA_SIZE: array[0..SELFTEST_COUNT - 1] of Integer = (221, 576, 941, 515, 940, 548);
  SELFTEST_HASH: array[0..SELFTEST_COUNT - 1] of string = ('e3c4fcaa161b5327d77d8c88bf295ca4',
    '8687e072eb71ece993f9bc8a9eb393a7',
    '2cd43aae99fd91d64c4a2440885167ca',
    '82bc14fc5cda535c0dba2114563e668d',
    '456fd2781d4b848cf167c38eb6c9a15f',
    '2fdcdd2de5ac631c1d2b4b15080f0838');
