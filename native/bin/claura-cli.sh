#!/usr/bin/env bash
set -eu
umask 077
SELF_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$SELF_DIR/_lib.sh"
export CLAUDE_PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-$(dirname "$SELF_DIR")}"
DATA=$(claura_data_dir)
export CLAUDE_PLUGIN_DATA="$DATA" CLAURA_DATA="$DATA"
CFG="$DATA/config.json"
PRESETS="$SELF_DIR/../Sources/ClauraKit/Presets"
fail() { jq -nc --arg error "$1" '{ok:false,error:$error}'; exit 1; }
[[ -e "$CFG" ]] || "$SELF_DIR/claura-bootstrap.sh"
mkdir -p "$DATA/saved" "$DATA/state"
engine="$SELF_DIR/claura-engine"
[[ -x "$engine" ]] || engine="$HOME/.local/bin/claura-engine"
valid_name() { [[ "$1" =~ ^[a-zA-Z0-9_-]{1,64}$ ]] || fail "invalid name"; }
preset() { case "$1" in earth|water|air|fire|space) ;; *) fail "unknown preset" ;; esac; }
read_config() {
  local base
  base=$(jq -er 'if type=="object" then .preset // "earth" else error("invalid config") end' "$1") || return 1
  case "$base" in earth|water|air|fire|space) ;; *) return 1 ;; esac
  jq -cs '.[0] + {engine:"mp3"} + .[1]' "$PRESETS/$base.json" "$1" | jq -ce -f "$SELF_DIR/settings.jq"
}
persist() {
  local tmp
  tmp=$(mktemp "$DATA/.config.XXXXXX")
  if ! jq -e -f "$SELF_DIR/settings.jq" <<<"$value" > "$tmp" 2>/dev/null; then
    rm -f "$tmp"
    fail "invalid setting or range"
  fi
  mv "$tmp" "$1"
}
sounds() {
  local f
  shopt -s nullglob
  for f in "$DATA"/sounds/*.mp3 "$CLAUDE_PLUGIN_ROOT"/audio/*.mp3; do basename "$f" .mp3; done
  if claura_resolve_sound birds >/dev/null; then echo birds; fi
}
value=$(read_config "$CFG") || fail "cannot read config.json"
old=$value
cmd=${1:-status}
key=${2:-}
arg=${3:-}
case "$cmd" in
 status) ;;
 on) value=$(jq '.enabled=true|.muted=false' <<<"$value") ;;
 off) value=$(jq '.enabled=false' <<<"$value") ;;
 mute) value=$(jq '.muted=true' <<<"$value") ;;
 mix)
    case "$key" in
      strings) i=0 ;; winds) i=1 ;; brass) i=2 ;; synth) i=3 ;;
      rain) i=4 ;; ocean) i=5 ;; wind) i=6 ;; *) fail "unknown family" ;;
    esac
    case "$arg" in
      voice) value=$(jq --argjson i "$i" --arg v "${4:-}" '.channels[$i].voice=$v' <<<"$value") ;;
      level|muted|color|swell|pan|octave|response)
        value=$(jq --argjson i "$i" --arg k "$arg" --argjson v "${4:-}" '.channels[$i][$k]=$v' <<<"$value" 2>/dev/null) || fail "invalid mix value" ;;
      *) fail "unknown channel control" ;;
    esac ;;
 regenerate) value=$(jq --argjson n "$((RANDOM*32768+RANDOM+1))" '.seed=$n | .seedPinned=false' <<<"$value") ;;
 save) valid_name "$key"; value=$(jq '.seedPinned=true' <<<"$value"); persist "$DATA/saved/$key.json" ;;
 load) valid_name "$key"; value=$(read_config "$DATA/saved/$key.json") || fail "invalid saved environment" ;;
 preview)
    preset "$key"
    [[ -x "$engine" ]] || fail "install claura-engine first"
    nohup "$engine" preview --preset "$key" --volume "$(jq -r .volume <<<"$value")" </dev/null >/dev/null 2>&1 &
    ;;
 set)
    case "$key" in
      preset) preset "$arg"
        value=$(jq -s '.[1] + (.[0]|{engine,mode,seed,seedPinned,volume,enabled,muted,sound,threshold,hysteresis,max_stale,stopVoice,stopLevel,inputVoice,inputLevel,permissionVoice,permissionLevel})' <(echo "$value") "$PRESETS/$arg.json") ;;
      engine|mode|sound|stopVoice|inputVoice|permissionVoice)
        if [[ "$key" == sound ]]; then
          sounds | grep -Fx -- "$arg" >/dev/null || fail "unknown sound"
        fi
        value=$(jq --arg k "$key" --arg v "$arg" '.[$k]=$v' <<<"$value") ;;
      stopLevel|inputLevel|permissionLevel|frequency|seed|maxVoices|volume|warmth|movement|depth|space|complexity|particles|breath|noise|pinkNoise|brownNoise|width|field|brightness|foundation|subbass|breathPeriodSeconds|evolutionSeconds|adaptiveIdleGain|fadeInSeconds|fadeOutSeconds|limiterEnabled|schumannModulation|harmonics)
        [[ "$key" != noise ]] || key=pinkNoise
        value=$(jq --arg k "$key" --argjson v "$arg" '.[$k]=$v | if $k=="seed" then .seedPinned=true else . end' <<<"$value" 2>/dev/null) || fail "invalid parameter" ;;
      *) fail "unknown parameter" ;;
    esac ;;
 *) fail "unknown command" ;;
esac
case "$cmd" in
 status|save|preview) ;;
 *)
    persist "$CFG"
    if jq -e '.engine=="mp3"' <<<"$old" >/dev/null; then claura_stop_player; fi
    if [[ -x "$engine" ]]; then "$engine" reload
    else "$SELF_DIR/send-event.pl" reload cli 0 2>/dev/null || true; fi
    ;;
esac
available=$(sounds | jq -R . | jq -sc unique)
legacy=false
if [[ -f "$DATA/.legacy-detected" && ! -f "$DATA/.legacy-cleared" ]]; then legacy=true; fi
jq -c --argjson a "$available" --argjson l "$legacy" --arg d "$DATA" --arg r "$CLAUDE_PLUGIN_ROOT" \
  '.+{ok:true,available_sounds:$a,legacy_detected:$l,data_dir:$d,plugin_root:$r}' <<<"$value"
