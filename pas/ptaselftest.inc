{ The expected .pta of each selftest sample (size and BLAKE3-128). They
  change only when the codec or the container does: take the new values from
  the failure lines of `pta selftest`. }
const
  SELFTEST_COUNT = 16;
  SELFTEST_NAMES: array[0..SELFTEST_COUNT - 1] of string = ('raw', 'dds-array', 'ktx1-cube', 'ktx2-array', 'bc7-modes', 'dds-noise',
    'dds-dxt1', 'dds-dxt3-cube', 'ktx1-bc3', 'raw-bc4', 'dds-bc5s',
    'dds-bc6h', 'raw-bc6hs', 'ktx1-etc2rgba', 'raw-etc2rgba1', 'pkm-eacrg11s');
  SELFTEST_PTA_SIZE: array[0..SELFTEST_COUNT - 1] of Integer = (221, 576, 941, 515, 940, 548, 699, 3564, 755, 525, 1381, 2330, 2058, 689, 562, 513);
  SELFTEST_HASH: array[0..SELFTEST_COUNT - 1] of string = ('e3c4fcaa161b5327d77d8c88bf295ca4',
    '8687e072eb71ece993f9bc8a9eb393a7',
    '2cd43aae99fd91d64c4a2440885167ca',
    '82bc14fc5cda535c0dba2114563e668d',
    '456fd2781d4b848cf167c38eb6c9a15f',
    '2fdcdd2de5ac631c1d2b4b15080f0838', '48e28922f7daba40e37735629710bcd3',
    'ed94fa556e03df8e66e495690e543c0f',
    '23a333eafe17ef982eb54d7948cfdd4f',
    '6b3cdcb559311b5d1148f3ea1f03e3c1',
    '457aa287bc01d083839b70ac3e8c92f7',
    'aef09b226009866f13c4b8e3c3d63f6c',
    'dd5a7586f5889bb6690e5cf92eb6ca37',
    '53cf1495f5d5f7617e6ae0ac5e2c6a8e',
    '222681b5bd2d19e7ab3eab3fc75f6603',
    '6ecc9dd026f4751628d7be1ad9e34057');
