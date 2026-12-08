# Bundled offline speech

eSpeak NG 1.52.0, unmodified upstream source:
https://github.com/espeak-ng/espeak-ng/releases/tag/1.52.0

This independent command-line program is invoked over stdin/stdout. It is not
linked into the cashier application. No installer or network service is used.
The complete corresponding source is included as espeak-ng-1.52.0-source.zip,
alongside COPYING (GPLv3) and the upstream component license notices.
The source archive SHA256 is B4517592E3CBC43703BB1C782702EAFB98097659E0B7E96E69C32EE32AE5003A.

Built on Windows with VS 2022 MSVC x64, static CRT:

    cmake -S espeak-ng-1.52.0 -B compiled -A x64 -DBUILD_SHARED_LIBS=OFF -DUSE_LIBSONIC=OFF -DUSE_LIBPCAUDIO=OFF -DUSE_MBROLA=OFF -DCMAKE_POLICY_DEFAULT_CMP0091=NEW -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded
    cmake --build compiled --config Release --target espeak-ng-bin data

Copy compiled/src/Release/espeak-ng.exe and compiled/espeak-ng-data here.
Upstream configure fetches Sonic source, but USE_LIBSONIC=OFF excludes it from
the binary. eSpeak's bundled ucd-tools and speechPlayer sources are in the
source archive. All generated language data is retained for internal language
fallbacks. Cashier selects cmn/id/vi/th/en-us, UTF-8 input, 165 words per minute.
Keep this complete folder when deploying the cashier.
