#!/usr/bin/env bash
# Speaks every line of rust/core/tests/commands/said.txt into a WAV file of its own, for the test `commands_are_heard_soon`.
# Two voices take turns. Needs flite and sox.
set -euo pipefail
to=${1:?a folder for the sounds}
from=$(dirname "$0")/../rust/core/tests/commands/said.txt
mkdir -p "$to"
n=0
while read -r line; do
  n=$((n + 1))
  name=$to/$(printf %02d $n)
  voice=$([ $((n % 2)) = 0 ] && echo slt || echo rms)
  flite -voice "$voice" -t "$line" -o "$name.raw.wav"
  # As from the app's microphone: a moment before the first word, and the pause that ends it.
  sox -q "$name.raw.wav" -r 16000 -c 1 -b 16 "$name.wav" pad 0.3 1.2
  rm "$name.raw.wav"
  echo "$line" > "$name.txt"
done < "$from"
echo "$n commands"
