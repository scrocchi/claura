#pragma once
#include <stdint.h>
#include <stdbool.h>

typedef struct ClauraDSP ClauraDSP;
typedef struct {
    double hz, volume, warmth, depth, motion, width, density, grains, pink, brown;
    double breath, period, evolution, attack, release, wet, bass, foundation, field, brightness;
    double ratios[10];
    // Seven strips, packed as level, colour, swell, pan, response, octave and voice.
    double strips[49], cueLevel;
    int cueVoice;
    uint64_t seed;
    uint32_t signature;
    int ratioCount, voices, scene;
    bool experimental, limiter;
} ClauraParams;

ClauraDSP *cl_create(double rate);
void cl_destroy(ClauraDSP *d);
bool cl_submit(ClauraDSP *d, const ClauraParams *p);
void cl_render(ClauraDSP *d, float *left, float *right, int frames);
