#ifndef MOCHY_AUDIO_BRIDGE_H
#define MOCHY_AUDIO_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// ---- 3D Sims (stage) --------------------------------------------------------

#define MOCHY_STAGE_KIND_COUNT 6
#define MOCHY_STAGE_COPIES 4
#define MOCHY_STAGE_OBJ_STRIDE 5
#define MOCHY_STAGE_PARAM_OBJECTS 13
#define MOCHY_STAGE_PARAM_COUNT (MOCHY_STAGE_PARAM_OBJECTS + MOCHY_STAGE_KIND_COUNT * MOCHY_STAGE_COPIES * MOCHY_STAGE_OBJ_STRIDE)

bool mochy_stage_load_hrtf(const uint8_t* data, size_t size);
void* mochy_stage_create(int sample_rate, int channels);
void mochy_stage_destroy(void* handle);
void mochy_stage_set_params(void* handle, const float* params, int count);
/// Processes stereo float buffers in place (supports interleaved via step >= 2 or planar via step == 1).
/// Returns true if bypassed/transparent.
bool mochy_stage_process_float(void* handle, float* left, float* right, int frames, int step);
void mochy_stage_levels(void* handle, float* out_levels);
void mochy_stage_clear(void* handle);

// ---- Sound Mixer (fx + JamesDSP EEL2 LiveProg) ------------------------------

#define MOCHY_FX_MAX_BUSES 16
#define MOCHY_FX_MASTER 16
#define MOCHY_FX_MAX_METERS 8

void* mochy_fx_create(int rate, int channels);
void mochy_fx_destroy(void* handle);
/// Processes stereo float buffers in place. Returns true when the mixer modified audio.
bool mochy_fx_process_float(void* handle, float* left, float* right, int frames, int step);
void mochy_fx_reset(void* handle);

void mochy_fx_begin(void);
void mochy_fx_bus(int id, bool song_in, int focus, uint32_t sends, bool master);
void mochy_fx_slot(int bus, uint64_t uid, const char* type, const char* source,
                   const char* const* vars, int var_count, uint32_t revision,
                   const float* values, int value_count);
void mochy_fx_commit(bool enabled);

void mochy_fx_bus_control(int id, float gain_db, float pan, bool mute, bool solo);
void mochy_fx_send_level(int from_bus, int to_bus, float level);
void mochy_fx_params(uint64_t uid, const float* values, int count);
void mochy_fx_bypass(uint64_t uid, bool bypassed);
void mochy_fx_metering(bool on);

/// Reads [(MOCHY_FX_MAX_BUSES + 1) * 2 + 1] floats: L/R peaks per bus (master last) + clip flag.
void mochy_fx_peaks(float* out_peaks, int count);
/// Reads 5 floats: momentary, short-term, integrated, LRA, true peak.
void mochy_fx_loudness(float* out_five);
void mochy_fx_reset_loudness(void);
bool mochy_fx_slot_readings(uint64_t uid, float* out_values, int count);
void mochy_fx_resume_slot(uint64_t uid);

/// Allocates UTF-8 C strings that callers must free with mochy_fx_free_string.
char* mochy_fx_builtins_json(void);
char* mochy_fx_check_script(const char* source);
char* mochy_fx_slot_problem(uint64_t uid);
char* mochy_fx_slot_console(uint64_t uid);
void mochy_fx_free_string(char* str);

#ifdef __cplusplus
}
#endif

#endif
