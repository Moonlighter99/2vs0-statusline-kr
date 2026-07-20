#!/bin/bash
[ "${CLAUDE_STATUSLINE_OFF}" = "1" ] && exit 0

# 2vs0 statusline-kr — context bar, 5H/7D/Fable quota, KRW session cost,
# effort badge, and a running-subagents (⚒) row for Claude Code.
# https://github.com/Moonlighter99/2vs0-statusline-kr
# Layout engine from https://github.com/jojo-dan/claude-code-statusline (MIT)

# --- Read settings.json ---
read -r FAST_MODE EFFORT_LEVEL SL_CTX SL_5H SL_7D SL_FB SL_BRANCH SL_AGENTS <<< "$(jq -r '[
  (.fastMode // false),
  (.effortLevel // "high"),
  (if .statusline.ctx == null then true else .statusline.ctx end),
  (if .statusline["5h"] == null then true else .statusline["5h"] end),
  (if .statusline["7d"] == null then true else .statusline["7d"] end),
  (if .statusline.fb == null then true else .statusline.fb end),
  (if .statusline.branch == null then true else .statusline.branch end),
  (if .statusline.agents == null then true else .statusline.agents end)
] | join(" ")' ~/.claude/settings.json 2>/dev/null || echo "false high true true true true true true")"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
input=$(cat)

# --- Live reasoning effort (input JSON is authoritative; falls back to settings.json) ---
# .effort.level values: low|medium|high|xhigh|max. Absent when model has no effort param.
# Note: ultracode is NOT a distinct level — it reports as xhigh (per Claude Code docs),
# so it cannot be auto-detected; opt-in via CLAUDE_SL_ULTRACODE=1 to badge it as "ultra".
EFFORT_LIVE=$(echo "$input" | jq -r '.effort.level // empty')
[ -n "$EFFORT_LIVE" ] && EFFORT_LEVEL="$EFFORT_LIVE"

# --- Session root (stable project directory) ---
SESSION_ROOT=$(echo "$input" | jq -r '.workspace.project_dir // empty')
[ -z "$SESSION_ROOT" ] && SESSION_ROOT=$(echo "$input" | jq -r '.workspace.current_dir // empty')
[ -z "$SESSION_ROOT" ] && SESSION_ROOT="$PWD"

# --- Extract project name ---
PROJECT_NAME=$(basename "$(git -C "$SESSION_ROOT" rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null)
[ -z "$PROJECT_NAME" ] && PROJECT_NAME=$(basename "$SESSION_ROOT")

# --- Responsive layout ---
W="${COLUMNS:-$(tput cols 2>/dev/null || echo 80)}"
if [ "$W" -ge 60 ]; then MODE=L BAR_W=15
elif [ "$W" -ge 40 ]; then MODE=M BAR_W=10
else MODE=S BAR_W=5; fi

# --- Session data ---
PCT=$(echo "$input" | jq -r '.context_window.used_percentage // 0' | cut -d. -f1)
CTX_SIZE=$(echo "$input" | jq -r '.context_window.context_window_size // 200000')
PCT=${PCT:-0}
CTX_SIZE=${CTX_SIZE:-200000}

USED_K=$(awk "BEGIN{printf \"%.0f\", ($PCT * $CTX_SIZE / 100) / 1000}")
TOTAL_K=$(awk "BEGIN{printf \"%.0f\", $CTX_SIZE / 1000}")

# --- Colors ---
# Avoid DIM (\033[2m) — dark gray is nearly invisible on some terminals.
RST='\033[0m'; BOLD='\033[1m'
GRN='\033[32m'; YLW='\033[33m'; RED='\033[31m'; CYN='\033[36m'; MGT='\033[35m'; BLU='\033[34m'; WHT='\033[97m'; LGN='\033[92m'; LYL='\033[93m'; BMG='\033[95m'; BCY='\033[96m'; BBL='\033[94m'

# --- Helpers ---

make_bar() {
  local pct=$1 color=$2 width=${3:-15}
  local f=$((pct * width / 100)); [ "$f" -gt "$width" ] && f=$width
  local e=$((width - f))
  # Build bars with a multibyte-safe loop (tr mangles multibyte glyphs byte-wise)
  local fill="" empty="" i
  for ((i=0; i<f; i++)); do fill="${fill}█"; done
  for ((i=0; i<e; i++)); do empty="${empty}░"; done
  printf '%b' "${color}${fill}${WHT}${empty}${RST}"
}

parse_iso_ts() {
  local dt="${1%%.*}"
  date -juf "%Y-%m-%dT%H:%M:%S" "$dt" "+%s" 2>/dev/null \
    || date -u -d "$1" "+%s" 2>/dev/null \
    || echo ""
}

time_remaining() {
  local reset_at="$1"
  [ -z "$reset_at" ] && return
  local ts
  ts=$(parse_iso_ts "$reset_at")
  [ -z "$ts" ] && return
  local diff=$(( ts - $(date +%s) ))
  [ "$diff" -le 0 ] && echo "now" && return
  local d=$((diff / 86400)) h=$(((diff % 86400) / 3600)) m=$(((diff % 3600) / 60))
  if [ "$d" -gt 0 ]; then echo "${d}d${h}h"
  elif [ "$h" -gt 0 ]; then echo "${h}h${m}m"
  else echo "${m}m"; fi
}

is_stale() {
  local reset_at="$1"
  [ -z "$reset_at" ] && return 1
  local ts
  ts=$(parse_iso_ts "$reset_at")
  [ -z "$ts" ] && return 1
  [ "$ts" -le "$(date +%s)" ]
}

chart_row() {
  local label="$1" pct="$2" color="$3" label_color="$4" suffix="$5"
  local lbl num
  lbl=$(printf '%-3s' "$label")
  num=$(printf '%3s' "$pct")
  printf '%b' "${BOLD}${label_color}${lbl}${RST} "
  make_bar "$pct" "$color" "$BAR_W"
  printf '%b' " ${color}${num}%${RST}"
  [ "$MODE" = "L" ] && [ -n "$suffix" ] && printf '%b' "  ${WHT}${suffix}${RST}"
  printf '\n'
}

# Shorten a model id/tier to the header's compact form: "claude-sonnet-5"→sonnet5,
# "claude-opus-4-8..."→opus4.8, bare tier "sonnet"→sonnet. Non-matches pass through.
short_model() {
  local ref="$1" base tail ver
  case "$ref" in
    *[Oo]pus*)   base="opus" ;;
    *[Ss]onnet*) base="sonnet" ;;
    *[Hh]aiku*)  base="haiku" ;;
    *[Ff]able*)  base="fable" ;;
    *) printf '%s' "$ref"; return ;;
  esac
  tail=$(printf '%s' "$ref" | sed -E 's/.*(opus|sonnet|haiku|fable)[^0-9]*//I')
  ver=$(printf '%s' "$tail" | grep -oE '^[0-9]{1,2}([-.][0-9]{1,2})?' | head -1 | tr '-' '.')
  printf '%s%s' "$base" "$ver"
}

# --- KRW helpers (ported from previous custom statusline) ---
fmt_krw() {
  awk "BEGIN{
    n=int($1); s=sprintf(\"%d\",n)
    r=\"\"; j=0
    for(i=length(s);i>=1;i--){
      r=substr(s,i,1) r; j++
      if(j%3==0 && i>1) r=\",\" r
    }
    print r
  }"
}

KRW_CACHE="$HOME/.claude/.krw_rate"
KRW_FALLBACK=1541
get_krw_rate() {
  local rate="" need_fetch=1
  if [ -f "$KRW_CACHE" ] && [ -z "$(find "$KRW_CACHE" -mtime +0 2>/dev/null)" ]; then
    need_fetch=0
  fi
  if [ "$need_fetch" -eq 0 ]; then
    rate=$(cat "$KRW_CACHE" 2>/dev/null)
    if ! awk "BEGIN{exit ((${rate:-0}+0) >= 500 && (${rate:-0}+0) <= 5000) ? 0 : 1}" 2>/dev/null; then
      rate=""
    fi
  fi
  if [ -z "$rate" ]; then
    local fetched
    fetched=$(curl -s --max-time 1 https://open.er-api.com/v6/latest/USD 2>/dev/null | jq -r '.rates.KRW // empty' 2>/dev/null)
    if [ -n "$fetched" ] && awk "BEGIN{exit (($fetched+0) >= 500 && ($fetched+0) <= 5000) ? 0 : 1}" 2>/dev/null; then
      rate=$(printf '%.0f' "$fetched")
      printf '%s' "$rate" > "$KRW_CACHE" 2>/dev/null
    else
      rate="$KRW_FALLBACK"
    fi
  fi
  printf '%s' "$rate"
}

# --- Git branch ---
BRANCH=$(git -C "$SESSION_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null)

# --- Context color ---
if [ "$PCT" -ge 90 ]; then CC="$RED"
elif [ "$PCT" -ge 70 ]; then CC="$YLW"
else CC="$CYN"; fi

# --- Quota (background fetch) ---
"$SCRIPT_DIR/fetch-usage.sh" 2>/dev/null &
CACHE="/tmp/claude-usage-cache.json"
H5=""; D7=""; FB=""
if [ -f "$CACHE" ]; then
  _H5_RAW=$(jq -r '.five_hour.utilization // empty' "$CACHE" 2>/dev/null | cut -d. -f1)
  _D7_RAW=$(jq -r '.seven_day.utilization // empty' "$CACHE" 2>/dev/null | cut -d. -f1)
  # Fable model-scoped weekly limit: only exposed via the .limits[] array
  # (scope.model.display_name == "Fable"), not as a top-level seven_day_* field.
  _FB_RAW=$(jq -r '[.limits[]? | select((.scope.model.display_name // "") | test("fable"; "i"))][0].percent // empty' "$CACHE" 2>/dev/null | cut -d. -f1)
  [[ "$_H5_RAW" =~ ^[0-9]+$ ]] && H5="$_H5_RAW"
  [[ "$_D7_RAW" =~ ^[0-9]+$ ]] && D7="$_D7_RAW"
  [[ "$_FB_RAW" =~ ^[0-9]+$ ]] && FB="$_FB_RAW"
  RESET_5H=$(jq -r '.five_hour.resets_at // empty' "$CACHE" 2>/dev/null)
  RESET_7D=$(jq -r '.seven_day.resets_at // empty' "$CACHE" 2>/dev/null)
  RESET_FB=$(jq -r '[.limits[]? | select((.scope.model.display_name // "") | test("fable"; "i"))][0].resets_at // empty' "$CACHE" 2>/dev/null)
  # Bar color tiers: <50 bright, 50–79 darker shade of the same hue, >=80 red
  if [ "$H5" -ge 80 ] 2>/dev/null; then H5C="$RED"; elif [ "$H5" -ge 50 ] 2>/dev/null; then H5C="$YLW"; else H5C="$LYL"; fi
  if [ "$D7" -ge 80 ] 2>/dev/null; then D7C="$RED"; elif [ "$D7" -ge 50 ] 2>/dev/null; then D7C="$GRN"; else D7C="$LGN"; fi
  if [ "$FB" -ge 80 ] 2>/dev/null; then FBC="$RED"; elif [ "$FB" -ge 50 ] 2>/dev/null; then FBC="$BLU"; else FBC="$BBL"; fi
  R5=$(time_remaining "$RESET_5H")
  R7=$(time_remaining "$RESET_7D")
  RFB=$(time_remaining "$RESET_FB")
fi

# --- Line 1: project + model + effort + ctx_size ---
CWD="${SESSION_ROOT/#$HOME/\~}"
MODEL_ID=$(echo "$input" | jq -r '.model.id // empty')

MODEL_REF="$MODEL_ID"
[ -z "$MODEL_REF" ] && MODEL_REF=$(echo "$input" | jq -r '.model.display_name // empty')
case "$MODEL_REF" in
  *[Oo]pus*)   MODEL_BASE="opus" ;;
  *[Ss]onnet*) MODEL_BASE="sonnet" ;;
  *[Hh]aiku*)  MODEL_BASE="haiku" ;;
  *[Ff]able*)  MODEL_BASE="fable" ;;
  *)           MODEL_BASE="$MODEL_REF" ;;
esac
# Extract version after the base name: "4-8"->"4.8", "5"->"5", drops trailing date.
MODEL_TAIL=$(printf '%s' "$MODEL_REF" | sed -E 's/.*(opus|sonnet|haiku|fable)[^0-9]*//I')
MODEL_VER=$(printf '%s' "$MODEL_TAIL" | grep -oE '^[0-9]{1,2}([-.][0-9]{1,2})?' | head -1 | tr '-' '.')
MODEL_SHORT="${MODEL_BASE}${MODEL_VER}"

CTX_LABEL="${TOTAL_K}k"
CWD_SHORT="${PROJECT_NAME:-$CWD}"

if [ "$MODE" = "L" ]; then
  printf '%b' "📂 ${BOLD}${CWD_SHORT}${RST}"
  [ -n "$MODEL_SHORT" ] && printf '%b' "  ${CYN}${MODEL_SHORT}${RST}"
  case "$EFFORT_LEVEL" in
    low)    printf '%b' " ${WHT}⚡lo${RST}" ;;
    medium) printf '%b' " ${WHT}⚡md${RST}" ;;
    high)   printf '%b' " ${WHT}⚡hi${RST}" ;;
    xhigh)  if [ "${CLAUDE_SL_ULTRACODE:-0}" = "1" ] || [ -f "$HOME/.claude/.sl-ultracode" ]; then
              printf '%b' " ${WHT}⚡ultra${RST}"
            else
              printf '%b' " ${WHT}⚡xhi${RST}"
            fi ;;
    max)    printf '%b' " ${WHT}⚡max${RST}" ;;
    *)      printf '%b' " ${WHT}⚡hi${RST}" ;;
  esac
  [ "$FAST_MODE" = "true" ] && printf '%b' " ${YLW}↯fast${RST}"
  printf '%b' " ${WHT}${CTX_LABEL}${RST}"
  printf '\n'
elif [ "$MODE" = "M" ]; then
  printf '%b' "📂 ${BOLD}${CWD_SHORT}${RST}\n"
else
  printf '%b' "📂 ${BOLD}${CWD_SHORT}${RST}\n"
fi

# --- Running subagents row (⚒): delegated agents — type·model·folder·task ---
# Source: <transcript_dir>/<session_id>/subagents/*.meta.json (agentType/description/
# model/toolUseId) + the agent's own jsonl (actual model, cwd). An agent counts as
# running while the parent transcript has no tool_result for its toolUseId; a 30-min
# mtime backstop sweeps leftovers whose result line never arrived (e.g. workflow spawns).
if [ "$SL_AGENTS" != "false" ] && [ "$MODE" != "S" ]; then
  TRANSCRIPT_PATH=$(echo "$input" | jq -r '.transcript_path // empty')
  AG_DIR="${TRANSCRIPT_PATH%.jsonl}/subagents"
  if [ -n "$TRANSCRIPT_PATH" ] && [ -d "$AG_DIR" ]; then
    AG_N=0; AG_CHIPS=""; AG_LIMIT=3; NOW_TS=$(date +%s)
    for ag_meta in "$AG_DIR"/*.meta.json; do
      [ -f "$ag_meta" ] || continue
      ag_id=$(jq -r '.toolUseId // empty' "$ag_meta" 2>/dev/null)
      [ -n "$ag_id" ] || continue
      # completed? two spawn styles leave different traces in the parent transcript:
      #  - sync spawn: the tool_result itself is the completion (any result line that
      #    is NOT the async launch ack means the agent is done)
      #  - async spawn: tool_result is only a launch ack ("Async agent launched…");
      #    completion arrives later as a <task-notification> carrying the agent id
      ag_res=$(grep -m1 "\"tool_use_id\":\"${ag_id}\"" "$TRANSCRIPT_PATH" 2>/dev/null)
      if [ -n "$ag_res" ] && [ "${ag_res#*Async agent launched}" = "$ag_res" ]; then continue; fi
      ag_name=$(basename "$ag_meta"); ag_name="${ag_name#agent-}"; ag_name="${ag_name%.meta.json}"
      grep -q "<task-id>${ag_name}</task-id>" "$TRANSCRIPT_PATH" 2>/dev/null && continue
      ag_jsonl="${ag_meta%.meta.json}.jsonl"
      ag_mt=$(stat -c %Y "$ag_jsonl" 2>/dev/null || stat -c %Y "$ag_meta" 2>/dev/null || echo 0)
      [ $(( NOW_TS - ag_mt )) -gt 1800 ] && continue
      AG_N=$((AG_N + 1))
      [ "$AG_N" -gt "$AG_LIMIT" ] && continue
      ag_type=$(jq -r '.agentType // "agent"' "$ag_meta" 2>/dev/null)
      ag_type="${ag_type%-purpose}"
      ag_model=""; ag_cwd=""
      if [ -f "$ag_jsonl" ]; then
        ag_model=$(tail -c 300000 "$ag_jsonl" 2>/dev/null | grep -o '"model":"[^"]*"' | tail -1 | cut -d'"' -f4)
        ag_cwd=$(head -1 "$ag_jsonl" 2>/dev/null | jq -r '.cwd // empty' 2>/dev/null)
      fi
      [ -z "$ag_model" ] && ag_model=$(jq -r '.model // empty' "$ag_meta" 2>/dev/null)
      [ -z "$ag_model" ] && ag_model="$MODEL_SHORT"
      ag_model=$(short_model "$ag_model")
      ag_fold=""
      [ -n "$ag_cwd" ] && [ "$ag_cwd" != "$SESSION_ROOT" ] && ag_fold="$(basename "$ag_cwd")"
      ag_desc=""
      if [ "$MODE" = "L" ]; then
        ag_desc=$(jq -r '.description // empty' "$ag_meta" 2>/dev/null)
        [ "${#ag_desc}" -gt 14 ] && ag_desc="${ag_desc:0:13}…"
        [ -n "$ag_desc" ] && ag_desc=" ${WHT}${ag_desc}${RST}"
      fi
      ag_chip="${BMG}${ag_type}${RST}${WHT}·${RST}${CYN}${ag_model}${RST}"
      [ -n "$ag_fold" ] && ag_chip="${ag_chip}${WHT}·${ag_fold}${RST}"
      ag_chip="${ag_chip}${ag_desc}"
      [ -n "$AG_CHIPS" ] && AG_CHIPS="${AG_CHIPS} ${WHT}┊${RST} "
      AG_CHIPS="${AG_CHIPS}${ag_chip}"
    done
    if [ "$AG_N" -gt 0 ]; then
      AG_EXTRA=""
      [ "$AG_N" -gt "$AG_LIMIT" ] && AG_EXTRA=" ${WHT}+$((AG_N - AG_LIMIT))${RST}"
      printf '%b' "${BOLD}${BMG}⚒${RST} ${BOLD}${WHT}${AG_N}${RST} ${AG_CHIPS}${AG_EXTRA}\n"
    fi
  fi
fi

# --- Chart rows ---
[ "$SL_CTX" != "false" ] && chart_row "CTX" "$PCT" "$CC" "$CYN" "${USED_K}k/${TOTAL_K}k"

if [ "$SL_5H" != "false" ] && [ -n "$H5" ]; then
  if is_stale "$RESET_5H"; then
    printf '%b' "${BOLD}${LYL}5H ${RST} ${YLW}⚠ stale${RST}\n"
  else
    chart_row "5H" "$H5" "$H5C" "$LYL" "${R5:+↻ ${R5}}"
  fi
fi
if [ "$SL_7D" != "false" ] && [ -n "$D7" ]; then
  if is_stale "$RESET_7D"; then
    printf '%b' "${BOLD}${LGN}7D ${RST} ${YLW}⚠ stale${RST}\n"
  else
    chart_row "7D" "$D7" "$D7C" "$LGN" "${R7:+↻ ${R7}}"
  fi
fi
# Fable weekly limit row — auto-hides when the account has no Fable-scoped limit
if [ "$SL_FB" != "false" ] && [ -n "$FB" ]; then
  if is_stale "$RESET_FB"; then
    printf '%b' "${BOLD}${BBL}FB ${RST} ${YLW}⚠ stale${RST}\n"
  else
    chart_row "FB" "$FB" "$FBC" "$BBL" "${RFB:+↻ ${RFB}}"
  fi
fi

# --- Cost row: session cost converted to KRW ---
COST_USD=$(echo "$input" | jq -r '.cost.total_cost_usd // 0')
if awk "BEGIN{exit !(($COST_USD+0) > 0)}" 2>/dev/null; then
  KRW_RATE=$(get_krw_rate)
  KRW_FMT=$(fmt_krw "$(awk "BEGIN{printf \"%.0f\", $COST_USD * $KRW_RATE}")")
  USD_FMT=$(awk "BEGIN{printf \"%.2f\", $COST_USD}")
  printf '%b' "${BOLD}💰${RST} ${BOLD}${BCY}₩${KRW_FMT}${RST} ${WHT}(\$${USD_FMT} · ${KRW_RATE}원)${RST}\n"
fi

# --- Phase + Branch row ---
if [ "$SL_BRANCH" != "false" ] && [ -n "$BRANCH" ]; then
  PHASE=""
  if [ -n "$SESSION_ROOT" ] && [ -f "${SESSION_ROOT}/.phase" ]; then
    PHASE=$(sed -n 's/.*"phase":"\([^"]*\)".*/\1/p' "${SESSION_ROOT}/.phase" 2>/dev/null)
  fi

  if [ -n "$PHASE" ]; then
    case "$PHASE" in
      done)    PHASE_CLR="${GRN}" ;;
      hotfix)  PHASE_CLR="${RED}" ;;
      *)       PHASE_CLR="${CYN}" ;;
    esac
    printf '%b' "${BOLD}${PHASE_CLR}${PHASE}${RST}  ${MGT}${BRANCH}${RST}\n"
  else
    printf '%b' "${MGT}${BRANCH}${RST}\n"
  fi
fi

exit 0
