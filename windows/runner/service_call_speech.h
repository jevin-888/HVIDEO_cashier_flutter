#ifndef RUNNER_SERVICE_CALL_SPEECH_H_
#define RUNNER_SERVICE_CALL_SPEECH_H_

#include <sapi.h>
#include <wrl/client.h>
#include <string>
#include <vector>
#include <cstdint>

// Owned by the UI COM apartment; SAPI plays its FIFO asynchronously.
class ServiceCallSpeech {
 public:
  ServiceCallSpeech() = default;
  explicit ServiceCallSpeech(Microsoft::WRL::ComPtr<ISpVoice> voice)
      : voice_(voice) {}
  HRESULT Speak(const std::string& text, const std::string& language);
  HRESULT PlayWave(const std::vector<uint8_t>& wave);
  void Stop();

 private:
  Microsoft::WRL::ComPtr<ISpVoice> voice_;
  std::string language_;
};

#endif
