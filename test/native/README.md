# Native speech regression

Configure this directory with CMake/VS2022 x64 into a temporary build directory,
then build Release. Generate five WAV files with the bundled espeak-ng.exe using
`--path=<speech directory> -v <voice> -b 1 --stdin -w <wave path>`;
voices: cmn, id, vi, th, en-us. Pass all five paths to cashier_speech_test.exe.

The test exercises the production PlayWave implementation and Windows SAPI,
captures rendered audio in memory (without depending on speaker volume), checks
non-silent output and queued playback, rejects malformed audio, tests streaming
WAV lengths and stop. Flutter tests separately exercise language choice,
synthesis, fallback, call ordering and cancellation. No business data is used.

Each rendered PCM segment is compared byte-for-byte with that request's source
samples, and all five outputs must differ. The five inputs may be five languages
or five distinct service requests in one language. This detects repeated cached
clips or generic sounds even if all calls report successful playback.
