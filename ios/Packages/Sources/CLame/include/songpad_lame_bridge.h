#ifndef SONGPAD_LAME_BRIDGE_H
#define SONGPAD_LAME_BRIDGE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct songpad_lame_encoder songpad_lame_encoder_t;

int songpad_lame_is_available(void);
songpad_lame_encoder_t* _Nullable songpad_lame_create(int32_t sample_rate, int32_t channels, int32_t kbps);
int32_t songpad_lame_encode(
    songpad_lame_encoder_t* _Nullable encoder,
    const int16_t* _Nullable pcm,
    int32_t samples,
    uint8_t* _Nullable out,
    int32_t out_capacity
);
int32_t songpad_lame_flush(
    songpad_lame_encoder_t* _Nullable encoder,
    uint8_t* _Nullable out,
    int32_t out_capacity
);
void songpad_lame_destroy(songpad_lame_encoder_t* _Nullable encoder);

#ifdef __cplusplus
}
#endif

#endif /* SONGPAD_LAME_BRIDGE_H */
