#include "songpad_audio_bridge.h"

#include <algorithm>
#include <new>

#include "piano_engine.h"
#include "ring_buffer.h"
#include "sampler_tap.h"

struct songpad_piano_engine {
    songpad::PianoEngine impl;

    explicit songpad_piano_engine(int32_t sample_rate) : impl(sample_rate) {}
};

struct songpad_ring_buffer {
    songpad::RingBuffer impl;

    explicit songpad_ring_buffer(uint32_t capacity_samples) : impl(capacity_samples) {}
};

extern "C" {

songpad_piano_engine_t* songpad_piano_create(int32_t sample_rate) {
    return new (std::nothrow) songpad_piano_engine(sample_rate);
}

void songpad_piano_destroy(songpad_piano_engine_t* engine) {
    delete engine;
}

void songpad_piano_load_region(
    songpad_piano_engine_t* engine,
    int32_t lokey,
    int32_t hikey,
    int32_t root_note,
    bool looped,
    int64_t loop_start_frame,
    int64_t loop_end_frame,
    const int16_t* pcm,
    int32_t pcm_frames
) {
    if (engine == nullptr || pcm == nullptr || pcm_frames <= 0) {
        return;
    }
    songpad::PianoRegion region;
    region.lokey = lokey;
    region.hikey = hikey;
    region.rootNote = root_note;
    region.looped = looped;
    region.loopStartFrame = loop_start_frame;
    region.loopEndFrame = loop_end_frame;
    region.pcm.assign(pcm, pcm + pcm_frames);
    engine->impl.loadRegion(std::move(region));
}

bool songpad_piano_has_regions(const songpad_piano_engine_t* engine) {
    return engine != nullptr && engine->impl.hasRegions();
}

void songpad_piano_note_on(songpad_piano_engine_t* engine, int32_t note, int32_t velocity) {
    if (engine == nullptr || note < 0 || note > 127) return;
    int32_t clamped_velocity = std::clamp(velocity, 0, 127);
    engine->impl.noteOn(note, clamped_velocity);
}

void songpad_piano_note_off(songpad_piano_engine_t* engine, int32_t note) {
    if (engine == nullptr || note < 0 || note > 127) return;
    engine->impl.noteOff(note);
}

void songpad_piano_all_notes_off(songpad_piano_engine_t* engine) {
    if (engine == nullptr) return;
    engine->impl.allNotesOff();
}

void songpad_piano_render(songpad_piano_engine_t* engine, int16_t* out, int32_t num_frames) {
    if (out == nullptr || num_frames <= 0) return;
    if (engine == nullptr) {
        std::fill_n(out, num_frames, static_cast<int16_t>(0));
        return;
    }
    engine->impl.render(out, num_frames);
}

int32_t songpad_piano_active_voice_count(const songpad_piano_engine_t* engine) {
    return engine != nullptr ? engine->impl.activeVoiceCount() : 0;
}

songpad_ring_buffer_t* songpad_ring_create(uint32_t capacity_samples) {
    if (capacity_samples == 0) {
        capacity_samples = 1;
    }
    return new (std::nothrow) songpad_ring_buffer(capacity_samples);
}

void songpad_ring_destroy(songpad_ring_buffer_t* ring) {
    delete ring;
}

uint32_t songpad_ring_capacity(const songpad_ring_buffer_t* ring) {
    return ring != nullptr ? ring->impl.capacity() : 0;
}

uint32_t songpad_ring_write(songpad_ring_buffer_t* ring, const int16_t* src, uint32_t count) {
    if (ring == nullptr || src == nullptr || count == 0) return 0;
    return ring->impl.write(src, count);
}

uint32_t songpad_ring_read(songpad_ring_buffer_t* ring, int16_t* dst, uint32_t max_count) {
    if (ring == nullptr || dst == nullptr || max_count == 0) return 0;
    return ring->impl.read(dst, max_count);
}

uint32_t songpad_ring_available(const songpad_ring_buffer_t* ring) {
    return ring != nullptr ? ring->impl.available() : 0;
}

uint64_t songpad_ring_overruns(const songpad_ring_buffer_t* ring) {
    return ring != nullptr ? ring->impl.overruns() : 0;
}

void songpad_ring_clear(songpad_ring_buffer_t* ring) {
    if (ring != nullptr) ring->impl.clear();
}

void songpad_sampler_tap_set_enabled(bool enabled, bool replace_mic) {
    songpad::SamplerTap::instance().setEnabled(enabled, replace_mic);
}

bool songpad_sampler_tap_is_enabled(void) {
    return songpad::SamplerTap::instance().enabled();
}

void songpad_sampler_tap_write(const int16_t* src, uint32_t count) {
    if (src == nullptr || count == 0) return;
    songpad::SamplerTap::instance().write(src, count);
}

void songpad_sampler_tap_copy_and_mix(const int16_t* src, int16_t* dst, uint32_t count) {
    if (dst == nullptr || count == 0) return;
    songpad::SamplerTap::instance().copyAndMix(src, dst, count);
}

void songpad_sampler_tap_mix_into(int16_t* dst, uint32_t count) {
    if (dst == nullptr || count == 0) return;
    songpad::SamplerTap::instance().mixInto(dst, count);
}

}  // extern "C"
