// The models, inside the program. Pages nobody reads stay on disk.
#include <stddef.h>
#include <string.h>

// From ncnn's c_api.h.
struct reader { void *ncnn; int (*scan)(struct reader *, const char *, void *); size_t (*read)(struct reader *, void *, size_t); };
struct reader *ncnn_datareader_create(void);
void ncnn_datareader_destroy(struct reader *);
int ncnn_net_load_model_datareader(void *net, struct reader *);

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

// 0 to 2: the parameters of det, rec and yolox; 3: the OCR alphabet.
const void *lens_text(int i, size_t *len) {
    static const struct { const void *at; size_t len; } all[] = {
        {det_p, sizeof det_p}, {rec_p, sizeof rec_p}, {yolox_p, sizeof yolox_p}, {latin_t, sizeof latin_t},
    };
    *len = all[i].len;
    return all[i].at;
}

// 256 weights and more are 16 bit steps, with their size before every 32 of them; fewer are plain f32.
struct part { float step; short v[32]; };
static const unsigned char *next;

static size_t give(struct reader *, void *to, size_t size) {
    size_t n = size / 4;
    float *out = to;
    if (n < 256) {
        memcpy(to, next, size);
        next += size;
    } else for (size_t i = 0; i < n; i += 32, next += sizeof(struct part)) {
        const struct part *p = (const void *)next;
        for (size_t k = 0; k < 32 && k < n - i; k++) out[i + k] = p->step * p->v[k];
    }
    return size;
}

// The weights of net 0 to 2, unpacked layer by layer into ncnn's own memory. One thread at a time.
int lens_load(void *net, int i) {
    struct reader *r = ncnn_datareader_create();
    r->read = give;
    next = i == 0 ? det_b : i == 1 ? rec_b : yolox_b;
    int failed = ncnn_net_load_model_datareader(net, r);
    ncnn_datareader_destroy(r);
    return failed;
}

void lens_magika(float *to, size_t n) {
    next = magika_b;
    give(0, to, n * 4);
}
