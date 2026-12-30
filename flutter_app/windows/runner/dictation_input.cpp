// The core polls completed PCM blocks. No driver thread calls into Dart.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <mmsystem.h>
#include <array>
#include <cstring>
#include <memory>
#include <new>

namespace {
constexpr unsigned block = 16000;  // 500 ms, mono 16 kHz signed 16-bit
constexpr unsigned slots = 16;
struct Input {
  HWAVEIN device = nullptr;
  std::array<WAVEHDR, slots> headers{};
  char samples[slots][block];
  unsigned next = 0;
  bool stopped = false;

  bool release() {
    if (!device) return true;
    if (waveInReset(device) != MMSYSERR_NOERROR) {
      waveInStop(device);
      return false;
    }
    for (auto& h : headers) {
      if ((h.dwFlags & WHDR_PREPARED) &&
          waveInUnprepareHeader(device, &h, sizeof(h)) != MMSYSERR_NOERROR)
        return false;
    }
    return waveInClose(device) == MMSYSERR_NOERROR;
  }
};

WAVEFORMATEX format() {
  return {WAVE_FORMAT_PCM, 1, 16000, 32000, 2, 16, 0};
}
}  // namespace

#define API extern "C" __declspec(dllexport)
API int dictation_available() {
  auto fmt = format();
  return waveInOpen(nullptr, WAVE_MAPPER, &fmt, 0, 0, WAVE_FORMAT_QUERY) == MMSYSERR_NOERROR;
}

API void dictation_close(Input* input) {
  // Never free a header that a failed driver may still be using.
  if (input && input->release()) delete input;
}

API Input* dictation_start() {
  std::unique_ptr<Input, decltype(&dictation_close)> input(
      new (std::nothrow) Input(), dictation_close);
  if (!input) return nullptr;
  auto fmt = format();
  if (waveInOpen(&input->device, WAVE_MAPPER, &fmt, 0, 0, CALLBACK_NULL)
      != MMSYSERR_NOERROR) return nullptr;
  for (unsigned i = 0; i < slots; ++i) {
    auto& h = input->headers[i];
    h.lpData = input->samples[i];
    h.dwBufferLength = block;
    if (waveInPrepareHeader(input->device, &h, sizeof(h)) != MMSYSERR_NOERROR ||
        waveInAddBuffer(input->device, &h, sizeof(h)) != MMSYSERR_NOERROR)
      return nullptr;
  }
  if (waveInStart(input->device) != MMSYSERR_NOERROR) return nullptr;
  return input.release();
}

API int dictation_read(Input* input, char* out, unsigned capacity, int finish) {
  if (!input || input->stopped || !out || capacity < slots * block) return -1;
  if (finish) {
    if (waveInReset(input->device) != MMSYSERR_NOERROR) return -1;
    input->stopped = true;
  }
  unsigned count = 0;
  for (unsigned i = 0; i < slots; ++i) {
    auto& h = input->headers[input->next];
    if (!(h.dwFlags & WHDR_DONE)) break;
    if (h.dwBytesRecorded > block) return -1;
    std::memcpy(out + count, h.lpData, h.dwBytesRecorded);
    count += h.dwBytesRecorded;
    if (!finish && waveInAddBuffer(input->device, &h, sizeof(h)) != MMSYSERR_NOERROR)
      return -1;
    input->next = (input->next + 1) % slots;
  }
  // An exhausted queue means audio could have been lost. Refuse a partial transcript.
  return count == slots * block ? -1 : static_cast<int>(count);
}
