#include "MochyAudioBridge.h"
#include "stage/engine.h"

static_assert(MOCHY_STAGE_PARAM_COUNT == stage::ParamCount, "MOCHY_STAGE_PARAM_COUNT must match stage::ParamCount");

#include <algorithm>
#include <cmath>
#include <cstdint>

namespace {

inline int16_t floatToPcm16(float x) {
    if (!std::isfinite(x)) return 0;
    float clamped = std::max(-1.0f, std::min(1.0f, x));
    int v = static_cast<int>(std::lrintf(clamped * 32767.0f));
    return static_cast<int16_t>(std::max(-32768, std::min(32767, v)));
}

}  // namespace

extern "C" {

bool mochy_stage_load_hrtf(const uint8_t* data, size_t size) {
    if (data == nullptr || size == 0) return false;
    return stage::loadHrtf(data, size);
}

void* mochy_stage_create(int sample_rate, int channels) {
    if (sample_rate <= 0 || channels < 2 || channels > 8) return nullptr;
    return new stage::Engine(sample_rate, channels);
}

void mochy_stage_destroy(void* handle) {
    delete static_cast<stage::Engine*>(handle);
}

void mochy_stage_set_params(void* handle, const float* params, int count) {
    auto* engine = static_cast<stage::Engine*>(handle);
    if (engine == nullptr || params == nullptr || count != stage::ParamCount) return;
    engine->setParams(params, count);
}

bool mochy_stage_process_float(void* handle, float* left, float* right, int frames, int step) {
    auto* engine = static_cast<stage::Engine*>(handle);
    if (engine == nullptr || left == nullptr || right == nullptr || frames <= 0 || step < 1) return true;

    constexpr int kChunk = 512;
    int16_t inBuf[kChunk * 2];
    int16_t outBuf[kChunk * 2];
    bool allBypassed = true;

    int offset = 0;
    while (offset < frames) {
        const int n = std::min(kChunk, frames - offset);
        for (int i = 0; i < n; ++i) {
            const int idx = (offset + i) * step;
            inBuf[i * 2] = floatToPcm16(left[idx]);
            inBuf[i * 2 + 1] = floatToPcm16(right[idx]);
        }
        const bool bypassed = engine->process(inBuf, outBuf, n);
        if (!bypassed) {
            allBypassed = false;
            constexpr float inv = 1.0f / 32768.0f;
            for (int i = 0; i < n; ++i) {
                const int idx = (offset + i) * step;
                left[idx] = static_cast<float>(outBuf[i * 2]) * inv;
                right[idx] = static_cast<float>(outBuf[i * 2 + 1]) * inv;
            }
        }
        offset += n;
    }
    return allBypassed;
}

void mochy_stage_levels(void* handle, float* out_levels) {
    auto* engine = static_cast<stage::Engine*>(handle);
    if (engine == nullptr || out_levels == nullptr) return;
    engine->levels(out_levels);
}

void mochy_stage_clear(void* handle) {
    if (auto* engine = static_cast<stage::Engine*>(handle)) engine->clear();
}

}  // extern "C"
