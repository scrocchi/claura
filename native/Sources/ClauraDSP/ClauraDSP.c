// Single producer (control actor), single consumer (Core Audio or offline renderer).
#include "ClauraDSP.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define TAU 6.2831853071795864769
#define TABLE 8192
#define RING 32
#define DELAY 32768
#define QUANTUM 64
_Static_assert(ATOMIC_INT_LOCK_FREE == 2, "Audio mailbox requires lock-free integers");

typedef struct { double phase, inc, amp, pan, ratio, age, duration, offset; } Tone;
typedef struct { double low, mid, high, brown, lp, hp; } Noise;
typedef struct {
    double phase, inc, ratio, age, length, amp, level, cycle, pan, registerGain[3], partials[5];
    double lp, hp, low[2], high[2], drop[2];
} Part;
typedef struct {
    bool active;
    int voice;
    double phase[3], inc[3], gain[3], time, level, hz;
} Cue;
typedef struct {
    Part parts[7];
    uint64_t rng, seed;
    double t, global, texture, motion, breath, breathRate, walk, nextWalk;
    double cutoff, lowCut, air, fundamental, bass, sub, am, variation;
    Tone voices[6], grain;
    double nextGrain, grainLength, grainMix, grainFilter;
    Noise noise[2];
    double pan, reflect;
} Scene;
struct ClauraDSP {
    double rate, step, seconds, sine[TABLE+1], grainTable[TABLE+1];
    _Atomic unsigned writeIndex, readIndex;
    ClauraParams queue[RING], target, current, old;
    Scene a, b;
    Cue cues[10];
    double cueGain;
    unsigned lastCue,nextCue;
    bool ready, transitioning;
    unsigned ramp;
    double goal,cross, gain, gainStep, peak, dcIn[2], dcOut[2], damp[2], dcPole, release;
    unsigned frame, head, taps[4];
    float delay[2][DELAY];
};

static double clamp(double x,double a,double b) { return fmax(a,fmin(x,b)); }
static double smooth(double x) { x=clamp(x,0,1); return x*x*(3-2*x); }
static double fract(double x) { return x-floor(x); }
static uint64_t hash64(uint64_t x) {
    x=(x^(x>>30))*UINT64_C(0xbf58476d1ce4e5b9);
    x=(x^(x>>27))*UINT64_C(0x94d049bb133111eb);
    return x^(x>>31);
}
static double rand01(Scene *s) {
    s->rng+=UINT64_C(0x9e3779b97f4a7c15);
    return (hash64(s->rng)>>11)*0x1p-53;
}
static double perlin(uint64_t seed,double x) {
    uint64_t i=(uint64_t)x;
    double u=fract(x), g0=(hash64(i+seed)&1)?1:-1, g1=(hash64(i+seed+1)&1)?1:-1;
    double a=g0*u, b=g1*(u-1);
    return 2*(a+(b-a)*u*u*u*(u*(6*u-15)+10));
}
static double wave(const ClauraDSP *d,double p) {
    double f=fract(p)*TABLE;
    unsigned i=(unsigned)f & (TABLE-1);
    return d->sine[i]+(f-floor(f))*(d->sine[i+1]-d->sine[i]);
}
static double osc(const ClauraDSP *d,double *phase,double inc) {
    double v=wave(d,*phase);
    *phase+=inc;
    if (*phase>=1) *phase-=1;
    return v;
}
#include "Ensemble.h"

static void resetScene(Scene *s, const ClauraParams *p) {
    memset(s,0,sizeof(*s));
    s->rng=s->seed=p->seed;
    s->nextGrain=20+rand01(s)*55;
    s->breathRate=1/p->period;
    for (int i=0;i<6;i++) s->voices[i].phase=rand01(s);
}
static double pickRatio(Scene *s, const ClauraParams *p, int own) {
    double chosen=0, sum=0;
    for(int i=0;i<p->ratioCount;i++) {
        double r=p->ratios[i];
        if(r<=1 || p->hz*r>5400) continue;
        bool used=false;
        for(int j=0;j<6;j++) if(j!=own && s->voices[j].ratio==r) used=true;
        if(used) continue;
        // Weighted reservoir, favour nearby intervals and the darker partials.
        double w=(1+p->brightness*r*.42)/(r*(1+.25*fabs(s->voices[own].ratio-r)));
        sum+=w;
        if(rand01(s)*sum<w) chosen=r;
    }
    return chosen;
}
static void control(ClauraDSP *d,Scene *s) {
    const ClauraParams *p=&d->current;
    double dt=d->seconds, t=s->t;
    if(t>=s->nextWalk) {
        s->walk=clamp(s->walk+(rand01(s)-.5)*.4,-1,1);
        s->nextWalk=t+1+4*rand01(s);
    }
    double drift=perlin(s->seed+3,t/3.8);
    s->global=perlin(s->seed+31,t/(600+1200*p->warmth)+.31);
    s->texture=perlin(s->seed+17,t/p->evolution+.17);
    s->motion=perlin(s->seed+11,t/(180-135*p->motion)+.71);
    s->breathRate+=dt*.2*(1/clamp(p->period+2*s->walk+drift,8,16)-s->breathRate);
    s->breath=fract(s->breath+dt*s->breathRate);
    double breath=wave(d,s->breath);
    s->variation=1+.045*breath*p->breath+.019*s->global;
    s->am+=dt*((p->experimental?.009:0)-s->am);
    s->pan=p->width*(s->motion*.25+wave(d,t/73)*.12);
    s->reflect=.28+.48*p->wet;
    double high=clamp(1700+1400*s->texture+360*breath*p->breath+2300*(1-p->warmth),480,7000);
    s->cutoff=1-exp(-TAU*high*d->step);
    s->lowCut=1-exp(-TAU*(140+80*breath)*d->step);
    s->air=.42+.12*s->texture+.045*breath;
    int count=2+(int)round((p->voices-2)*p->density);
    for(int i=0;i<6;i++) {
        Tone *v=&s->voices[i];
        if(v->age>=v->duration) {
            v->ratio=i<count?pickRatio(s,p,i):0;
            v->duration=30+90*(.68*(1-p->motion)+.32*rand01(s));
            v->age=t==0?rand01(s)*v->duration*.8:0;
            v->offset=rand01(s)*2-1;
            if(!v->ratio) v->duration=1;
        }
        double x=v->age/v->duration;
        // Cubic Bezier attack and release with zero endpoint slopes.
        double env=smooth(x*4)*smooth((1-x)*3.5);
        double color=(1+.14*perlin(s->seed+i,t/48+.18*i));
        // One shared field. A terminal highlights a partial and its position.
        double accent=1, placement=0;
        for (int slot=i;slot<6;slot+=count) {
            if (p->signature & (1u<<slot)) {
                accent=1.16;
                placement+=.045*(slot-2.5);
            }
        }
        double target=i<count && v->ratio>0 ?
            env*color*accent*p->field*(.87+.2*p->brightness*v->ratio)/
            (sqrt((double)count)*(1+.38*v->ratio)):0;
        v->amp+=(target-v->amp)*dt*1.5;
        v->inc=p->hz*v->ratio*d->step*(1+.00019*p->motion*perlin(s->seed+i,t/4+.51));
        double pan=p->width*(v->offset*.57+.18*s->motion+placement);
        v->pan+=(pan-v->pan)*dt*.75;
        v->age+=dt;
    }
    if(t>=s->nextGrain) {
        s->nextGrain=t+20+70*(1-p->grains*rand01(s));
        s->grain.age=0; s->grainLength=3+rand01(s)*5;
        s->grain.ratio=p->ratios[(int)(rand01(s)*p->ratioCount)];
        s->grain.pan=(rand01(s)-.5)*1.25;
        s->grainMix=.15+rand01(s)*.25;
    }
    if(s->grainLength>0){
        double x=s->grain.age/s->grainLength;
        s->grain.amp=smooth(2*x)*smooth(2*(1-x))*p->grains*.29;
        s->grain.inc=p->hz*s->grain.ratio*d->step;
        while(s->grain.inc>.15) s->grain.inc*=.5;
        s->grain.age+=dt;
    }
    conduct(d,s,p);
    s->t+=dt;
}
static double air(Scene *s, Noise *n,const ClauraParams *p) {
    double w=2*rand01(s)-1;
    n->low=.99765*n->low+.099046*w;
    n->mid=.963*n->mid+.2965164*w;
    n->high=.57*n->high+1.0526913*w;
    n->brown=.996*n->brown+.07*w;
    double pink=.32*(n->low+n->mid+n->high+.1848*w);
    n->lp+=s->cutoff*(p->pink*pink+p->brown*n->brown-n->lp);
    n->hp+=s->lowCut*(n->lp-n->hp);
    return (n->lp-.86*n->hp)*s->air;
}
static void synth(ClauraDSP *d, Scene *s,double *l,double *r) {
    const ClauraParams *p=s==&d->b?&d->old:&d->current;
    double inc=p->hz*d->step;
    double base=osc(d,&s->fundamental,inc)*p->foundation;
    double bass=osc(d,&s->bass,inc*.5)*.28+osc(d,&s->sub,inc*.25)*.11*p->bass;
    double centre=(base+bass*p->depth)*.52, side=base*.06*s->pan;
    for(int i=0;i<6;i++) {
        Tone *v=s->voices+i;
        if(v->amp<.000001 && !v->ratio) continue;
        double value=osc(d,&v->phase,v->inc)*v->amp;
        centre+=value; side+=value*v->pan;
    }
    double a=air(s,&s->noise[0],p), b=air(s,&s->noise[1],p);
    centre+=(a+b)*.5; side+=(a-b)*.42*p->width;
    if(s->grain.amp>0) {
        s->grainFilter+=.14*(rand01(s)*2-1-s->grainFilter);
        double grain=osc(d,&s->grain.phase,s->grain.inc);
        double at=s->grain.phase*TABLE;
        int i=(int)at;
        double texture=d->grainTable[i]+(at-i)*(d->grainTable[i+1]-d->grainTable[i]);
        grain+=s->grainMix*(s->grainFilter+texture*.37);
        centre+=s->grain.amp*grain;
        side+=s->grain.amp*grain*s->grain.pan*p->width;
    }
    ensemble(d,s,p->width,&centre,&side);
    double envelope=s->variation*(1+s->am*wave(d,(s->t+d->step*((d->frame-1)&63))*7.83));
    *l=(centre+side)*envelope; *r=(centre-side)*envelope;
}
static void update(ClauraDSP *d) {
    unsigned w=atomic_load_explicit(&d->writeIndex,memory_order_acquire);
    if(w!=atomic_load_explicit(&d->readIndex,memory_order_relaxed)) {
        d->target=d->queue[(w-1)&(RING-1)];
        atomic_store_explicit(&d->readIndex,w,memory_order_release);
    }
    ClauraParams *p=&d->current,*q=&d->target;
    if(!d->ready) {
        *p=*q; resetScene(&d->a,p); d->ready=true;
    }
    if(!d->transitioning && (p->seed!=q->seed || p->scene!=q->scene ||
          p->ratioCount!=q->ratioCount || memcmp(p->ratios,q->ratios,sizeof(p->ratios)))) {
        d->b=d->a; d->old=*p;
        resetScene(&d->a,q); d->cross=0; d->transitioning=true;
        *p=*q;
    }
    double k=d->seconds*.67;
    #define FOLLOW(x) p->x+=(q->x-p->x)*k
    FOLLOW(hz); FOLLOW(warmth); FOLLOW(depth); FOLLOW(motion); FOLLOW(width);
    FOLLOW(density); FOLLOW(grains); FOLLOW(pink); FOLLOW(brown); FOLLOW(breath);
    FOLLOW(wet); FOLLOW(bass); FOLLOW(field); FOLLOW(foundation); FOLLOW(brightness);
    FOLLOW(evolution); FOLLOW(period);
    p->cueLevel=q->cueLevel;
    for(int i=0;i<49;i++) FOLLOW(strips[i]);
    #undef FOLLOW
    p->cueVoice=q->cueVoice;
    p->experimental=q->experimental; p->limiter=q->limiter; p->voices=q->voices;
    p->signature=q->signature;
    // A first notification must survive a five-second ambient fade-in.
    d->cueGain+=(q->volume-d->cueGain)*fmin(1,d->seconds*70);
    cueControl(d);
    control(d,&d->a);
    if(d->transitioning) {
        ClauraParams save=*p;
        *p=d->old; control(d,&d->b); *p=save;
    }
    double fade=q->volume>d->gain?q->attack:q->release;
    if(d->goal!=q->volume) {
        d->goal=q->volume;
        d->ramp=(unsigned)ceil(fade/d->seconds);
    }
    d->gainStep=d->ramp?(d->goal-d->gain)/(d->ramp--*QUANTUM):0;
}
static void space(ClauraDSP *d,double *l,double *r) {
    unsigned h=d->head;
    float *a=d->delay[0],*b=d->delay[1];
    double earlyL=a[(h-d->taps[0])&(DELAY-1)], earlyR=b[(h-d->taps[1])&(DELAY-1)];
    double tailL=a[(h-d->taps[2])&(DELAY-1)],tailR=b[(h-d->taps[3])&(DELAY-1)];
    double damp=.39-.25*d->current.warmth;
    d->damp[0]+=damp*((tailL+tailR)*.70710678-d->damp[0]);
    d->damp[1]+=damp*((tailL-tailR)*.70710678-d->damp[1]);
    a[h]=*l+.17*earlyL+d->damp[0]*d->a.reflect;
    b[h]=*r+.17*earlyR+d->damp[1]*d->a.reflect;
    d->head=(h+1)&(DELAY-1);
    double wet=d->current.wet*.33;
    double mid=(earlyL+earlyR+tailL+tailR)*.25*wet;
    double side=(earlyL-earlyR+tailL-tailR)*.25*wet*d->current.width;
    *l+=mid+side; *r+=mid-side;
}
static double blockDC(ClauraDSP *d,int i,double x) {
    double y=x-d->dcIn[i]+d->dcPole*d->dcOut[i];
    d->dcIn[i]=x; d->dcOut[i]=y;
    return y;
}
void cl_render(ClauraDSP *d,float *left,float *right,int frames) {
    if(!d->ready && !atomic_load_explicit(&d->writeIndex,memory_order_acquire)){
        memset(left,0,frames*sizeof(float)); memset(right,0,frames*sizeof(float)); return;
    }
    for(int i=0;i<frames;i++) {
        if(!(d->frame++&(QUANTUM-1))) update(d);
        double l,r;
        synth(d,&d->a,&l,&r);
        if(d->transitioning) {
            double a,b;
            synth(d,&d->b,&a,&b);
            double k=smooth(d->cross);
            l=a+k*(l-a); r=b+k*(r-b);
            d->cross+=d->step/4;
            if(d->cross>=1) d->transitioning=false;
        }
        double cue=resolution(d);
        l+=cue; r+=cue;
        space(d,&l,&r);
        d->gain=clamp(d->gain+d->gainStep,0,1);
        double direct=cue*fmax(0,d->cueGain-d->gain);
        l=(blockDC(d,0,l)*d->gain+direct)*.48;
        r=(blockDC(d,1,r)*d->gain+direct)*.48;
        double peak=fmax(fabs(l),fabs(r));
        d->peak=fmax(peak,d->peak*d->release);
        double scale=d->current.limiter && d->peak>.82?.82/d->peak:1;
        left[i]=isfinite(l)?clamp(l*scale,-.96,.96):0;
        right[i]=isfinite(r)?clamp(r*scale,-.96,.96):0;
    }
}
ClauraDSP *cl_create(double rate) {
    if(!isfinite(rate)||rate<16000||rate>192000) return NULL;
    ClauraDSP *d=calloc(1,sizeof(*d));
    if(!d) return NULL;
    atomic_init(&d->writeIndex,0); atomic_init(&d->readIndex,0);
    d->rate=rate; d->step=1/rate; d->seconds=QUANTUM/rate;
    d->dcPole=exp(-TAU*18/rate); d->release=exp(-1/(.22*rate));
    for(int i=0;i<=TABLE;i++) {
        double phase=TAU*i/TABLE;
        d->sine[i]=sin(phase);
        d->grainTable[i]=.6*sin(phase)+.27*sin(phase*2)+.13*sin(phase*3);
    }
    const double lag[]={.0237,.0371,.1137,.1493};
    for(int i=0;i<4;i++) d->taps[i]=(unsigned)(rate*lag[i]);
    return d;
}
void cl_destroy(ClauraDSP *d) { free(d); }
bool cl_submit(ClauraDSP *d,const ClauraParams *p) {
    unsigned w=atomic_load_explicit(&d->writeIndex,memory_order_relaxed);
    if(w-atomic_load_explicit(&d->readIndex,memory_order_acquire)>=RING) return false;
    d->queue[w&(RING-1)]=*p;
    atomic_store_explicit(&d->writeIndex,w+1,memory_order_release);
    return true;
}
