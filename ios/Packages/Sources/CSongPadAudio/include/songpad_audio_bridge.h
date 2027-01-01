#ifndef SONGPAD_AUDIO_BRIDGE_H
#define SONGPAD_AUDIO_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct songpad_piano_engine songpad_piano_engine_t;
typedef struct songpad_ring_buffer songpad_ring_buffer_t;

/* PianoEngine C bridge */
songpad_piano_engine_t* _Nullable songpad_piano_create(int32_t sample_rate);
void songpad_piano_destroy(songpad_piano_engine_t* _Nullable engine);
void songpad_piano_load_region(
    songpad_piano_engine_t* _Nullable engine,
    int32_t lokey,
    int32_t hikey,
    int32_t root_note,
    bool looped,
    int64_t loop_start_frame,
    int64_t loop_end_frame,
    const int16_t* _Nullable pcm,
    int32_t pcm_frames
);
bool songpad_piano_has_regions(const songpad_piano_engine_t* _Nullable engine);
void songpad_piano_note_on(songpad_piano_engine_t* _Nullable engine, int32_t note, int32_t velocity);
void songpad_piano_note_off(songpad_piano_engine_t* _Nullable engine, int32_t note);
void songpad_piano_all_notes_off(songpad_piano_engine_t* _Nullable engine);
void songpad_piano_render(songpad_piano_engine_t* _Nullable engine, int16_t* _Nullable out, int32_t num_frames);
int32_t songpad_piano_active_voice_count(const songpad_piano_engine_t* _Nullable engine);

/* RingBuffer C bridge */
songpad_ring_buffer_t* _Nullable songpad_ring_create(uint32_t capacity_samples);
void songpad_ring_destroy(songpad_ring_buffer_t* _Nullable ring);
uint32_t songpad_ring_capacity(const songpad_ring_buffer_t* _Nullable ring);
uint32_t songpad_ring_write(songpad_ring_buffer_t* _Nullable ring, const int16_t* _Nullable src, uint32_t count);
uint32_t songpad_ring_read(songpad_ring_buffer_t* _Nullable ring, int16_t* _Nullable dst, uint32_t max_count);
uint32_t songpad_ring_available(const songpad_ring_buffer_t* _Nullable ring);
uint64_t songpad_ring_overruns(const songpad_ring_buffer_t* _Nullable ring);
void songpad_ring_clear(songpad_ring_buffer_t* _Nullable ring);

/* SamplerTap C bridge (process-wide singleton) */
void songpad_sampler_tap_set_enabled(bool enabled, bool replace_mic);
bool songpad_sampler_tap_is_enabled(void);
void songpad_sampler_tap_write(const int16_t* _Nullable src, uint32_t count);
void songpad_sampler_tap_copy_and_mix(const int16_t* _Nullable src, int16_t* _Nullable dst, uint32_t count);
void songpad_sampler_tap_mix_into(int16_t* _Nullable dst, uint32_t count);

#ifdef __cplusplus
}
#endif

#endif /* SONGPAD_AUDIO_BRIDGE_H */
