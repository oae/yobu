// The models, inside the program. Pages nobody reads stay on disk.
#include <stddef.h>

static const char det_p[] = {
#embed "models/det.param"
    , 0};
static const char rec_p[] = {
#embed "models/rec.param"
    , 0};
static const char yolox_p[] = {
#embed "models/yolox.param"
    , 0};
static const _Alignas(64) unsigned char det_b[] = {
#embed "models/det.bin"
};
static const _Alignas(64) unsigned char rec_b[] = {
#embed "models/rec.bin"
};
static const _Alignas(64) unsigned char yolox_b[] = {
#embed "models/yolox.bin"
};
static const _Alignas(64) unsigned char magika_b[] = {
#embed "models/magika.bin"
};
static const char latin_t[] = {
#embed "models/latin.txt"
};

// 0 to 5: the parameters and weights of det, rec and yolox; 6: Magika's weights; 7: the OCR alphabet.
const void *lens_model(int i, size_t *len) {
    static const struct { const void *at; size_t len; } all[] = {
        {det_p, sizeof det_p}, {det_b, sizeof det_b}, {rec_p, sizeof rec_p}, {rec_b, sizeof rec_b},
        {yolox_p, sizeof yolox_p}, {yolox_b, sizeof yolox_b}, {magika_b, sizeof magika_b}, {latin_t, sizeof latin_t},
    };
    *len = all[i].len;
    return all[i].at;
}
