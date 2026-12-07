/// Named step scripts for the playback probe (`PROBE_STEPS`).
///
/// Offsets are absolute seconds, so a scenario can't be chained after another:
/// each one assumes the playhead is where a fresh session leaves it, near the
/// end of the probe's steady period (15 s by default), with libmdk's default
/// read-ahead of a few minutes in hand. `tool/bench.dart` runs several
/// scenarios as separate sessions.
typedef BenchScenario = ({String steps, int minDurationS, String about});

const benchScenarios = <String, BenchScenario>{
  'fwd-buffered': (
    steps: 'seek:60,wait:10,seek:90,wait:10',
    minDurationS: 150,
    about: 'forward seeks into read-ahead that is already buffered',
  ),
  'fwd-far': (
    steps: 'seek:600,wait:10',
    minDurationS: 660,
    about: 'a forward seek far past anything buffered',
  ),
  'back-short': (
    steps: 'wait:20,seek:15,wait:8',
    minDurationS: 60,
    about: 'a backward seek of ~20 s after continuous playback',
  ),
  'back-long': (
    steps: 'seek:120,wait:10,seek:20,wait:5',
    minDurationS: 180,
    about: 'a backward seek of ~100 s, outside any history',
  ),
  'scrub': (
    steps: 'seek:60,seek:80,seek:40,seek:100,seek:50,wait:10',
    minDurationS: 150,
    about: 'a quick run of seeks in both directions',
  ),
};

/// What `bench run` measures when no scenario is named.
const defaultBenchScenarios = [
  'fwd-buffered',
  'fwd-far',
  'back-short',
  'back-long',
];
