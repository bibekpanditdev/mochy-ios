#include "MochyAudioBridge.h"
#include "fx/engine.h"
#include "fx/liveprog.h"
#include "fx/model.h"
#include "fx/tail.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace {

inline int16_t floatToPcm16(float x) {
    if (!std::isfinite(x)) return 0;
    float clamped = std::max(-1.0f, std::min(1.0f, x));
    int v = static_cast<int>(std::lrintf(clamped * 32767.0f));
    return static_cast<int16_t>(std::max(-32768, std::min(32767, v)));
}

char* dupString(const std::string& s) {
    char* out = static_cast<char*>(std::malloc(s.size() + 1));
    if (out != nullptr) {
        std::memcpy(out, s.data(), s.size());
        out[s.size()] = '\0';
    }
    return out;
}

void appendJson(std::string& out, const std::string& s) {
    out += '"';
    for (unsigned char c : s) {
        if (c == '"' || c == '\\') {
            out += '\\';
            out += static_cast<char>(c);
        } else if (c < 0x20) {
            out += ' ';
        } else {
            out += static_cast<char>(c);
        }
    }
    out += '"';
}

void appendNumber(std::string& out, float v) {
    char buffer[32];
    std::snprintf(buffer, sizeof(buffer), "%.6g", static_cast<double>(v));
    out += buffer;
}

void appendInfo(std::string& out, const std::string& key, const fx::PluginInfo& info) {
    out += "{\"key\":";
    appendJson(out, key);
    out += ",\"id\":";
    appendJson(out, info.id);
    out += ",\"name\":";
    appendJson(out, info.name);
    out += ",\"category\":";
    appendJson(out, info.category);
    out += ",\"description\":";
    appendJson(out, info.description);
    out += ",\"showsTail\":";
    out += info.showsTail ? "true" : "false";
    out += ",\"stereoOnly\":";
    out += info.stereoOnly ? "true" : "false";
    out += ",\"params\":[";
    for (size_t i = 0; i < info.params.size(); ++i) {
        const fx::ParamInfo& p = info.params[i];
        if (i) out += ',';
        out += "{\"id\":";
        appendJson(out, p.id);
        out += ",\"name\":";
        appendJson(out, p.name);
        out += ",\"unit\":";
        appendJson(out, p.unit);
        out += ",\"min\":";
        appendNumber(out, p.min);
        out += ",\"max\":";
        appendNumber(out, p.max);
        out += ",\"def\":";
        appendNumber(out, p.def);
        out += ",\"scale\":";
        out += std::to_string(static_cast<int>(p.scale));
        out += ",\"choices\":";
        appendJson(out, p.choices);
        out += '}';
    }
    out += "],\"meters\":[";
    for (size_t i = 0; i < info.meters.size(); ++i) {
        const fx::MeterInfo& m = info.meters[i];
        if (i) out += ',';
        out += "{\"id\":";
        appendJson(out, m.id);
        out += ",\"name\":";
        appendJson(out, m.name);
        out += ",\"unit\":";
        appendJson(out, m.unit);
        out += ",\"min\":";
        appendNumber(out, m.min);
        out += ",\"max\":";
        appendNumber(out, m.max);
        out += '}';
    }
    out += "],\"presets\":[";
    for (size_t i = 0; i < info.presets.size(); ++i) {
        if (i) out += ',';
        out += "{\"name\":";
        appendJson(out, info.presets[i].name);
        out += ",\"values\":[";
        for (size_t v = 0; v < info.presets[i].values.size(); ++v) {
            if (v) out += ',';
            appendNumber(out, info.presets[i].values[v]);
        }
        out += "]}";
    }
    out += "]}";
}

}  // namespace

extern "C" {

void* mochy_fx_create(int rate, int channels) {
    if (rate <= 0 || channels < 1 || channels > 12) return nullptr;
    return new fx::Engine(rate, channels);
}

void mochy_fx_destroy(void* handle) {
    delete static_cast<fx::Engine*>(handle);
}

bool mochy_fx_process_float(void* handle, float* left, float* right, int frames, int step) {
    auto* engine = static_cast<fx::Engine*>(handle);
    if (engine == nullptr || left == nullptr || right == nullptr || frames <= 0 || step < 1) return false;

    constexpr int kChunk = 512;
    int16_t inBuf[kChunk * 2];
    int16_t outBuf[kChunk * 2];
    bool modified = false;

    int offset = 0;
    while (offset < frames) {
        const int n = std::min(kChunk, frames - offset);
        for (int i = 0; i < n; ++i) {
            const int idx = (offset + i) * step;
            inBuf[i * 2] = floatToPcm16(left[idx]);
            inBuf[i * 2 + 1] = floatToPcm16(right[idx]);
        }
        if (engine->process(inBuf, outBuf, n)) {
            modified = true;
            constexpr float inv = 1.0f / 32768.0f;
            for (int i = 0; i < n; ++i) {
                const int idx = (offset + i) * step;
                left[idx] = static_cast<float>(outBuf[i * 2]) * inv;
                right[idx] = static_cast<float>(outBuf[i * 2 + 1]) * inv;
            }
        }
        offset += n;
    }
    return modified;
}

void mochy_fx_reset(void* handle) {
    if (auto* engine = static_cast<fx::Engine*>(handle)) engine->reset();
}

void mochy_fx_begin(void) {
    fx::Model::get().begin();
}

void mochy_fx_bus(int id, bool song_in, int focus, uint32_t sends, bool master) {
    fx::Model::get().addBus(id, song_in, focus, sends, master);
}

void mochy_fx_slot(int bus, uint64_t uid, const char* type, const char* source,
                   const char* const* vars, int var_count, uint32_t revision,
                   const float* values, int value_count) {
    std::vector<std::string> varList;
    if (vars != nullptr && var_count > 0) {
        varList.reserve(static_cast<size_t>(var_count));
        for (int i = 0; i < var_count; ++i) {
            varList.emplace_back(vars[i] ? vars[i] : "");
        }
    }
    fx::Model::get().addSlot(bus, uid, type ? type : "", source ? source : "",
                             varList, revision, values, value_count);
}

void mochy_fx_commit(bool enabled) {
    fx::Model::get().commit(enabled);
}

void mochy_fx_bus_control(int id, float gain_db, float pan, bool mute, bool solo) {
    if (id < 0 || id > fx::Master) return;
    fx::BusControl& c = fx::Model::get().bus[id];
    c.gainDb.store(gain_db, std::memory_order_relaxed);
    c.pan.store(pan, std::memory_order_relaxed);
    c.mute.store(mute, std::memory_order_relaxed);
    c.solo.store(solo, std::memory_order_relaxed);
}

void mochy_fx_send_level(int from_bus, int to_bus, float level) {
    if (from_bus < 0 || from_bus >= fx::MaxBuses || to_bus < 0 || to_bus > fx::Master) return;
    float clamped = level < 0.0f ? 0.0f : (level > 1.0f ? 1.0f : level);
    fx::Model::get().send[from_bus][to_bus].store(clamped, std::memory_order_relaxed);
}

void mochy_fx_params(uint64_t uid, const float* values, int count) {
    if (values == nullptr || count <= 0) return;
    if (auto control = fx::Model::get().control(uid)) {
        control->set(values, count);
    }
}

void mochy_fx_bypass(uint64_t uid, bool bypassed) {
    if (auto control = fx::Model::get().control(uid)) {
        control->bypass.store(bypassed, std::memory_order_relaxed);
    }
}

void mochy_fx_metering(bool on) {
    fx::Model::get().metering.store(on, std::memory_order_relaxed);
}

void mochy_fx_peaks(float* out_peaks, int count) {
    if (out_peaks == nullptr || count <= 0) return;
    fx::Model::get().readPeaks(out_peaks, count);
}

void mochy_fx_loudness(float* out_five) {
    if (out_five == nullptr) return;
    fx::Model::get().readLoudness(out_five);
}

void mochy_fx_reset_loudness(void) {
    fx::Model::get().resetLoudness();
}

bool mochy_fx_slot_readings(uint64_t uid, float* out_values, int count) {
    if (out_values == nullptr || count < 1) return false;
    auto control = fx::Model::get().control(uid);
    if (!control) return false;
    out_values[0] = control->peak.exchange(0.0f, std::memory_order_relaxed);
    const int n = std::min(count - 1, fx::MaxMeters);
    for (int i = 0; i < n; ++i) {
        out_values[1 + i] = control->meters[i].load(std::memory_order_relaxed);
    }
    return true;
}

void mochy_fx_resume_slot(uint64_t uid) {
    auto control = fx::Model::get().control(uid);
    if (!control || !control->report) return;
    std::lock_guard<std::mutex> guard(control->report->lock);
    control->report->problem.clear();
    control->report->paused.store(false, std::memory_order_relaxed);
}

char* mochy_fx_builtins_json(void) {
    std::string out = "[";
    bool first = true;
    for (const fx::PluginType& type : fx::builtinTypes()) {
        if (!first) out += ',';
        first = false;
        appendInfo(out, type.info.id, type.info);
    }
    out += ']';
    return dupString(out);
}

char* mochy_fx_check_script(const char* source) {
    return dupString(fx::checkScript(source ? source : ""));
}

char* mochy_fx_slot_problem(uint64_t uid) {
    auto control = fx::Model::get().control(uid);
    if (!control) return nullptr;
    const std::string problem = control->takeProblem();
    return problem.empty() ? nullptr : dupString(problem);
}

char* mochy_fx_slot_console(uint64_t uid) {
    auto control = fx::Model::get().control(uid);
    if (!control || !control->report) return dupString("");
    return dupString(control->report->takeConsole());
}

void mochy_fx_free_string(char* str) {
    std::free(str);
}

}  // extern "C"
