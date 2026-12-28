def bounded($a;$b): type=="number" and .>=$a and .<=$b;
def channelsValid:
  [["cello","violin"],["flute","clarinet"],["horn","flugelhorn"],["pad","glass"],["rain"],["ocean"],["wind"]] as $voices |
  type=="array" and length==7 and all(to_entries[];
    .key as $i | .value | .voice as $v |
    ($voices[$i]|index($v)!=null) and ($v|type=="string") and
    (.pan|bounded(-100;100)) and (.octave|bounded(-1;1) and floor==. and ($i<4 or .==0)) and
    (.muted|type=="boolean") and all(.level,.swell,.color,.response;bounded(0;100)));
def valid:
  (.channels|channelsValid) and all(.stopLevel,.inputLevel,.permissionLevel; bounded(0;100)) and
  all(.stopVoice,.inputVoice,.permissionVoice; IN("bloom","chime","harp","halo","bells","droplets","bronze","wood")) and
  (.engine=="generative" or .engine=="mp3") and
  (.mode=="adaptive" or .mode=="reactive" or .mode=="continuous") and
  (.preset|IN("earth","air","water","fire","space")) and
  (.seedPinned==null or (.seedPinned|type=="boolean")) and
  (.frequency|bounded(34;600)) and (.seed|bounded(0;9007199254740991) and floor==.) and
  (.maxVoices|bounded(2;6) and floor==.) and
  (.harmonics|type=="array" and length<=10 and (unique|length)==length and index(1)!=null and
    (map(select(.>1))|length)>=2 and all(.[]; IN(0.25,0.5,1,1.5,2,2.5,3,4,6,8))) and
  (.breathPeriodSeconds|bounded(8;16)) and (.evolutionSeconds|bounded(120;300)) and
  (.adaptiveIdleGain|bounded(0;1)) and (.fadeInSeconds|bounded(0.1;60)) and
  (.fadeOutSeconds|bounded(0.1;60)) and (.threshold|bounded(0;1000)) and
  (.hysteresis|bounded(1;600)) and (.max_stale|bounded(1;86400)) and
  (.sound|type=="string" and length>0 and (contains("/")|not)) and
  all(.enabled,.muted,.limiterEnabled,.schumannModulation;type=="boolean") and
  all(.volume,.warmth,.movement,.depth,.space,.complexity,.particles,.breath,.pinkNoise,
      .brownNoise,.field,.width,.foundation,.subbass,.brightness;bounded(0;100));
if valid then . else error("invalid Claura setting") end
