'use strict';
const lang = navigator.language;
const locale = lang.startsWith('zh') ? (/Hant|TW|HK/.test(lang) ? 'zh-Hant' : 'zh-Hans') : lang.split('-')[0];
const dict = labels[locale] || labels.en;
document.documentElement.lang = lang;
document.documentElement.dir = locale === 'ar' ? 'rtl' : 'ltr';
const $ = selector => document.querySelector(selector);
const root = $('#studio');
const esc = value => String(value).replace(/[&<>"']/g, c => ({
    '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'
})[c]);
const t = key => esc(Object.hasOwn(dict,key) ? dict[key] : Object.hasOwn(labels.en,key) ? labels.en[key] : key);
const colors = ['#eaba86','#77c9dc','#b5dbc5','#f4987e','#b3abeb','#81bed6','#b4d6bb'];
const channels = ['strings','winds','brass','synth','rain','ocean','wind'];
const names = {pinkNoise:'noise',brownNoise:'brown',subbass:'sub',maxVoices:'voices',
    schumannModulation:'schumann',limiterEnabled:'limiter',color:'brightness',adaptiveIdleGain:'idle'};
let state, cfg, tab='mix', playing=false, clock, delay, banner, serial=Promise.resolve(), revision=0;
let selected=null, rows=[], fetching=false, missed=0;
const lastAmb={};
const bridge=async body=>JSON.parse(await window.webkit.messageHandlers.claura.postMessage(body));
const waveColors=['#efbd86','#77c9dc','#9fe0b8','#f4987e','#b3abeb','#f1d77a','#e7a1c9','#86b7f0'];
const hashOf=text=>{let h=2166136261;for(const c of text) h=Math.imul(h^c.charCodeAt(0),16777619)>>>0;return h;};
const colorFor=id=>waveColors[hashOf(id)%waveColors.length];
const titleFor=row=>{
    if(row.id.startsWith('app:')) return row.appName||row.id.slice(4);
    if(row.title) return row.title;
    if(row.agent) return row.agent;
    if(row.id.startsWith('cursor-')) return 'Cursor · '+row.id.slice(-6);
    if(row.id.startsWith('claude-')) return 'Claude · '+row.id.slice(-6);
    const tty=row.id.match(/^tty-(ttys?\d+)/);
    return tty ? (row.appName||'Terminal')+' · '+tty[1] : row.id;
};
const detailFor=row=>[row.agent||row.command||(row.app?dict.shell||labels.en.shell:''),row.branch].filter(Boolean).join(' · ');
const phaseFor=phase=>({open:'open',input:'waitInput',permission:'waitPermission',silence:'quiet',
    start:'open',paused:'resting',waiting:'resting',complete:'resting',idle:'resting',error:'resting'})[phase]||'work';
const groupsOf=list=>{
    const groups=[];
    for(const row of list) {
        const name=row.workspace||'Claura';
        let g=groups.find(x=>x.name===name);
        if(!g) groups.push(g={name,app:row.app,follow:row.follow,rows:[]});
        g.rows.push(row);
    }
    return groups;
};
function drawSessions() {
    const list=$('#sessionList');
    const y=list.scrollTop, x=list.scrollLeft;
    const focused=document.activeElement?.dataset?.pick;
    $('#sessionHead').innerHTML='<span>'+t('sessions')+'</span><b>'+rows.length+'</b>';
    let markup='<button class="scope global" data-pick="" aria-pressed="'+(!selected)+'">'+
        '<svg viewBox="0 0 24 24" width="19" stroke="currentColor" fill="none" stroke-width="1.7"><path d="M4 9v6m5-11v16m5-13v10m5-7v4"/></svg>'+
        '<strong>'+t('globalMix')+'</strong></button>';
    const anySolo=rows.some(r=>r.solo);
    for(const g of groupsOf(rows)) {
        const appScope=g.app?'app:'+g.app:null;
        markup+='<div class="workspace"><button class="groupName" '+(appScope?'data-pick="'+esc(appScope)+'"':'disabled')+
            ' aria-pressed="'+(appScope&&selected===appScope)+'" title="'+t('appScope')+'">'+esc(g.name)+'</button>'+
            (g.app?'<select class="follow" data-app="'+esc(g.app)+'" title="'+t('followHint')+'" aria-label="'+t('followHint')+'">'+
            ['agents','commands','off'].map(m=>'<option value="'+m+'" '+(g.follow===m?'selected':'')+'>'+t('follow_'+m)+'</option>').join('')+'</select>':'')+
            '</div>';
        for(const row of g.rows) {
            const phase=phaseFor(row.phase);
            const title=titleFor(row);
            const detail=detailFor(row);
            const audible=(row.level||0)>0;
            const dim=row.muted||(anySolo&&!row.solo)||g.follow==='off'||(g.follow==='agents'&&!row.agent&&row.app);
            markup+='<div class="scope'+(dim?' dim':'')+'" role="button" tabindex="0" data-pick="'+esc(row.id)+'" aria-pressed="'+(row.id===selected)+
                '" title="'+esc(title)+(detail?' · '+esc(detail):'')+'" style="--ink:'+colorFor(row.id)+'">'+
                '<i class="dot '+phase+(audible?' live':'')+'"></i><span><strong>'+esc(title)+'</strong><small>'+
                esc(detail?detail+' · ':'')+t(phase)+(row.custom?' · '+t('customized'):'')+'</small></span>'+
                '<span class="toggles"><button data-mute="'+esc(row.id)+'" aria-pressed="'+row.muted+'" title="'+t('rowMute')+'">M</button>'+
                '<button data-solo="'+esc(row.id)+'" aria-pressed="'+!!row.solo+'" title="'+t('rowSolo')+'">S</button></span></div>';
        }
    }
    list.innerHTML=markup+(rows.length?'':'<p>'+t('emptySessions')+'</p>');
    list.scrollTop=y;list.scrollLeft=x;
    if(focused!==undefined) Array.from(list.querySelectorAll('[data-pick]')).find(b=>b.dataset.pick===focused)?.focus({preventScroll:true});
}
function selectSession(id) {
    if(id===selected) return;
    flush();
    if(playing) { playing=false; timer(); request('stopPreview',undefined,false); }
    selected=id;
    missed=0;
    root.inert=true;
    drawSessions();
    request('status');
}
async function rowAction(body) {
    try {
        const next=await bridge(JSON.stringify(body));
        if(Array.isArray(next)) { rows=next; drawSessions(); }
        else refreshSessions();
        if(body.session===selected && body.op==='muteSession') request('status');
    } catch { notify(dict.invalid||labels.en.invalid); }
}
$('#sessionList').addEventListener('click',e=>{
    const toggle=e.target.closest('[data-mute],[data-solo]');
    if(toggle) {
        e.stopPropagation();
        const row=rows.find(r=>r.id===(toggle.dataset.mute||toggle.dataset.solo));
        if(!row) return;
        if(toggle.dataset.mute) rowAction({op:'muteSession',session:row.id,muted:!row.muted});
        else rowAction({op:'solo',session:row.id,solo:!row.solo});
        return;
    }
    if(e.target.closest('select')) return;
    const button=e.target.closest('[data-pick]');
    if(button) selectSession(button.dataset.pick||null);
});
$('#sessionList').addEventListener('keydown',e=>{
    if((e.key==='Enter'||e.key===' ')&&e.target.matches('.scope[data-pick]')) {e.preventDefault();selectSession(e.target.dataset.pick||null);}
});
$('#sessionList').addEventListener('change',e=>{
    const app=e.target.dataset?.app;
    if(app) rowAction({op:'follow',app,mode:e.target.value});
});
async function refreshSessions() {
    if(fetching) return;
    fetching=true;
    try {
        const next=await bridge(JSON.stringify({op:'sessions'}));
        if(!Array.isArray(next)) return;
        if(selected && !selected.startsWith('app:') && !next.some(row=>row.id===selected)) {
            // A transient host timeout must not redirect a pending edit to the master.
            if(++missed<3 || delay) return;
            selectSession(null);
        } else missed=0;
        if(JSON.stringify(rows)!==JSON.stringify(next)) { rows=next;drawSessions(); }
    } catch { /* Retain the last known list while the engine is restarting. */ }
    finally { fetching=false; }
}
function scopeBar() {
    const item=rows.find(row=>row.id===selected) || (selected?.startsWith('app:') ? {id:selected,appName:rows.find(r=>'app:'+r.app===selected)?.appName} : null);
    if(!selected) return '<div class="scopeBar"><strong>'+t('globalMix')+'</strong><small>'+t('masterHint')+'</small></div>';
    return '<div class="scopeBar" title="'+t('sessionHint')+'"><strong>'+esc(item?titleFor(item):selected)+'</strong>'+
        '<label><input type="checkbox" id="sessionMute" '+(state.sessionMuted?'checked':'')+'>'+t('sessionMute')+'</label>'+
        '<button id="resetSession" '+(state.custom||state.sessionMuted?'':'disabled')+'>'+t('resetSession')+'</button></div>';
}
drawSessions();
refreshSessions();
setInterval(()=>{if(!document.hidden) refreshSessions();},2500);
function notify(message) {
    $('#notice').textContent=message;
    clearTimeout(banner);
    banner=setTimeout(()=>$('#notice').textContent='',3000);
}
function timer() {
    clearTimeout(clock);
    if (playing) clock=setTimeout(()=>{playing=false; paintTransport();},24000);
}
function request(op, name, draw=true, extra={}) {
    const change=op==='update';
    const token=++revision;
    const body=JSON.stringify({op,name,playing,keepMaster:true,session:selected,config:change ? cfg : undefined,...extra});
    serial=serial.then(async ()=>{
        const response=await bridge(body);
        if (op==='save') notify(dict.saved);
        if (token!==revision) return;
        state=response;
        root.inert=false;
        if(!delay) cfg=response.config;
        if(selected) {
            const item=rows.find(row=>row.id===selected);
            if(item) {item.custom=state.custom;item.muted=state.sessionMuted;drawSessions();}
            if($('#resetSession')) $('#resetSession').disabled=!(state.custom||state.sessionMuted);
        }
        if (cfg.muted || !cfg.enabled || state.sessionMuted) {playing=false;timer();}
        if (['preview','stopPreview','update','load','regenerate','preset'].includes(op)) timer();
        if (draw) render();
        else paintTransport();
    }).catch(()=>{
        notify(dict.invalid);
        if (token===revision) {
            playing=false;
            if (op!=='status') request('status');
            else {root.inert=false; if(selected) selectSession(null); else $('#notice').textContent=dict.invalid;}
        }
    });
}
function flush() {
    if (delay) { clearTimeout(delay); delay=null; request('update',undefined,false); }
}
function paintTransport() {
    const btn=$('#preview');
    if (btn) {
        btn.textContent=(playing?'■  ':'▶  ')+(playing?dict.stop:dict.preview);
        btn.disabled=cfg.muted || state.sessionMuted || !cfg.enabled || (cfg.engine==='mp3' && !state.tracks.includes(cfg.sound));
    }
}
function artwork(index) {
    const paths=[];
    for(let i=0;i<13;i++) {
        let d='';
        for(let x=0;x<=170;x+=2) {
            const shape=[
                25*Math.exp(-(((x-94+i*2)/34)**2))+8*Math.sin(x/25+i/12),
                10*Math.sin(x/26+i/6)+6*Math.sin(x/19+i/8),
                11*Math.sin(x/44+i/8)+x*.08,
                21*Math.sin(x/18+i/5)*Math.exp(-(((x-86)/57)**2)),
                15*Math.cos((x-85)/(23+i*.5)+i/12)
            ][index];
            d+=(x?'L':'M')+x+','+(31+i*2.1-shape).toFixed(1);
        }
        paths.push('<path opacity="'+(.9-i*.045)+'" d="'+d+'"/>');
    }
    return '<svg viewBox="0 0 170 55" preserveAspectRatio="none" fill="none" stroke="currentColor" stroke-width=".7" aria-hidden="true">'+paths.join('')+'</svg>';
}
function picker(key,options,value,title=key,raw=false) {
    return '<select aria-label="'+t(title)+'" data-key="'+key+'">'+options.map(item=>
        '<option value="'+esc(item)+'" '+(item===value?'selected':'')+'>'+(raw?esc(item):t(item))+'</option>'
    ).join('')+'</select>';
}
function check(key,label=key) {
    return '<label><input type="checkbox" data-key="'+key+'" '+(cfg[key]?'checked':'')+'>'+t(label)+'</label>';
}
function fader(key,lo=0,hi=100,i=null,label=names[key]||key) {
    const value=Math.round((i===null?cfg:cfg.channels[i])[key]*(key==='adaptiveIdleGain'?100:1));
    const path=i===null?key:i+'.'+key;
    return '<label class="fader"><span>'+t(label)+'</span><input type="range" aria-label="'+t(label||'volume')+'" data-key="'+path+
        '" min="'+lo+'" max="'+hi+'" value="'+value+'" style="--v:'+((value-lo)*100/(hi-lo))+'%"><output>'+value+'</output></label>';
}
function strip(ch,i) {
    const select=i<4 ? picker(i+'.voice',state.families[i],ch.voice,channels[i]) : '';
    const oct=i<4 ? '<label>'+t('octave')+picker(i+'.octave',[-1,0,1],ch.octave,'octave')+'</label>' : '';
    return '<details data-row="'+i+'"><summary class="strip"><strong><i style="--ink:'+colors[i]+'"></i>'+t(channels[i])+
        '</strong><div class="slot">'+select+'</div>'+fader('level',0,100,i,'')+
        '<button data-mute="'+i+'" title="'+t('muteChannel')+'" aria-pressed="'+ch.muted+'">M</button></summary>'+
        '<div class="grid">'+['color','swell','response','pan'].map(key=>fader(key,key==='pan'?-100:0,100,i)).join('')+oct+'</div></details>';
}
function alerts() {
    const motifs={bells:[4,3,2],droplets:[2,3],bronze:[1.5,2,1.5],wood:[2,2.5,3],
                  bloom:[1,1.5,2],chime:[2,3,4],harp:[1.5,2.5,3],halo:[1,2,3]};
    const rows=[['stop','cue','complete'],['input','inputCue','input'],['permission','permissionCue','permission']];
    return rows.map(([field,title,kind],i)=>{
        const voice=cfg[field+'Voice'];
        const notes=motifs[voice].map((pitch,n)=>'<rect x="'+(4+17*n)+'" y="'+(28-pitch*6)+'" width="13" height="4" rx="2"/>').join('');
        return '<section class="cue" style="--ink:'+colors[i]+'"><div><svg aria-hidden="true" viewBox="0 0 55 32">'+notes+
            '</svg><strong>'+t(title)+'</strong><button data-op="audition" data-kind="'+kind+'" aria-label="'+t('audition')+' · '+t(title)+
            '" '+(cfg.enabled&&!cfg.muted&&!state.sessionMuted?'':'disabled')+'>▷ '+t('audition')+'</button></div>'+
            '<div>'+picker(field+'Voice',state.cues,voice,title)+fader(field+'Level',0,100,null,'volume')+'</div></section>';
    }).join('')+'<p class="hint">'+t('cueHint')+'</p>';
}
function scopeKey() {return selected||'';}
const ambiences=['birds','rain','surf','fire','wind'];
function ambienceStrips() {
    const levels=cfg.ambience||{};
    return '<div class="ambience"><h2>'+t('recorded')+'</h2>'+ambiences.map(name=>{
        const value=Math.round(levels[name]||0);
        return '<label class="fader amb"><span>'+t('amb_'+name)+'</span><input type="range" aria-label="'+t('amb_'+name)+
            '" data-key="amb.'+name+'" min="0" max="100" value="'+value+'" style="--v:'+value+'%"><output>'+value+'</output>'+
            '<button data-amb="'+name+'" aria-pressed="'+(value===0&&lastAmb[name]>0)+'" title="'+t('rowMute')+'">M</button></label>';
    }).join('')+'</div>';
}
function render() {
    const expanded=Array.from(root.querySelectorAll('details[open]'),e=>e.dataset.row);
    const scene=scopeKey()===root.dataset.scope?($('#scene')?.value||''):'';
    const gen=cfg.engine==='generative';
    root.dataset.scope=scopeKey();
    root.style.setProperty('--accent',colors[state.presets.indexOf(cfg.preset)]);
    const art=state.presets.map((name,i)=>'<button style="--ink:'+colors[i]+'" data-preset="'+name+
        '" aria-pressed="'+(cfg.preset===name)+'"><b>'+esc(name)+'</b><small>'+
        (cfg.preset===name?cfg.frequency:[136.1,210.42,272.2,126.22,68.05][i]).toFixed(2)+' Hz</small>'+artwork(i)+'</button>').join('');
    const refs=Object.entries({...state.references,'444 Hz':444}).sort((a,b)=>a[1]-b[1])
        .map(([k,v])=>'<option value="'+v+'">'+esc(k)+' · '+v.toFixed(2)+'</option>').join('');
    const master='<section>'+(selected?'':picker('engine',['generative','mp3'],cfg.engine,'environment'))+
        (gen?picker('mode',['adaptive','reactive','continuous'],cfg.mode,'mode')+
        '<label><input aria-label="'+t('frequency')+'" type="number" min="34" max="600" step="any" data-key="frequency" value="'+cfg.frequency+'">Hz</label>'+
        '<select id="ref" aria-label="'+t('cosmic')+'"><option value="">'+t('cosmic')+'</option>'+refs+'</select>':
        (selected?'MP3':picker('sound',state.tracks,cfg.sound,'MP3',true)+(state.tracks.length?'':'sounds/*.mp3')))+fader('volume',0,100,null,selected?'sessionLevel':'volume')+'</section>'+ambienceStrips();
    const layers=['foundation','field','warmth','depth','movement','space','complexity','particles','breath','pinkNoise','brownNoise','width','brightness','subbass','adaptiveIdleGain'];
    root.innerHTML='<header><svg class="logo" viewBox="0 0 36 36" fill="none" stroke="currentColor" stroke-width="1.5">'+
        [0,1,2,3].map(n=>'<ellipse cx="18" cy="18" rx="8" ry="16" transform="rotate('+n*45+' 18 18)"/>').join('')+
        '</svg><h1>CLAURA</h1><small>'+t('environment')+'</small><div class="push"></div>'+
        (state.saving&&cfg.mode!=='reactive'?'<span class="saving">'+t('savingNow')+'</span>':'')+
        (selected?'':'<label><input type="checkbox" data-key="batterySaver" '+(cfg.batterySaver!==false?'checked':'')+'>'+t('batterySaver')+'</label>')+
        check('enabled')+check('muted','mute')+
        '<button class="primary" id="preview"></button></header>'+scopeBar()+
        '<div class="waves"><canvas id="waves" aria-hidden="true"></canvas><div id="waveLegend"></div></div>'+(gen?'<div class="presets">'+art+'</div>':'')+master+
        (gen?'<nav>'+['mix','alerts','advanced'].map(k=>'<button data-tab="'+k+'" aria-pressed="'+(k===tab)+'">'+t(k)+'</button>').join('')+
        '<button class="push" data-op="regenerate">'+t('regenerate')+'</button></nav>'+
        (tab==='alerts'?alerts():tab==='mix'?cfg.channels.map(strip).join(''):'<div class="grid">'+layers.map(k=>fader(k)).join('')+
        fader('maxVoices',2,6)+check('schumannModulation','schumann')+check('limiterEnabled','limiter')+
        '<label>'+t('seed')+'<input data-key="seed" type="number" min="0" max="9007199254740991" style="width:165px" value="'+cfg.seed+'"></label></div>'):'')+
        '<footer><input id="scene" placeholder="'+t('name')+'" maxlength="64" value="'+esc(scene)+'"><button data-op="save">'+t('save')+
        '</button><div class="push"></div>'+(state.scenes.length?picker('scenes',state.scenes,state.scenes[0],'load',true)+'<button data-op="load">'+t('load')+'</button>':'')+'</footer>';
    expanded.forEach(n=>{const el=$('details[data-row="'+n+'"]'); if(el) el.open=true;});
    paintTransport();
}
root.addEventListener('click',event=>{
    const btn=event.target.closest('button');
    if(!btn) return;
    event.preventDefault();
    flush();
    const {tab:page,mute,preset,op,amb}=btn.dataset;
    if(amb) {
        const levels={...(cfg.ambience||{})};
        const now=levels[amb]||0;
        lastAmb[amb]=now||lastAmb[amb]||40;
        levels[amb]=now?0:lastAmb[amb];
        cfg.ambience=levels;
        request('update');
        return;
    }
    if(page) {tab=page;render();}
    if(btn.id==='resetSession') request('resetSession');
    if(mute!==undefined) {
        const ch=cfg.channels[mute];
        ch.muted=!ch.muted;
        btn.setAttribute('aria-pressed',String(ch.muted));
        request('update',undefined,false);
    }
    if(preset) request('preset',preset);
    if(op) request(op,op==='audition'?btn.dataset.kind:op==='save'?$('#scene').value:op==='load'?$('[data-key=scenes]').value:undefined);
    if(btn.id==='preview') {playing=!playing;paintTransport();request(playing?'preview':'stopPreview',undefined,false);}
});
root.addEventListener('input',({target:e})=>{
    if(e.type!=='range') return;
    const value=e.valueAsNumber;
    e.style.setProperty('--v',100*(value-e.min)/(e.max-e.min)+'%');
    e.nextElementSibling.value=value;
    const parts=e.dataset.key.split('.');
    const key=parts.pop();
    if(parts[0]==='amb') {
        cfg.ambience={...(cfg.ambience||{}),[key]:value};
        const m=e.parentElement.querySelector('[data-amb]');
        if(m) m.setAttribute('aria-pressed',String(value===0&&lastAmb[key]>0));
    } else (parts.length?cfg.channels[parts[0]]:cfg)[key]=key==='adaptiveIdleGain'?value/100:value;
    if(!delay) delay=setTimeout(flush,90);
});
root.addEventListener('change',({target:e})=>{
    if(e.type==='range') {flush();return;}
    if(e.id==='sessionMute') {flush();request('muteSession',undefined,true,{muted:e.checked});return;}
    let path=e.dataset.key;
    if(path==='enabled'||path==='muted') {
        flush();
        request('master',undefined,true,{[path]:e.checked});
        return;
    }
    if(e.id==='ref' && e.value) path='frequency';
    if(!path || path==='scenes') return;
    if(!e.checkValidity() || e.value==='') {render();notify(dict.invalid);return;}
    const parts=path.split('.');
    const k=parts.pop(), obj=parts.length?cfg.channels[parts[0]]:cfg;
    obj[k]=e.type==='checkbox'?e.checked:typeof obj[k]==='number'?Number(e.value):e.value;
    if(k==='seed') cfg.seedPinned=true;
    request('update');
});
window.addEventListener('blur',flush);
window.addEventListener('focus',()=>{refreshSessions();if(cfg && !delay) request('status');});
request('status');

// Live display of the audible partials. Each sounding source has its colour;
// the white trace is their sum, so beating between close frequencies shows.
function waveSources() {
    const groups=new Map();
    for(const row of rows) {
        if(!(row.level>0) || !row.tone?.length) continue;
        const key=row.tone.join(',');
        const g=groups.get(key);
        if(g) g.rows.push(row);
        else groups.set(key,{tone:row.tone,level:row.level,rows:[row],ambience:row.ambience||[]});
    }
    const out=[...groups.values()].map(g=>({
        tone:g.tone,level:g.level,ambience:g.ambience,
        color:g.rows.length>1?'#e7e9e9':colorFor(g.rows[0].id),
        label:g.rows.length>1?(dict.sharedWave||labels.en.sharedWave)+' · '+g.rows.length:titleFor(g.rows[0])
    }));
    if(!out.length && playing && cfg && cfg.engine==='generative')
        out.push({tone:cfg.harmonics.slice().sort((a,b)=>a-b).map(h=>h*cfg.frequency),level:cfg.volume/100,ambience:[],
                  color:colors[state.presets.indexOf(cfg.preset)]||'#efbd86',label:dict.preview||labels.en.preview});
    return out;
}
let legendKey='';
function paintWaves(now) {
    requestAnimationFrame(paintWaves);
    if(!document.hidden) drawWaves(now);
}
function drawWaves(now) {
    const canvas=document.getElementById('waves');
    if(!canvas) return;
    const dpr=window.devicePixelRatio||1, w=canvas.clientWidth, h=canvas.clientHeight;
    if(!w || !h) return;
    if(canvas.width!==Math.round(w*dpr) || canvas.height!==Math.round(h*dpr)) { canvas.width=Math.round(w*dpr); canvas.height=Math.round(h*dpr); }
    const g=canvas.getContext('2d');
    g.setTransform(dpr,0,0,dpr,0,0);
    g.clearRect(0,0,w,h);
    const sources=waveSources();
    const fundamental=s=>s.tone.find(f=>f>=s.tone[0])||s.tone[0];
    const legend=sources.map(s=>'<span style="--ink:'+s.color+'"><i></i>'+esc(s.label)+' · '+Math.round(fundamental(s))+' Hz'+
        (s.ambience.length?' · '+s.ambience.map(a=>t('amb_'+a)).join(', '):'')+'</span>').join('')||'<small>'+t('wavesEmpty')+'</small>';
    const box=document.getElementById('waveLegend');
    if(box && (legendKey!==legend || !box.childElementCount)) { box.innerHTML=legend; legendKey=legend; }
    const mid=h*0.42, spectrum=h-6, span=0.03, slow=now*0.00006;
    // Spectrum strip: every partial on a log axis from 34 Hz to 2.4 kHz.
    g.fillStyle='#ffffff14'; g.fillRect(0,spectrum,w,1);
    const xOf=f=>Math.log(f/34)/Math.log(2400/34)*w;
    sources.forEach(s=>s.tone.forEach((f,k)=>{
        g.fillStyle=s.color; g.globalAlpha=Math.min(1,.35+s.level*2)/(1+k*.35);
        const tall=6+8/(1+k);
        g.fillRect(xOf(f)-1,spectrum-tall,2,tall);
    }));
    g.globalAlpha=1;
    if(!sources.length) {
        g.strokeStyle='#ffffff1f'; g.beginPath(); g.moveTo(0,mid); g.lineTo(w,mid); g.stroke(); return;
    }
    const amp=h*0.4/Math.max(1,Math.sqrt(sources.length));
    const sample=(s,x)=>{
        const time=x/w*span+slow;
        let v=0,norm=0;
        s.tone.forEach((f,k)=>{const a=1/(1+k*0.8); v+=a*Math.sin(2*Math.PI*f*time+k); norm+=a;});
        return v/norm*Math.min(1,Math.sqrt(s.level*4));
    };
    sources.forEach(s=>{
        g.strokeStyle=s.color; g.globalAlpha=sources.length>1?.5:.9; g.lineWidth=1.3; g.beginPath();
        for(let x=0;x<=w;x+=2){const y=mid-sample(s,x)*amp; x?g.lineTo(x,y):g.moveTo(x,y);}
        g.stroke();
    });
    if(sources.length>1) {
        g.globalAlpha=1; g.strokeStyle='#f4f1ea'; g.lineWidth=1.8; g.shadowColor='#f4f1ea66'; g.shadowBlur=6; g.beginPath();
        for(let x=0;x<=w;x+=2){let v=0; for(const s of sources) v+=sample(s,x); const y=mid-v*amp/Math.sqrt(sources.length); x?g.lineTo(x,y):g.moveTo(x,y);}
        g.stroke(); g.shadowBlur=0;
    }
    g.globalAlpha=1;
}
requestAnimationFrame(paintWaves);
