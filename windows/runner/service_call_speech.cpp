#include "service_call_speech.h"

#include <sperror.h>
#include <shlwapi.h>
#include <algorithm>
#include <cstring>

HRESULT ServiceCallSpeech::PlayWave(const std::vector<uint8_t>& wave) {
  if (wave.size() < 44 || wave.size() > 20 * 1024 * 1024 ||
      memcmp(wave.data(), "RIFF", 4) || memcmp(wave.data() + 8, "WAVE", 4)) {
    return E_INVALIDARG;
  }
  WAVEFORMATEX format = {};
  const uint8_t* pcm = nullptr;
  size_t pcm_size = 0;
  for (size_t offset = 12; offset + 8 <= wave.size();) {
    uint32_t length = 0;
    memcpy(&length, wave.data() + offset + 4, sizeof(length));
    const size_t available = wave.size() - offset - 8;
    if (!memcmp(wave.data() + offset, "fmt ", 4)) {
      if (length < 16 || length > available) return E_INVALIDARG;
      memcpy(&format, wave.data() + offset + 8, 16);
    } else if (!memcmp(wave.data() + offset, "data", 4)) {
      // eSpeak --stdout cannot seek and uses this documented placeholder size.
      if (length > available && length != 0x7ffff000) return E_INVALIDARG;
      pcm = wave.data() + offset + 8;
      pcm_size = std::min(static_cast<size_t>(length), available);
      break;
    }
    if (length > available) return E_INVALIDARG;
    offset += 8 + static_cast<size_t>(length) + (length & 1);
  }
  if (!pcm || !pcm_size || format.wFormatTag != WAVE_FORMAT_PCM ||
      format.nChannels != 1 || format.wBitsPerSample != 16 ||
      format.nBlockAlign != 2 || format.nSamplesPerSec < 8000 ||
      format.nSamplesPerSec > 48000 ||
      format.nAvgBytesPerSec != format.nSamplesPerSec * 2 || pcm_size % 2) {
    return E_INVALIDARG;
  }
  Microsoft::WRL::ComPtr<IStream> memory;
  memory.Attach(SHCreateMemStream(pcm, static_cast<UINT>(pcm_size)));
  if (!memory) return E_OUTOFMEMORY;
  Microsoft::WRL::ComPtr<ISpStream> stream;
  HRESULT hr = CoCreateInstance(CLSID_SpStream, nullptr, CLSCTX_INPROC_SERVER,
                               IID_PPV_ARGS(stream.GetAddressOf()));
  if (FAILED(hr)) return hr;
  hr = stream->SetBaseStream(memory.Get(), SPDFID_WaveFormatEx, &format);
  if (FAILED(hr)) return hr;
  if (!voice_) {
    hr = CoCreateInstance(CLSID_SpVoice, nullptr, CLSCTX_INPROC_SERVER,
                          IID_PPV_ARGS(voice_.GetAddressOf()));
    if (FAILED(hr)) return hr;
  }
  // SAPI retains the stream until playback finishes, using its existing FIFO.
  return voice_->SpeakStream(stream.Get(), SPF_ASYNC, nullptr);
}

HRESULT ServiceCallSpeech::Speak(const std::string& text,
                               const std::string& language) {
  if (text.empty() || text.size() > 4096) return E_INVALIDARG;
  const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
      text.data(), static_cast<int>(text.size()), nullptr, 0);
  if (!size) return E_INVALIDARG;
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(),
      static_cast<int>(text.size()), wide.data(), size);
  if (!voice_) {
    const HRESULT hr = CoCreateInstance(CLSID_SpVoice, nullptr, CLSCTX_INPROC_SERVER,
                                       IID_PPV_ARGS(voice_.GetAddressOf()));
    if (FAILED(hr)) return hr;
  }
  if (language_ != language) {
    const wchar_t* attributes = language == "zh" ? L"Language=804"
        : language == "id" ? L"Language=421"
        : language == "vi" ? L"Language=42a"
        : language == "th" ? L"Language=41e" : L"Language=409";
    Microsoft::WRL::ComPtr<ISpObjectToken> token;
    Microsoft::WRL::ComPtr<ISpObjectTokenCategory> category;
    HRESULT hr = CoCreateInstance(CLSID_SpObjectTokenCategory, nullptr,
        CLSCTX_INPROC_SERVER, IID_PPV_ARGS(category.GetAddressOf()));
    if (FAILED(hr)) return hr;
    hr = category->SetId(SPCAT_VOICES, FALSE);
    if (FAILED(hr)) return hr;
    Microsoft::WRL::ComPtr<IEnumSpObjectTokens> tokens;
    hr = category->EnumTokens(attributes, nullptr, tokens.GetAddressOf());
    if (FAILED(hr)) return hr;
    hr = tokens->Next(1, token.GetAddressOf(), nullptr);
    if (FAILED(hr)) return hr;
    if (!token) return SPERR_NOT_FOUND;
    hr = voice_->SetVoice(token.Get());
    if (FAILED(hr)) return hr;
    language_ = language;
  }
  // Treat customer text literally, never as SAPI XML. Do not purge other calls.
  return voice_->Speak(wide.c_str(), SPF_ASYNC | SPF_IS_NOT_XML, nullptr);
}

void ServiceCallSpeech::Stop() {
  if (voice_) {
    voice_->Speak(nullptr, SPF_ASYNC | SPF_PURGEBEFORESPEAK, nullptr);
    voice_.Reset();
  }
  language_.clear();
}
