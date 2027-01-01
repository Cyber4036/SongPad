#include "songpad_lame_bridge.h"

#include <stdlib.h>

#if defined(SONGPAD_HAS_LAME) || __has_include("lame.h")
#include "lame.h"

struct songpad_lame_encoder {
    lame_global_flags* gf;
    int32_t channels;
};

int songpad_lame_is_available(void) {
    return 1;
}

songpad_lame_encoder_t* songpad_lame_create(int32_t sample_rate, int32_t channels, int32_t kbps) {
    if (sample_rate <= 0 || (channels != 1 && channels != 2) || kbps <= 0) {
        return NULL;
    }
    lame_global_flags* gf = lame_init();
    if (gf == NULL) {
        return NULL;
    }
    lame_set_in_samplerate(gf, sample_rate);
    lame_set_out_samplerate(gf, sample_rate);
    lame_set_num_channels(gf, channels);
    lame_set_mode(gf, channels == 1 ? MONO : JOINT_STEREO);
    lame_set_brate(gf, kbps);
    lame_set_quality(gf, 2);
    if (lame_init_params(gf) < 0) {
        lame_close(gf);
        return NULL;
    }
    songpad_lame_encoder_t* encoder = (songpad_lame_encoder_t*)malloc(sizeof(songpad_lame_encoder_t));
    if (encoder == NULL) {
        lame_close(gf);
        return NULL;
    }
    encoder->gf = gf;
    encoder->channels = channels;
    return encoder;
}

int32_t songpad_lame_encode(
    songpad_lame_encoder_t* encoder,
    const int16_t* pcm,
    int32_t samples,
    uint8_t* out,
    int32_t out_capacity
) {
    if (encoder == NULL || encoder->gf == NULL || pcm == NULL || out == NULL || samples < 0 || out_capacity <= 0) {
        return -1;
    }
    if (samples == 0) {
        return 0;
    }
    if (encoder->channels == 1) {
        const short* mono = (const short*)pcm;
        return (int32_t)lame_encode_buffer(encoder->gf, mono, mono, samples, (unsigned char*)out, out_capacity);
    }
    return (int32_t)lame_encode_buffer_interleaved(encoder->gf, (short*)pcm, samples, (unsigned char*)out, out_capacity);
}

int32_t songpad_lame_flush(
    songpad_lame_encoder_t* encoder,
    uint8_t* out,
    int32_t out_capacity
) {
    if (encoder == NULL || encoder->gf == NULL || out == NULL || out_capacity <= 0) {
        return -1;
    }
    return (int32_t)lame_encode_flush(encoder->gf, (unsigned char*)out, out_capacity);
}

void songpad_lame_destroy(songpad_lame_encoder_t* encoder) {
    if (encoder == NULL) {
        return;
    }
    if (encoder->gf != NULL) {
        lame_close(encoder->gf);
        encoder->gf = NULL;
    }
    free(encoder);
}

#else

int songpad_lame_is_available(void) {
    return 0;
}

songpad_lame_encoder_t* songpad_lame_create(int32_t sample_rate, int32_t channels, int32_t kbps) {
    (void)sample_rate;
    (void)channels;
    (void)kbps;
    return NULL;
}

int32_t songpad_lame_encode(
    songpad_lame_encoder_t* encoder,
    const int16_t* pcm,
    int32_t samples,
    uint8_t* out,
    int32_t out_capacity
) {
    (void)encoder;
    (void)pcm;
    (void)samples;
    (void)out;
    (void)out_capacity;
    return -1;
}

int32_t songpad_lame_flush(
    songpad_lame_encoder_t* encoder,
    uint8_t* out,
    int32_t out_capacity
) {
    (void)encoder;
    (void)out;
    (void)out_capacity;
    return -1;
}

void songpad_lame_destroy(songpad_lame_encoder_t* encoder) {
    (void)encoder;
}

#endif
