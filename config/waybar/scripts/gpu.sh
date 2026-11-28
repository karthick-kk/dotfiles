#!/bin/bash
# gpu.sh — GPU stats for waybar (single nvidia-smi call, no extra forks).
#
# Outputs JSON waybar renders via "return-type": "json". One nvidia-smi
# invocation fetches utilization, VRAM, and temperature; parsing is done in
# pure bash so the whole script costs 2 forks (bash + nvidia-smi) instead of
# 7 (the tr/awk pipeline it replaced). Runs every 2s, so the fork count
# matters: 7 forks/2s = ~300k forks/day vs ~86k now.
#
# Format:  {gpu-glyph} NN%  {vram-glyph} U.U/TG  {thermo-glyph} NN°C
# Hidden (empty text) if nvidia-smi is missing or fails.

set -uo pipefail
out=$(nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>/dev/null) || {
  printf '{"text":"","class":"error"}\n'; exit 0; }
u=${out%%,*}; rest=${out#*,}
mu=${rest%%,*}; rest=${rest#*,}
mt=${rest%%,*}; gt=${rest#*,}
u=${u// /}; mu=${mu// /}; mt=${mt// /}; gt=${gt// /}
[ -n "$u" ] || { printf '{"text":"","class":"error"}\n'; exit 0; }
gi=$(( mu * 10 / 1024 )); gj=$(( mt / 1024 ))
gti=${gt%%.*}
printf '{"text":"\uf2db %s%%  \uf0c7 %d.%d/%dG  \uf2c9 %s°C","tooltip":"GPU: %s%% util\\nVRAM: %d.%d/%d GiB\\nTemp: %s°C","class":"gpu"}\n' \
  "$u" $((gi/10)) $((gi%10)) "$gj" "$gti" "$u" $((gi/10)) $((gi%10)) "$gj" "$gti"
