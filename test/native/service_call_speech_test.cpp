#include "../../windows/runner/service_call_speech.h"
#include <fstream>
#include <iostream>
#include <iterator>
#include <cstring>

int main(int argc, char** argv) {
  if (argc != 6 || FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) return 1;
  int result = 0;
  {
    Microsoft::WRL::ComPtr<ISpVoice> voice;
    Microsoft::WRL::ComPtr<IStream> memory;
    Microsoft::WRL::ComPtr<ISpStream> output;
    if (FAILED(CoCreateInstance(CLSID_SpVoice, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&voice))) ||
        FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &memory)) ||
        FAILED(CoCreateInstance(CLSID_SpStream, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&output)))) return 2;
    WAVEFORMATEX format = {WAVE_FORMAT_PCM, 1, 22050, 44100, 2, 16, 0};
    if (FAILED(output->SetBaseStream(memory.Get(), SPDFID_WaveFormatEx, &format)) ||
        FAILED(voice->SetOutput(output.Get(), TRUE))) return 3;
    ServiceCallSpeech speech(voice);
    if (speech.PlayWave({1, 2, 3}) != E_INVALIDARG) return 4;
    std::vector<std::vector<uint8_t>> actual_audio;
    for (int i = 1; i < argc; ++i) {
      std::ifstream file(argv[i], std::ios::binary);
      std::vector<uint8_t> wave((std::istreambuf_iterator<char>(file)), {});
      STATSTG before = {};
      if (FAILED(memory->Stat(&before, STATFLAG_NONAME))) return 12;
      const HRESULT hr = speech.PlayWave(wave);
      if (FAILED(hr)) { std::cerr << "PlayWave failed: " << std::hex << hr; return 5; }
      if (voice->WaitUntilDone(30000) != S_OK) return 13;
      STATSTG after = {};
      if (FAILED(memory->Stat(&after, STATFLAG_NONAME))) return 14;
      HGLOBAL block = nullptr;
      if (FAILED(GetHGlobalFromStream(memory.Get(), &block))) return 15;
      const auto* bytes = static_cast<const uint8_t*>(GlobalLock(block));
      if (!bytes) return 16;
      std::vector<uint8_t> rendered(bytes + before.cbSize.QuadPart, bytes + after.cbSize.QuadPart);
      GlobalUnlock(block);
      // Same 22050 Hz mono PCM: SAPI must play this request's samples, not a
      // cached clip, an error sound, or the preceding service's samples.
      if (wave.size() <= 44 || memcmp(wave.data() + 36, "data", 4) ||
          rendered.size() != wave.size() - 44 ||
          memcmp(rendered.data(), wave.data() + 44, rendered.size())) {
        std::cerr << "PCM mismatch for " << argv[i] << ": " << rendered.size()
                  << " output bytes vs " << wave.size() - 44 << " input bytes\n";
        return 17;
      }
      for (const auto& previous : actual_audio) if (rendered == previous) return 18;
      actual_audio.push_back(std::move(rendered));
      // Exercise the stdout placeholder used by the real Dart synthesis path.
      if (wave.size() >= 44 && wave[36] == 'd') {
        wave[40] = 0; wave[41] = 0xf0; wave[42] = 0xff; wave[43] = 0x7f;
        if (FAILED(speech.PlayWave(wave))) return 6;
      }
    }
    if (voice->WaitUntilDone(30000) != S_OK) return 7;
    STATSTG stat = {};
    if (FAILED(memory->Stat(&stat, STATFLAG_NONAME)) || stat.cbSize.QuadPart < 10000) return 8;
    HGLOBAL buffer = nullptr;
    if (FAILED(GetHGlobalFromStream(memory.Get(), &buffer))) return 9;
    const auto* samples = static_cast<const uint8_t*>(GlobalLock(buffer));
    size_t nonzero = 0;
    for (size_t i = 0; samples && i < stat.cbSize.QuadPart; ++i) if (samples[i]) ++nonzero;
    GlobalUnlock(buffer);
    if (nonzero < 1000) result = 10;
    speech.Stop();
    if (voice->WaitUntilDone(2000) != S_OK) result = 11;
    std::cout << "PASS: all five PCM outputs match their own inputs byte-for-byte, are distinct; streamed WAV queued and rendered to "
              << stat.cbSize.QuadPart << " PCM bytes; nonzero=" << nonzero
              << "; invalid audio rejected; stop completed.\n";
  }
  CoUninitialize();
  return result;
}
