// Included by the render kernel so both banks share its table, clock and interpolators.
// Each part has an independent phrase clock. Events bias its next interval and
// current expression, never reset the playing oscillator or trigger per-tool notes.
static double partRatio(Scene *s, int i, unsigned gesture, double response) {
    static const double degrees[] = {1, 1.125, 1.25, 1.5, 1.666666666666667, 2};
    static const double weight[4][6] = {
        {6,1,3,5,1,2}, {1,2,4,5,2,3}, {5,0,2,5,0,2}, {4,1,3,4,1,3}
    };
    Part *v=&s->parts[i];
    double chosen=1, total=0;
    // One of two compatible colours per shared arc, avoiding adjacent extensions.
    bool open=perlin(s->seed+77,s->t/23+.27)>0;
    for(int j=0;j<6;j++) {
        if((j==1 && !open) || ((j==2 || j==4) && open)) continue;
        double w=weight[i][j];
        if(gesture & 12) w*=1+response*(j==2 || j==3);
        if(gesture & 3) w*=1+response*(j==0 || j==5);
        if(v->ratio==degrees[j]) w*=.22;
        else if(v->ratio>0) w/=1+2*fabs(v->ratio-degrees[j]);
        total+=w;
        if(w>0 && rand01(s)*total<w) chosen=degrees[j];
    }
    return chosen;
}
static void conduct(ClauraDSP *d,Scene *s,const ClauraParams *p) {
    unsigned gesture=(p->signature>>6)&31;
    bool busy=(p->signature&2047)!=0;
    // Planning, reading, writing, execution, parallel work.
    static const double emphasis[5][7]={
        {1,.48,.20,.96,.64,.51,.52}, {.45,1,.18,.56,.82,.56,.92},
        {.95,.53,.56,.88,.73,.63,.48}, {.67,.33,1,.76,.47,.92,.48},
        {.76,.90,.74,.98,.58,.76,.74}
    };
    for(int i=0;i<7;i++) {
        Part *v=&s->parts[i];
        const double *strip=p->strips+7*i;
        double tone=strip[1], swell=strip[2], response=strip[4];
        double presence=busy ? (gesture ? .12 : (i==0 || i==3 ? .9 : .54)) : .34;
        for(int bit=0;bit<5;bit++) if(gesture&(1u<<bit))
            presence=fmax(presence,emphasis[bit][i]);
        double target=strip[0]*(1-response*(1-presence));
        v->level+=(target-v->level)*d->seconds*(target==0?6:1.25);
        v->pan=.82*strip[3]*p->width;
        if(i>=4) {
            double period=(i==5?6:3)+(i==5?10:6)*swell;
            v->cycle=fract(v->cycle+d->seconds/period);
            double gust=perlin(s->seed+99+i,s->t/(4+7*swell)+.23);
            double surge=.5+.5*wave(d,v->cycle+.13*gust);
            double amp=i==4?.62+.24*gust:(i==5?.13+.87*smooth(surge):.54+.35*gust+.1*surge);
            v->amp=amp*v->level*(i==4?.20:.46);
            double low=i==4?850:(i==5?90:70);
            double high=i==4?2600+3900*tone:(i==5?470+(500+1700*tone)*surge:260+650*tone*(1+.5*gust));
            v->lp=1-exp(-TAU*high*d->step);
            v->hp=1-exp(-TAU*low*d->step);
            continue;
        }
        if(v->age>=v->length) {
            v->ratio=partRatio(s,i,gesture,response);
            // Movement, articulation and measured execution shape phrase lengths.
            v->length=(4+9*swell+rand01(s)*6)*(1-.28*response*((gesture&12)!=0));
            v->age=s->t==0?v->length*(.12+.13*i):0;
        }
        double x=v->age/v->length;
        v->age+=d->seconds;
        double env=smooth(x/(.08+.32*swell))*smooth((1-x)/(.24+.18*swell));
        double mod=perlin(s->seed+53+i,s->t/3.9+.2*i);
        // Keep the three registers phase-locked. Glide their levels, never the tuning.
        double octave=(i==1?0:(i==2?-2:-1));
        double blend=strip[5]+1;
        for(int j=0;j<3;j++) v->registerGain[j]=fmax(0,1-fabs(blend-j));
        double hz=p->hz*v->ratio*exp2(octave);
        v->inc=hz*d->step;
        v->amp=env*v->level*(.38+.035*mod);
        // Timbre morphing uses a band-limited series of the same fundamental.
        static const double shape[8][5]={
            {.54,.32,.21,.13,.08}, {.70,.54,.35,.24,.17},
            {.16,.07,.04,.02,.01}, {.04,.63,.03,.27,.02},
            {.46,.22,.09,.04,.02}, {.61,.33,.17,.08,.05},
            {.31,.18,.14,.06,.03}, {.08,.37,.04,.02,.29}
        };
        for(int h=0;h<5;h++) {
            double a=shape[2*i][h], b=shape[2*i+1][h];
            double band=smooth((.47-v->inc*4*(h+2))/.07);
            v->partials[h]=(a+(b-a)*strip[6])*(.18+.98*tone)*band*(.76+.24*env);
        }
    }
}
static void ensemble(ClauraDSP *d,Scene *s,double width,double *centre,double *side) {
    for(int i=0;i<4;i++) {
        Part *v=&s->parts[i];
        double phase=v->phase, sample=0;
        v->phase=fract(v->phase+v->inc);
        if(v->amp<1e-8) continue;
        for(int j=0;j<3;j++,phase*=2) {
            if(v->registerGain[j]<1e-6) continue;
            double a=wave(d,phase), b=wave(d,phase+.25);
            // sin((n+1)x) = 2 cos(x) sin(nx) - sin((n-1)x).
            double prev=0, cur=a, note=a;
            for(int h=0;h<5;h++) {
                double next=2*b*cur-prev;
                note+=next*v->partials[h];
                prev=cur; cur=next;
            }
            sample+=v->registerGain[j]*note;
        }
        sample*=v->amp;
        *centre+=sample;
        *side+=sample*v->pan;
    }
    for(int i=4;i<7;i++) {
        Part *v=&s->parts[i];
        double stereo[2];
        for(int j=0;j<2;j++) {
            double w=2*rand01(s)-1;
            if(i==4) {
                // A sparse population of soft drops above the rain bed.
                v->drop[j]*=1-125*d->step;
                if(fabs(w)>.9992) v->drop[j]=1;
                w*=.64+v->drop[j];
            }
            v->low[j]+=v->lp*(w-v->low[j]);
            v->high[j]+=v->hp*(v->low[j]-v->high[j]);
            stereo[j]=(v->low[j]-v->high[j])*v->amp;
        }
        double mid=(stereo[0]+stereo[1])*.5;
        *centre+=mid;
        *side+=mid*v->pan+(stereo[0]-stereo[1])*.31*width*(1-fabs(v->pan));
    }
}
// Ratios, relative onsets, attack and release are in musical ratios and seconds.
// A cue holds its tuning and level so another event cannot retune its tail.
typedef struct { double ratio[3], onset[3], attack, length, colour; } CueShape;
static const CueShape shapes[] = {
    {{1,1.5,2},    {0,.12,.24}, .35, 2.45, 0},
    {{2,3,4},      {0,.17,.34}, .09, 2.45, .16},
    {{1.5,2.5,3},  {0,.24,.48}, .12, 2.45, .16},
    {{1,2,3},      {0,.08,.16}, .48, 2.45, 0},
    {{4,3,2},      {0,.23,.51}, .026, .76, .23}, // descending bell cadence
    {{2,3,0},      {0,.29,0},   .045, .52, .10}, // open rising fifth
    {{1.5,2,1.5},  {0,.18,.54}, .035, .67, .28}, // bronze, grounded return
    {{2,2.5,3},    {0,.19,.43}, .022, .36, .13}  // soft mallets
};
static void cueControl(ClauraDSP *d) {
    const ClauraParams *p=&d->current;
    unsigned edge=p->signature>>16;
    if(edge && edge!=d->lastCue && p->cueLevel>0 &&
       (unsigned)p->cueVoice<sizeof(shapes)/sizeof(shapes[0])) {
        Cue *c=&d->cues[d->nextCue++%10];
        memset(c,0,sizeof(*c));
        c->active=true;
        c->voice=p->cueVoice;
        c->level=p->cueLevel;
        c->hz=p->hz;
        if(c->voice>=4) {
            if(c->hz<95) c->hz*=2;
            if(c->hz<95) c->hz*=2;
            if(c->hz>300) c->hz*=.5;
        }
    }
    d->lastCue=edge;
    for(int i=0;i<10;i++) {
        Cue *c=&d->cues[i];
        if(!c->active) continue;
        const CueShape *s=&shapes[c->voice];
        for(int j=0;j<3;j++) {
            double t=c->time-s->onset[j];
            double tail=smooth((s->length-t)/(c->voice<4?2.25:s->length-s->attack));
            double e=smooth(t/s->attack)*tail;
            if(c->voice>=4) e*=tail;
            c->gain[j]=e*c->level*.46/(1+(c->voice>=4?.13:.4)*j);
            c->inc[j]=c->hz*s->ratio[j]*d->step;
        }
        c->time+=d->seconds;
        if(c->time>=s->length+s->onset[2]) c->active=false;
    }
}
static double resolution(ClauraDSP *d) {
    double sum=0;
    for(int i=0;i<10;i++) {
        Cue *c=&d->cues[i];
        if(!c->active) continue;
        for(int j=0;j<3;j++) {
            if(!c->inc[j]) continue;
            double x=osc(d,&c->phase[j],c->inc[j]);
            double colour=shapes[c->voice].colour;
            if(colour>0) x+=colour*wave(d,c->phase[j]*2);
            if(c->voice==4 || c->voice==6) x+=.08*wave(d,c->phase[j]*3);
            sum+=x*c->gain[j];
        }
    }
    return sum;
}
