#!/usr/bin/env bash
# Claude Code status line
# Based on: https://github.com/vfmatzkin/claude-statusline/blob/main/statusline-command.sh

input=$(cat)

# === Context window ===
used=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
# Tokens currently in the context window (input side of the latest request)
ctx_tokens=$(echo "$input" | jq -r '.context_window.current_usage // empty
  | .input_tokens + .cache_creation_input_tokens + .cache_read_input_tokens')
ctx_size=$(echo "$input" | jq -r '.context_window.context_window_size // empty')
model=$(echo "$input" | jq -r '.model.display_name // empty')
effort=$(echo "$input" | jq -r '.effort.level // empty')
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty')

# Compact model name: "Claude Opus 4.6 (1M context)" → "Opus 4.6 (1M)"
model="${model#Claude }"
model="${model/ context/}"

# VCS: jj change + nearest bookmark, else git branch, else short SHA
branch=""
if [ -n "$cwd" ]; then
  if jj_out=$(cd "$cwd" && jj log --ignore-working-copy --color never --no-graph \
      -r '@ | heads(::@ & bookmarks())' \
      -T 'if(current_working_copy, change_id.shortest(4)) ++ " " ++ local_bookmarks.map(|b| b.name()).join(",") ++ "\n"' 2>/dev/null); then
    change=$(awk 'NF && $0 !~ /^ / {print $1; exit}' <<<"$jj_out")
    bookmark=$(awk '{b = /^ / ? $1 : $2} b != "" {print b; exit}' <<<"$jj_out")
    branch="${bookmark:+$bookmark }$change"
  else
    branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null \
      || git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
  fi
fi

# 44432 -> 44k, 1000000 -> 1M, 1250000 -> 1.2M
fmt_tokens() {
  local n="$1"
  if [ "$n" -ge 1000000 ]; then
    if [ $((n % 1000000)) -lt 100000 ]; then echo "$((n / 1000000))M"
    else echo "$((n / 1000000)).$((n % 1000000 / 100000))M"; fi
  elif [ "$n" -ge 1000 ]; then echo "$((n / 1000))k"
  else echo "$n"; fi
}

# Context bar (10 chars)
ctx_part=""
tok_part=""
if [ -n "$used" ]; then
  ctx_pct=$(printf "%.0f" "$used")
  filled=$(( (ctx_pct + 5) / 10 ))
  [ "$filled" -gt 10 ] && filled=10
  bar=""
  for ((i = 0; i < 10; i++)); do
    [ "$i" -lt "$filled" ] && bar="${bar}█" || bar="${bar}░"
  done
  if [ "$ctx_pct" -ge 80 ]; then ctx_color="0;31"
  elif [ "$ctx_pct" -ge 50 ]; then ctx_color="0;33"
  else ctx_color="0;36"; fi
  ctx_part=$(printf '\033[%sm[%s] %s%%\033[0m' "$ctx_color" "$bar" "$ctx_pct")
fi
if [ -n "$ctx_tokens" ]; then
  tok="$(fmt_tokens "$ctx_tokens")"
  [ -n "$ctx_size" ] && tok="$tok/$(fmt_tokens "$ctx_size")"
  tok_part=$(printf '\033[%sm%s\033[0m' "${ctx_color:-0;36}" "$tok")
fi

# === Subscription usage (from Claude Code's native rate_limits) ===
usage_part=""
now=$(date +%s)

# Format minutes: >99 → "Xh", ≤99 → "Xm"
fmt_time() {
  local m="$1"
  [ -z "$m" ] && return
  if [ "$m" -gt 99 ]; then
    echo "$((m / 60))h"
  else
    echo "${m}m"
  fi
}

rl_five=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
rl_seven=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')
rl_resets_5h=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
rl_resets_7d=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty')

if [ -n "$rl_five" ] || [ -n "$rl_seven" ]; then
  parts=()

  if [ -n "$rl_five" ]; then
    f=$(printf "%.0f" "$rl_five")
    if [ "$f" -ge 80 ]; then color="0;31"
    elif [ "$f" -ge 50 ]; then color="0;33"
    else color="0;32"; fi
    t5="" reset_at_5=""
    if [ -n "$rl_resets_5h" ] && [ "$rl_resets_5h" -gt "$now" ] 2>/dev/null; then
      t5=$(fmt_time $(( (rl_resets_5h - now) / 60 )))
      reset_at_5=$(date -d "@$rl_resets_5h" +%H:%M 2>/dev/null)
    fi
    if [ -n "$t5" ] && [ -n "$reset_at_5" ]; then
      parts+=("$(printf '\033[%sm%s@%s %s%%\033[0m' "$color" "$t5" "$reset_at_5" "$f")")
    elif [ -n "$t5" ]; then
      parts+=("$(printf '\033[%sm%s %s%%\033[0m' "$color" "$t5" "$f")")
    else
      parts+=("$(printf '\033[%sm%s%%\033[0m' "$color" "$f")")
    fi
  fi

  if [ -n "$rl_seven" ]; then
    s=$(printf "%.0f" "$rl_seven")
    t7=""
    if [ -n "$rl_resets_7d" ] && [ "$rl_resets_7d" -gt "$now" ] 2>/dev/null; then
      t7=$(fmt_time $(( (rl_resets_7d - now) / 60 )))
    fi
    if [ -n "$t7" ]; then
      parts+=("$(printf '\033[0;36m%s %s%%\033[0m' "$t7" "$s")")
    else
      parts+=("$(printf '\033[0;36m7d %s%%\033[0m' "$s")")
    fi
  fi

  [ ${#parts[@]} -gt 0 ] && usage_part=$(printf '%s' "${parts[0]}"; for p in "${parts[@]:1}"; do printf ' \033[2;37m·\033[0m %s' "$p"; done)
fi

# === Prompt cache: "c@HH:MM" = warm until then, "c:cold" = next request rebuilds ===
cache_part=""
cache_warm=$(echo "$input" | jq -r '.prompt_cache.warm // empty')
cache_exp=$(echo "$input" | jq -r '.prompt_cache.expires_at // empty')
if [ "$cache_warm" = "true" ] && [ -n "$cache_exp" ] && [ "$cache_exp" -gt "$now" ] 2>/dev/null; then
  cache_part=$(printf '\033[2;32mc@%s\033[0m' "$(date -d "@$cache_exp" +%H:%M 2>/dev/null)")
elif [ -n "$cache_warm$cache_exp" ]; then
  cache_part=$(printf '\033[0;31mc:cold\033[0m')
fi

# === Vim mode: [I]/[N]/[V], like the fish prompt ===
vim_part=""
vim_mode=$(echo "$input" | jq -r '.vim.mode // empty')
if [ -n "$vim_mode" ]; then
  [ "$vim_mode" = "INSERT" ] && vim_color="0;32" || vim_color="1;33"
  vim_part=$(printf '\033[%sm[%s]\033[0m' "$vim_color" "${vim_mode:0:1}")
fi

session_name=$(echo "$input" | jq -r '.session_name // empty')

# === Assemble ===
# Dim " | " separator between sections
sep=$(printf ' \033[2;37m|\033[0m ')
sep_len=3

join() {
  local out="" s
  for s in "$@"; do
    [ -z "$s" ] && continue
    out="${out:+$out$sep}$s"
  done
  printf '%s' "$out"
}

# Visible width of a string (ANSI colors stripped)
vis_len() {
  local v
  v=$(printf '%s' "$1" | sed 's/\x1b\[[0-9;]*m//g')
  echo "${#v}"
}

color() { [ -n "$2" ] && printf '\033[%sm%s\033[0m' "$1" "$2"; }

# Left: context, usage, cache, model, effort
left=$(join "$ctx_part" "$tok_part" "$usage_part" "$cache_part" \
  "$(color '0;35' "$model")" "$(color '2;35' "${effort:+effort:$effort}")")
[ -n "$vim_part" ] && left="$vim_part${left:+ $left}"

# Right: session name | jj/git | working directory
short_cwd="${cwd/#$HOME/\~}"
session_color="2;37" branch_color="0;32" cwd_color="0;34"

if [ -z "$COLUMNS" ]; then
  # Width unknown: no alignment, just append
  printf "%b\n" "$(join "$left" "$(color "$session_color" "$session_name")" \
    "$(color "$branch_color" "$branch")" "$(color "$cwd_color" "$short_cwd")")"
  exit 0
fi

margin=4  # Claude Code pads the status line; keep clear of the right edge
gap=2     # minimum space between left and right sides
avail=$((COLUMNS - margin - $(vis_len "$left") - gap))

# jj/git info is kept unless it can't fit at all; the path gets what's left,
# "…/tail" when tight
[ "${#branch}" -gt "$avail" ] && branch=""
cwd_room=$avail
[ -n "$branch" ] && cwd_room=$((cwd_room - ${#branch} - sep_len))
if [ -n "$short_cwd" ] && [ "${#short_cwd}" -gt "$cwd_room" ]; then
  if [ "$cwd_room" -ge 12 ]; then
    tail="${short_cwd: -$((cwd_room - 1))}"
    # Start at a path component boundary when possible: "…/foo/bar"
    [[ "$tail" == */* && "$tail" != /* ]] && tail="/${tail#*/}"
    short_cwd="…$tail"
  else
    short_cwd=""
  fi
fi
right=$(join "$(color "$branch_color" "$branch")" "$(color "$cwd_color" "$short_cwd")")

# Session name gives way first: truncated when tight, dropped when there's no room
if [ -n "$session_name" ]; then
  room=$((avail - $(vis_len "$right") - sep_len))
  if [ "${#session_name}" -gt "$room" ] && [ "$room" -ge 12 ]; then
    session_name="${session_name:0:$((room - 1))}…"
  fi
  [ "${#session_name}" -le "$room" ] && right=$(join "$(color "$session_color" "$session_name")" "$right")
fi

if [ -n "$right" ]; then
  pad=$((COLUMNS - margin - $(vis_len "$left") - $(vis_len "$right")))
  [ "$pad" -lt "$gap" ] && pad=$gap
  printf "%b%*s%b\n" "$left" "$pad" '' "$right"
else
  printf "%b\n" "$left"
fi
