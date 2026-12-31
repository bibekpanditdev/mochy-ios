// iOS stub for dynamic native (.so) plugins: iOS prohibits dlopen of third-party shared libraries.
// All 13 built-in C++ effects and sandboxed JamesDSP EEL2 LiveProg scripts remain fully enabled.
#include "native_plugin.h"

namespace fx {

std::vector<NativeType> loadNativeLibrary(const std::string&, std::string* error) {
    if (error) *error = "Native .so audio plugins are not supported on iOS.";
    return {};
}

const NativeType* findNative(const std::string&) {
    return nullptr;
}

std::unique_ptr<NativePlugin> NativePlugin::create(const NativeType&, double, int, int) {
    return nullptr;
}

NativePlugin::~NativePlugin() = default;
void NativePlugin::prepare(double, int) {}
void NativePlugin::reset() {}
void NativePlugin::update(const float*) {}
void NativePlugin::process(float*, float*, int) {}
int NativePlugin::latency() const { return 0; }
void NativePlugin::readMeters(float*) const {}
void NativePlugin::processAll(float**, int, int) {}
void NativePlugin::bitstream(const uint8_t*, int, int64_t) {}

}  // namespace fx
