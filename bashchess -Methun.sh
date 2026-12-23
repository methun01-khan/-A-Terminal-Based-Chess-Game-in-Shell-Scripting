#!/usr/bin/env bash
# bashchess.sh - two-player terminal chess. Requires Bash 4+.
#
# Board: B[0..63], index = rank*8 + file (0 = a1, 7 = h1, 63 = h8).
# Uppercase = White, lowercase = Black, "." = empty.
# Move:  "from:to:promo:flag"  flag: n normal, d double push, e en passant,
#        k / q castling.
# History: entry i is the position after i half-moves. PLY points at the current
# entry, TOP at the last one. Entries above PLY form the redo stack.

if ((BASH_VERSINFO[0] < 4)); then echo "Bash 4 or newer is required." >&2; exit 1; fi

# ---------------------------------------------------------------- 1. Data
FILES=abcdefgh
START_FEN="rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
declare -a B KN KG RAY LEGAL STATES MV SAN CW CB KEYS
declare -A KPOS CLK GLYPH NAME=([w]=White [b]=Black)
GLYPH=([K]=♚ [Q]=♛ [R]=♜ [B]=♝ [N]=♞ [P]=♟)
TURN=w CASTLE=- EP=-1 HALF=0 FULL=1 PLY=0 TOP=0
TC_MIN=10 INC=0 RESULT="" OVER="" CHECK=0 SEL=-1 MSG="" LAST_MS=0 ASCII=0 LIVE=0
START="$START_FEN"

# Precompute knight, king and sliding-ray targets for every square.
init_tables() {
  local s f r d df dr nf nr k
  local dirs=("0 1" "0 -1" "1 0" "-1 0" "1 1" "-1 1" "1 -1" "-1 -1")
  local jumps=("1 2" "2 1" "2 -1" "1 -2" "-1 -2" "-2 -1" "-2 1" "-1 2")
  for ((s = 0; s < 64; s++)); do
    f=$((s % 8)) r=$((s / 8)) KN[s]="" KG[s]=""
    for k in "${jumps[@]}"; do
      nf=$((f + ${k% *})) nr=$((r + ${k#* }))
      ((nf >= 0 && nf < 8 && nr >= 0 && nr < 8)) && KN[s]+="$((nr * 8 + nf)) "
    done
    for ((d = 0; d < 8; d++)); do
      df=${dirs[d]% *} dr=${dirs[d]#* } nf=$((f + df)) nr=$((r + dr))
      RAY[s * 8 + d]=""
      ((nf >= 0 && nf < 8 && nr >= 0 && nr < 8)) && KG[s]+="$((nr * 8 + nf)) "
      while ((nf >= 0 && nf < 8 && nr >= 0 && nr < 8)); do
        RAY[s * 8 + d]+="$((nr * 8 + nf)) "
        ((nf += df, nr += dr))
      done
    done
  done
}

# ---------------------------------------------------------------- 2. Board
sq_name() { SQN=${FILES:$(($1 % 8)):1}$(($1 / 8 + 1)); }
sq_index() { local f=${FILES%%"${1:0:1}"*}; SQI=$(((${1:1:1} - 1) * 8 + ${#f})); }
color_of() { case $1 in [PNBRQK]) COL=w ;; [pnbrqk]) COL=b ;; *) COL=- ;; esac; }
find_kings() {
  local i
  for ((i = 0; i < 64; i++)); do
    case ${B[i]} in K) KPOS[w]=$i ;; k) KPOS[b]=$i ;; esac
  done
}

# Load a FEN position. Returns 1 (position undefined) if it is invalid.
set_fen() {
  local placement side castle ep half full extra ranks row c i r f nK=0 nk=0
  read -r placement side castle ep half full extra <<<"$1"
  [[ -z $extra && $side == [wb] && $castle =~ ^(-|K?Q?k?q?)$ && -n $castle ]] || return 1
  [[ $ep =~ ^(-|[a-h][36])$ && $half =~ ^[0-9]{1,4}$ && $full =~ ^[0-9]{1,5}$ ]] || return 1
  [[ $placement =~ ^[pnbrqkPNBRQK1-8/]{15,80}$ ]] || return 1
  IFS=/ read -ra ranks <<<"$placement"
  ((${#ranks[@]} == 8)) || return 1
  for ((i = 0; i < 64; i++)); do B[i]=.; done
  for ((r = 0; r < 8; r++)); do
    row=${ranks[7 - r]} f=0
    for ((i = 0; i < ${#row}; i++)); do
      c=${row:i:1}
      if [[ $c == [1-8] ]]; then ((f += c)); continue; fi
      ((f < 8)) || return 1
      [[ $c == [Pp] ]] && ((r == 0 || r == 7)) && return 1
      [[ $c == K ]] && ((nK++))
      [[ $c == k ]] && ((nk++))
      B[r * 8 + f]=$c
      ((f++))
    done
    ((f == 8)) || return 1
  done
  ((nK == 1 && nk == 1)) || return 1
  TURN=$side HALF=$((10#$half)) FULL=$((10#$full)) EP=-1
  # Keep only castling rights that match the piece placement.
  [[ ${B[4]} == K && ${B[7]} == R ]] || castle=${castle/K/}
  [[ ${B[4]} == K && ${B[0]} == R ]] || castle=${castle/Q/}
  [[ ${B[60]} == k && ${B[63]} == r ]] || castle=${castle/k/}
  [[ ${B[60]} == k && ${B[56]} == r ]] || castle=${castle/q/}
  CASTLE=${castle:--}
  if [[ $ep != - ]]; then
    sq_index "$ep"
    if [[ $TURN == w && $ep == ?6 && ${B[SQI - 8]} == p && ${B[SQI]} == . ]]; then EP=$SQI; fi
    if [[ $TURN == b && $ep == ?3 && ${B[SQI + 8]} == P && ${B[SQI]} == . ]]; then EP=$SQI; fi
  fi
  find_kings
  local other=b
  [[ $TURN == b ]] && other=w
  ! attacked "${KPOS[$other]}" "$TURN"
}

# ---------------------------------------------------------------- 6. Attack detection
# attacked SQUARE COLOR: true if COLOR attacks SQUARE.
attacked() {
  local s=$1 f=$(($1 % 8)) t d p P=P N=N K=K R=R Bi=B Q=Q
  if [[ $2 == w ]]; then
    ((s >= 8 && f > 0)) && [[ ${B[s - 9]} == P ]] && return 0
    ((s >= 8 && f < 7)) && [[ ${B[s - 7]} == P ]] && return 0
  else
    ((s < 56 && f > 0)) && [[ ${B[s + 7]} == p ]] && return 0
    ((s < 56 && f < 7)) && [[ ${B[s + 9]} == p ]] && return 0
    N=n K=k R=r Bi=b Q=q
  fi
  for t in ${KN[s]}; do [[ ${B[t]} == "$N" ]] && return 0; done
  for t in ${KG[s]}; do [[ ${B[t]} == "$K" ]] && return 0; done
  for ((d = 0; d < 8; d++)); do
    for t in ${RAY[s * 8 + d]}; do
      p=${B[t]}
      [[ $p == . ]] && continue
      [[ $p == "$Q" ]] && return 0
      if ((d < 4)); then [[ $p == "$R" ]] && return 0
      else [[ $p == "$Bi" ]] && return 0; fi
      break
    done
  done
  return 1
}
in_check() { local o=b; [[ $1 == b ]] && o=w; attacked "${KPOS[$1]}" "$o"; }

# ---------------------------------------------------------------- 4/5. Move generation
# add FROM TO FLAG: keep the move only if it does not leave our king attacked.
add() {
  local from=$1 to=$2 fl=$3 p=${B[$1]} cap=${B[$2]} es=-1 ep="" k=${KPOS[$TURN]} ok=1 x
  B[to]=$p B[from]=.
  if [[ $fl == e ]]; then
    es=$((to - fwd)) ep=${B[es]} B[es]=.
  fi
  [[ $p == [Kk] ]] && k=$to
  attacked "$k" "$OPP" && ok=0
  B[from]=$p B[to]=$cap
  ((es >= 0)) && B[es]=$ep
  ((ok)) || return 0
  if [[ $p == [Pp] ]] && ((to > 55 || to < 8)); then
    for x in q r b n; do LEGAL+=("$from:$to:$x:$fl"); done
  else
    LEGAL+=("$from:$to::$fl")
  fi
}

# Fill LEGAL with every legal move for the side to move.
gen() {
  local s p t d f r fwd start first last
  LEGAL=()
  OPP=b fwd=8 start=1
  [[ $TURN == b ]] && OPP=w fwd=-8 start=6
  for ((s = 0; s < 64; s++)); do
    p=${B[s]}
    color_of "$p"
    [[ $COL == "$TURN" ]] || continue
    case ${p^^} in
      P)
        f=$((s % 8)) r=$((s / 8)) t=$((s + fwd))
        if [[ ${B[t]} == . ]]; then
          add "$s" "$t" n
          ((r == start)) && [[ ${B[t + fwd]} == . ]] && add "$s" $((t + fwd)) d
        fi
        for d in -1 1; do
          ((f + d >= 0 && f + d < 8)) || continue
          color_of "${B[t + d]}"
          if [[ $COL == "$OPP" ]]; then add "$s" $((t + d)) n
          elif ((t + d == EP)); then add "$s" $((t + d)) e; fi
        done ;;
      N | K)
        local list=${KN[s]}
        [[ ${p^^} == K ]] && list=${KG[s]}
        for t in $list; do
          color_of "${B[t]}"
          [[ $COL == "$TURN" ]] || add "$s" "$t" n
        done
        [[ ${p^^} == K ]] && gen_castling ;;
      *)
        first=0 last=7
        [[ ${p^^} == R ]] && last=3
        [[ ${p^^} == B ]] && first=4
        for ((d = first; d <= last; d++)); do
          for t in ${RAY[s * 8 + d]}; do
            color_of "${B[t]}"
            [[ $COL == "$TURN" ]] && break
            add "$s" "$t" n
            [[ $COL == - ]] || break
          done
        done ;;
    esac
  done
}

# ---------------------------------------------------------------- 7. Special rules
# The king may not castle out of, through, or into check.
gen_castling() {
  local base=0 ks=K qs=Q rook=R
  [[ $TURN == b ]] && base=56 ks=k qs=q rook=r
  ((KPOS[$TURN] == base + 4)) || return 0
  [[ $CASTLE == *[$ks$qs]* ]] || return 0
  attacked $((base + 4)) "$OPP" && return 0
  if [[ $CASTLE == *$ks* && ${B[base + 7]} == "$rook" && ${B[base + 5]}${B[base + 6]} == .. ]] &&
    ! attacked $((base + 5)) "$OPP" && ! attacked $((base + 6)) "$OPP"; then
    LEGAL+=("$((base + 4)):$((base + 6))::k")
  fi
  if [[ $CASTLE == *$qs* && ${B[base]} == "$rook" && ${B[base + 1]}${B[base + 2]}${B[base + 3]} == ... ]] &&
    ! attacked $((base + 3)) "$OPP" && ! attacked $((base + 2)) "$OPP"; then
    LEGAL+=("$((base + 4)):$((base + 2))::q")
  fi
}

# ---------------------------------------------------------------- 8. Move execution
unpack() {
  local r=${1#*:}
  M_FROM=${1%%:*} M_TO=${r%%:*}
  r=${r#*:}
  M_PROMO=${r%%:*} M_FLAG=${r#*:}
}

apply_move() {
  unpack "$1"
  local p=${B[M_FROM]} cap=${B[M_TO]} s
  if [[ $p == [Pp] || $cap != . ]]; then HALF=0; else ((HALF++)); fi
  B[M_TO]=$p B[M_FROM]=. EP=-1
  case $M_FLAG in
    d) EP=$(((M_FROM + M_TO) / 2)) ;;
    e) if [[ $TURN == w ]]; then B[M_TO - 8]=.; else B[M_TO + 8]=.; fi ;;
    k) B[M_TO - 1]=${B[M_TO + 1]} B[M_TO + 1]=. ;;
    q) B[M_TO + 1]=${B[M_TO - 2]} B[M_TO - 2]=. ;;
  esac
  if [[ -n $M_PROMO ]]; then
    if [[ $TURN == w ]]; then B[M_TO]=${M_PROMO^^}; else B[M_TO]=$M_PROMO; fi
  fi
  [[ $p == [Kk] ]] && KPOS[$TURN]=$M_TO
  # A move from or to a home square removes the related castling right.
  for s in "$M_FROM" "$M_TO"; do
    case $s in
      4) CASTLE=${CASTLE/K/} CASTLE=${CASTLE/Q/} ;;
      60) CASTLE=${CASTLE/k/} CASTLE=${CASTLE/q/} ;;
      7) CASTLE=${CASTLE/K/} ;;
      0) CASTLE=${CASTLE/Q/} ;;
      63) CASTLE=${CASTLE/k/} ;;
      56) CASTLE=${CASTLE/q/} ;;
    esac
  done
  CASTLE=${CASTLE:--}
  if [[ $TURN == w ]]; then TURN=b; else TURN=w; ((FULL++)); fi
}

# Standard Algebraic Notation for a legal move; also plays the move.
play_with_san() {
  local m=$1 o p san="" other from to amb=0 same_f=0 same_r=0 cap
  unpack "$m"
  from=$M_FROM to=$M_TO p=${B[M_FROM]} cap=${B[M_TO]}
  if [[ $M_FLAG == k ]]; then san=O-O
  elif [[ $M_FLAG == q ]]; then san=O-O-O
  else
    if [[ $p == [Pp] ]]; then
      [[ $cap != . || $M_FLAG == e ]] && san="${FILES:$((from % 8)):1}x"
    else
      san=${p^^}
      for other in "${LEGAL[@]}"; do
        o=${other%%:*}
        unpack "$other"
        ((M_TO == to && o != from)) && [[ ${B[o]} == "$p" ]] || continue
        amb=1
        ((o % 8 == from % 8)) && same_f=1
        ((o / 8 == from / 8)) && same_r=1
      done
      if ((amb)); then
        sq_name "$from"
        if ((!same_f)); then san+=${SQN:0:1}
        elif ((!same_r)); then san+=${SQN:1:1}
        else san+=$SQN; fi
      fi
      [[ $cap != . ]] && san+=x
    fi
    sq_name "$to"
    san+=$SQN
    unpack "$m"
    [[ -n $M_PROMO ]] && san+="=${M_PROMO^^}"
  fi
  apply_move "$m"
  if in_check "$TURN"; then
    gen
    if ((${#LEGAL[@]})); then san+=+; else san+="#"; fi
  fi
  LAST_SAN=$san
}

# ---------------------------------------------------------------- 9/10. Status and draws
insufficient_material() {
  local i knights=0 light=0 dark=0
  for ((i = 0; i < 64; i++)); do
    case ${B[i]} in
      [PpRrQq]) return 1 ;;
      [Nn]) ((knights++)) ;;
      [Bb]) if (((i % 8 + i / 8) % 2)); then light=1; else dark=1; fi ;;
    esac
  done
  # Bare kings, a single knight, or only bishops on one square colour.
  ((knights + light + dark == 0)) && return 0
  ((knights == 1 && light + dark == 0)) && return 0
  ((knights == 0 && light + dark == 1))
}

repetitions() {
  local i
  REPS=0
  for ((i = 0; i <= PLY; i++)); do [[ ${KEYS[i]} == "${KEYS[PLY]}" ]] && ((REPS++)); done
}

# Set CHECK and OVER from the position, history and any manual result.
evaluate() {
  local m n=0 ep=-
  gen
  CHECK=0 OVER=""
  in_check "$TURN" && CHECK=1
  for m in "${LEGAL[@]}"; do [[ $m == *:e ]] && ep=$EP; done
  local board
  printf -v board '%s' "${B[@]}"
  KEYS[PLY]="$board $TURN $CASTLE $ep"
  repetitions
  local winner=Black loser=White
  [[ $TURN == b ]] && winner=White loser=Black
  if ((${#LEGAL[@]} == 0)); then
    if ((CHECK)); then OVER="Checkmate. $winner wins."; else OVER="Draw by stalemate."; fi
  elif insufficient_material; then OVER="Draw: insufficient material."
  elif ((REPS >= 5)); then OVER="Draw: fivefold repetition."
  elif ((HALF >= 150)); then OVER="Draw: 75-move rule."
  else
    case $RESULT in
      resign-w) OVER="White resigned. Black wins." ;;
      resign-b) OVER="Black resigned. White wins." ;;
      flag-w) flag_message w ;;
      flag-b) flag_message b ;;
      claim) claimable && OVER="Draw claimed: $CLAIM." ;;
    esac
  fi
}

claimable() {
  repetitions
  CLAIM=""
  ((REPS >= 3)) && CLAIM="threefold repetition"
  ((HALF >= 100)) && CLAIM="fifty-move rule"
  [[ -n $CLAIM ]]
}

# On time-out the opponent wins, unless they have too little material to mate.
# (Covers a lone king, and a single minor piece against a bare king.)
flag_message() {
  local i mine="" theirs=""
  for ((i = 0; i < 64; i++)); do
    color_of "${B[i]}"
    [[ $COL == - || ${B[i]} == [Kk] ]] && continue
    if [[ $COL == "$1" ]]; then mine+=${B[i]}; else theirs+=${B[i]}; fi
  done
  local o=b
  [[ $1 == b ]] && o=w
  if [[ -z $theirs || (-z $mine && $theirs == [NnBb]) ]]; then
    OVER="${NAME[$1]} ran out of time. Draw: ${NAME[$o]} cannot mate."
  else
    OVER="${NAME[$1]} ran out of time. ${NAME[$o]} wins."
  fi
}

# ---------------------------------------------------------------- 13. Clock
now_ms() {
  if [[ -n ${EPOCHREALTIME-} ]]; then
    local t=${EPOCHREALTIME//[!0-9]/}
    NOW=$((10#$t / 1000))
  else
    NOW=$((SECONDS * 1000)) # Bash 4: one-second resolution
  fi
}

# Charge elapsed time to the side to move. Returns 1 when the flag falls now.
tick() {
  now_ms
  local used=$((NOW - LAST_MS))
  LAST_MS=$NOW
  [[ -z $OVER ]] && ((TC_MIN > 0)) || return 0
  CLK[$TURN]=$((CLK[$TURN] - used))
  ((CLK[$TURN] > 0)) && return 0
  CLK[$TURN]=0 RESULT=flag-$TURN SEL=-1
  flag_message "$TURN"
  return 1
}

fmt_time() {
  if ((TC_MIN == 0)); then T="--:--"; return; fi
  local s=$((($1 + 999) / 1000))
  printf -v T '%02d:%02d' $((s / 60)) $((s % 60))
}
clock_text() {
  local w b mw=" " mb=" "
  fmt_time "${CLK[w]}"; w=$T
  fmt_time "${CLK[b]}"; b=$T
  if [[ $TURN == w ]]; then mw=">"; else mb=">"; fi
  CLOCKS="$mw White $w    $mb Black $b    (+${INC}s)"
}

# ---------------------------------------------------------------- 11/12. History, undo, redo
snapshot() {
  local board
  printf -v board '%s' "${B[@]}"
  STATES[PLY]="$board $TURN $CASTLE $EP $HALF $FULL"
  CW[PLY]=${CLK[w]} CB[PLY]=${CLK[b]}
}

restore() {
  local board i
  read -r board TURN CASTLE EP HALF FULL <<<"${STATES[PLY]}"
  for ((i = 0; i < 64; i++)); do B[i]=${board:i:1}; done
  CLK[w]=${CW[PLY]} CLK[b]=${CB[PLY]}
  find_kings
  RESULT="" SEL=-1
  evaluate
  now_ms
  LAST_MS=$NOW
}

undo_move() {
  ((PLY > 0)) || { MSG="Nothing to undo."; return 1; }
  ((PLY--))
  restore
  MSG="Undid ${SAN[PLY + 1]}."
}
redo_move() {
  ((PLY < TOP)) || { MSG="Nothing to redo."; return 1; }
  ((PLY++))
  restore
  MSG="Redid ${SAN[PLY]}."
}

# Play a move from LEGAL and push it on the history (drops any redo entries).
commit() {
  local mover=$TURN
  unpack "$1"
  sq_name "$M_FROM"
  local uci=$SQN
  sq_name "$M_TO"
  uci+=$SQN$M_PROMO
  play_with_san "$1"
  ((TC_MIN > 0)) && CLK[$mover]=$((CLK[$mover] + INC * 1000))
  ((PLY++))
  TOP=$PLY MV[PLY]=$uci SAN[PLY]=$LAST_SAN RESULT="" SEL=-1
  snapshot
  evaluate
}

# find_move UCI: set FOUND to the matching legal move.
find_move() {
  local from to m
  sq_index "${1:0:2}"; from=$SQI
  sq_index "${1:2:2}"; to=$SQI
  for m in "${LEGAL[@]}"; do
    [[ $m == "$from:$to:${1:4:1}:"? ]] && { FOUND=$m; return 0; }
  done
  return 1
}

history_lines() {
  local i b t c e h num
  HIST=()
  for ((i = 1; i <= PLY; i++)); do
    read -r b t c e h num <<<"${STATES[i - 1]}"
    if [[ $t == w ]]; then HIST+=("$num. ${SAN[i]}")
    elif ((i == 1)); then HIST+=("$num... ${SAN[i]}")
    else HIST[${#HIST[@]} - 1]+="  ${SAN[i]}"; fi
  done
}

# ---------------------------------------------------------------- 1. Initialisation
# new_game [FEN]
new_game() {
  START=${1:-$START_FEN}
  set_fen "$START" || return 1
  PLY=0 TOP=0 RESULT="" SEL=-1 MSG="" STATES=() MV=() SAN=() CW=() CB=() KEYS=()
  CLK[w]=$((TC_MIN * 60000)) CLK[b]=$((TC_MIN * 60000))
  snapshot
  evaluate
  now_ms
  LAST_MS=$NOW
}

# ---------------------------------------------------------------- 14. Save and load
save_game() {
  local file=$1 tmp i
  tick
  tmp=$(mktemp "${file}.XXXXXX" 2>/dev/null) || { MSG="Cannot write to $file."; return 1; }
  {
    echo "BASHCHESS 1"
    echo "fen $START"
    echo "control $TC_MIN $INC"
    echo "start ${CW[0]} ${CB[0]}"
    for ((i = 1; i <= TOP; i++)); do echo "move ${MV[i]} ${CW[i]} ${CB[i]}"; done
    echo "ply $PLY"
    echo "clock ${CLK[w]} ${CLK[b]}"
    echo "result ${RESULT:-none}"
    echo "end"
  } >"$tmp" && mv -f -- "$tmp" "$file" || { rm -f -- "$tmp"; MSG="Save failed."; return 1; }
  MSG="Game saved to $file."
}

# Rebuild the game by replaying every move, so an illegal or damaged record is
# rejected. Reads the global array L. Returns 1 on the first problem.
replay() {
  local num='^[0-9]{1,9}$' n=1 key a b c extra want
  [[ ${L[0]} == "BASHCHESS 1" && ${L[1]} == "fen "* ]] || return 1
  read -r key a b extra <<<"${L[2]}"
  [[ $key == control && $a =~ $num && $b =~ $num && -z $extra ]] || return 1
  TC_MIN=$((10#$a)) INC=$((10#$b))
  ((TC_MIN <= 600 && INC <= 600)) || return 1
  new_game "${L[1]#fen }" || return 1
  read -r key a b extra <<<"${L[3]}"
  [[ $key == start && $a =~ $num && $b =~ $num && -z $extra ]] || return 1
  CW[0]=$((10#$a)) CB[0]=$((10#$b))
  for ((n = 4; n < ${#L[@]}; n++)); do
    read -r key a b c extra <<<"${L[n]}"
    [[ $key == move ]] || break
    [[ $a =~ ^([a-h][1-8]){2}[qrbn]?$ && $b =~ $num && $c =~ $num && -z $extra ]] || return 1
    [[ -z $OVER ]] && find_move "$a" || return 1
    commit "$FOUND"
    CW[PLY]=$((10#$b)) CB[PLY]=$((10#$c))
  done
  read -r key a extra <<<"${L[n]}"
  [[ $key == ply && $a =~ $num && -z $extra ]] && ((10#$a <= TOP)) || return 1
  want=$((10#$a))
  read -r key a b extra <<<"${L[n + 1]}"
  [[ $key == clock && $a =~ $num && $b =~ $num && -z $extra ]] || return 1
  PLY=$want
  restore
  CLK[w]=$((10#$a)) CLK[b]=$((10#$b))
  read -r key c extra <<<"${L[n + 2]}"
  [[ $key == result && $c =~ ^(none|resign-[wb]|flag-[wb]|claim)$ && -z $extra ]] || return 1
  [[ ${L[n + 3]-} == end ]] || return 1
  [[ $c == none ]] || RESULT=$c
  evaluate
}

load_game() {
  local file=$1
  local -a L
  [[ -f $file && -r $file ]] || { MSG="No readable save file: $file"; return 1; }
  (($(wc -c <"$file") <= 600000)) || { MSG="Save file is too large."; return 1; }
  mapfile -t L <"$file"
  # Validate in a subshell first so a bad file cannot damage the current game.
  MSG="Checking save file..."
  if ! (replay) >/dev/null 2>&1; then
    MSG="Invalid or corrupted save file: $file"
    return 1
  fi
  replay
  now_ms
  LAST_MS=$NOW
  MSG="Game loaded from $file."
}

# ---------------------------------------------------------------- 3. Rendering
render() {
  local r f s p bg fg ch m last_from=-1 last_to=-1 side
  local -A dest=()
  if ((SEL >= 0)); then
    for m in "${LEGAL[@]}"; do unpack "$m"; ((M_FROM == SEL)) && dest[$M_TO]=1; done
  fi
  if ((PLY > 0)); then
    sq_index "${MV[PLY]:0:2}"; last_from=$SQI
    sq_index "${MV[PLY]:2:2}"; last_to=$SQI
  fi
  history_lines
  local first=$((${#HIST[@]} > 8 ? ${#HIST[@]} - 8 : 0))
  clock_text
  printf '\e[H\e[2J  BASH CHESS\n%s\n\n     a  b  c  d  e  f  g  h\n' "$CLOCKS"
  for ((r = 7; r >= 0; r--)); do
    printf '  %d ' $((r + 1))
    for ((f = 0; f < 8; f++)); do
      s=$((r * 8 + f)) p=${B[r * 8 + f]}
      if (((r + f) % 2)); then bg=180; else bg=137; fi
      ((s == last_from || s == last_to)) && bg=110
      ((CHECK && s == KPOS[$TURN])) && bg=160
      [[ -n ${dest[$s]-} ]] && bg=71
      ((s == SEL)) && bg=220
      color_of "$p"
      fg=16
      [[ $COL == w ]] && fg=231
      if [[ $p == . ]]; then
        ch=" "
        [[ -n ${dest[$s]-} ]] && ch="*"
      elif ((ASCII)); then ch=$p
      else ch=${GLYPH[${p^^}]}; fi
      printf '\e[48;5;%d;38;5;%d;1m %s \e[0m' "$bg" "$fg" "$ch"
    done
    side=${HIST[first + 7 - r]-}
    printf ' %d   %s\n' $((r + 1)) "$side"
  done
  printf '     a  b  c  d  e  f  g  h\n\n'
  if [[ -n $OVER ]]; then
    printf '  GAME OVER: %s  (new, undo, load, quit)\n' "$OVER"
  else
    printf '  %s to move.' "${NAME[$TURN]}"
    ((CHECK)) && printf '  CHECK!'
    claimable && printf '  (%s: type "draw" to claim)' "$CLAIM"
    printf '\n'
  fi
  printf '  %s\n' "$MSG"
}

# ---------------------------------------------------------------- 15. Input
# read_line PROMPT: read into LINE while the clock runs.
# Returns 1 if a flag falls while waiting.
read_line() {
  local c rc shown=$CLOCKS
  LINE=""
  printf '%s' "$1"
  while true; do
    c=""
    IFS= read -rsn1 -t 0.2 c
    rc=$?
    tick || return 1
    if ((rc == 0)); then
      case $c in
        "") printf '\n'; return 0 ;;
        $'\177' | $'\b') [[ -n $LINE ]] && { LINE=${LINE%?}; printf '\b \b'; } ;;
        $'\e') IFS= read -rsn5 -t 0.01 c ;; # swallow arrow keys
        [[:print:]]) ((${#LINE} < 200)) && { LINE+=$c; printf '%s' "$c"; } ;;
      esac
    elif ((rc <= 128)); then
      printf '\n'; exit 0 # end of input
    fi
    clock_text
    if ((LIVE)) && [[ $CLOCKS != "$shown" ]]; then
      shown=$CLOCKS
      printf '\e7\e[2;1H\e[2K%s\e8' "$CLOCKS"
    fi
  done
}

confirm() {
  read_line "  $1 (y/n): " || return 1
  [[ ${LINE,,} == y || ${LINE,,} == yes ]]
}

# Ask for the time control. The clock is not running here.
setup_clock() {
  local saved=$OVER LIVE=0
  OVER=setup
  while true; do
    read_line "  Minutes per side, 0 = untimed [10]: "
    [[ -z $LINE ]] && LINE=10
    [[ $LINE =~ ^[0-9]{1,3}$ ]] && ((10#$LINE <= 600)) && break
    echo "  Enter a whole number from 0 to 600."
  done
  TC_MIN=$((10#$LINE))
  while true; do
    read_line "  Increment in seconds [0]: "
    [[ -z $LINE ]] && LINE=0
    [[ $LINE =~ ^[0-9]{1,3}$ ]] && ((10#$LINE <= 600)) && break
    echo "  Enter a whole number from 0 to 600."
  done
  INC=$((10#$LINE)) OVER=$saved
}

show_help() {
  local LIVE=0
  printf '\e[H\e[2J'
  cat <<'EOF'
  COMMANDS
    e2 e4  or  e2e4   move a piece
    e2                select a piece and show its legal moves (then type e4)
    e7e8q             promote directly (q, r, b, n)
    O-O is played as the king move: e1g1 / e1c1 / e8g8 / e8c8
    undo, redo        step back or forward
    history           list all moves
    draw              claim threefold repetition or the fifty-move rule
    save [file]       save (default: bashchess.sav)
    load [file]       load
    new, resign, help, quit
  Colours: yellow = selected, green = legal, blue = last move, red = check.

EOF
  read_line "  Press Enter to return. "
}

# try_move FROMTO[PROMO]
try_move() {
  local mv=$1 ply=$PLY
  [[ -z $OVER ]] || { MSG="The game is over. Use new, undo or load."; return; }
  if ! find_move "$mv"; then
    if ((${#mv} == 4)) && find_move "${mv}q"; then
      while true; do
        read_line "  Promote to (q, r, b, n; c cancels): " || return
        LINE=${LINE,,}
        [[ $LINE == c ]] && { MSG="Move cancelled."; return; }
        [[ $LINE == [qrbn] ]] && break
      done
      find_move "$mv$LINE"
    else
      sq_index "${mv:0:2}"
      color_of "${B[SQI]}"
      if [[ $COL == - ]]; then MSG="Illegal move: ${mv:0:2} is empty."
      elif [[ $COL != "$TURN" ]]; then MSG="Illegal move: that is not your piece."
      elif ((CHECK)); then MSG="Illegal move: you must get out of check."
      else MSG="Illegal move: $mv (blocked, wrong pattern, or exposes your king)."; fi
      return
    fi
  fi
  tick || return # time may have run out before Enter was processed
  commit "$FOUND"
  MSG="Played ${SAN[ply + 1]}."
}

handle() {
  local line=$1 cmd arg low i
  read -r cmd arg <<<"$line"
  cmd=${cmd,,} low=${line,,}
  MSG=""
  if [[ $low =~ ^\ *([a-h][1-8])\ *-?\ *([a-h][1-8])\ *=?([qrbn])?\ *$ ]]; then
    try_move "${BASH_REMATCH[1]}${BASH_REMATCH[2]}${BASH_REMATCH[3]}"
    return
  fi
  if [[ $cmd =~ ^[a-h][1-8]$ && -z $arg ]]; then
    [[ -z $OVER ]] || { MSG="The game is over."; return; }
    sq_index "$cmd"
    color_of "${B[SQI]}"
    if [[ $COL == "$TURN" ]]; then
      SEL=$SQI MSG="Selected $cmd. Type a destination."
      local m found=0
      for m in "${LEGAL[@]}"; do [[ $m == "$SQI":* ]] && found=1; done
      ((found)) || MSG="$cmd has no legal moves."
    elif ((SEL >= 0)); then
      sq_name "$SEL"
      try_move "$SQN$cmd"
    else
      MSG="Select one of your own pieces."
    fi
    return
  fi
  case $cmd in
    "") SEL=-1 ;;
    undo) undo_move ;;
    redo) redo_move ;;
    history)
      local LIVE=0
      history_lines
      printf '\e[H\e[2J  MOVE HISTORY\n'
      if ((${#HIST[@]})); then printf '  %s\n' "${HIST[@]}"; else echo "  No moves yet."; fi
      read_line "  Press Enter to return. " ;;
    draw)
      if [[ -z $OVER ]] && claimable; then RESULT=claim; evaluate
      else MSG="No draw can be claimed now."; fi ;;
    save)
      arg=${arg:-bashchess.sav}
      if [[ -e $arg ]] && ! confirm "Overwrite $arg?"; then MSG="Not saved."
      else save_game "$arg"; fi ;;
    load)
      confirm "Discard the current game and load?" && load_game "${arg:-bashchess.sav}" ;;
    new)
      if confirm "Start a new game?"; then
        setup_clock
        new_game
      fi ;;
    resign)
      if [[ -n $OVER ]]; then MSG="The game is already over."
      elif confirm "${NAME[$TURN]}, resign?"; then
        # The flag may have fallen while the question was open.
        [[ -z $OVER ]] && { RESULT=resign-$TURN; evaluate; }
      fi ;;
    help) show_help ;;
    quit | exit) confirm "Really quit?" && exit 0 ;;
    *) MSG="Unknown command or bad square. Type help." ;;
  esac
}

# ---------------------------------------------------------------- 16. Main loop
cleanup() {
  [[ -n ${STTY_SAVED-} ]] && stty "$STTY_SAVED" 2>/dev/null
  printf '\e[0m'
}

usage() { echo "Usage: ./bashchess.sh [--ascii] [--fen \"FEN\"]"; }

main() {
  local fen=$START_FEN
  while (($#)); do
    case $1 in
      --ascii) ASCII=1 ;;
      --fen) [[ -n ${2-} ]] || { usage >&2; exit 1; }; fen=$2; shift ;;
      -h | --help) usage; exit 0 ;;
      *) usage >&2; exit 1 ;;
    esac
    shift
  done
  init_tables
  set_fen "$fen" || { echo "Invalid FEN position." >&2; exit 1; }
  if [[ -t 0 ]]; then
    STTY_SAVED=$(stty -g)
    stty -echo -icanon
  fi
  trap cleanup EXIT
  trap 'exit 130' INT TERM
  echo "BASH CHESS"
  setup_clock
  new_game "$fen"
  MSG="Type help for commands."
  LIVE=1
  while true; do
    render
    if read_line "  > "; then
      tick
      handle "$LINE"
    fi
  done
}

[[ ${BASH_SOURCE[0]} == "$0" ]] && main "$@"
