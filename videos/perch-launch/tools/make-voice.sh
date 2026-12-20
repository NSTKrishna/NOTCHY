#!/bin/bash
# Lays the narration lines on the film's timeline and makes a softer music bed
# that dips under the voice.
#   tools/make-voice.sh
# Reads  assets/voice/line-1.wav … line-8.wav  (one file per narration line; swap in
#        your own recordings under the same names to use a real voice)
# Writes assets/audio/voice.wav and assets/audio/music-bed.wav (60 s, 48 kHz stereo)
set -euo pipefail
cd "$(dirname "$0")/.."

# Film second at which each line starts.
STARTS=(0.4 5.6 12.7 20.0 28.6 38.0 44.5 53.2)

inputs=(); filter=""; labels=""
for i in "${!STARTS[@]}"; do
  n=$((i + 1))
  ms=$(echo "${STARTS[$i]} * 1000 / 1" | bc)
  inputs+=(-i "assets/voice/line-$n.wav")
  filter+="[$i:a]aresample=48000,aformat=channel_layouts=stereo,adelay=${ms}:all=1[l$i];"
  labels+="[l$i]"
done
# Join the lines, then: remove rumble, add a little warmth and air, even out the level.
filter+="${labels}amix=inputs=${#STARTS[@]}:normalize=0,highpass=f=75,equalizer=f=180:t=q:w=1:g=1.5,equalizer=f=9000:t=q:w=0.8:g=1.5,acompressor=threshold=-20dB:ratio=2.5:attack=8:release=140:makeup=2,apad=whole_dur=60,atrim=0:60[v]"
ffmpeg -v error -y "${inputs[@]}" -filter_complex "$filter" -map "[v]" -c:a pcm_s16le assets/audio/voice.wav

# Music bed: quieter and rounder than the original, dipping further while the voice speaks.
ffmpeg -v error -y -i assets/audio/music.wav -i assets/audio/voice.wav -filter_complex \
  "[0:a]lowpass=f=5200,volume=0.62[m];[1:a]asplit[sc][drop];[drop]anullsink;[m][sc]sidechaincompress=threshold=0.02:ratio=6:attack=40:release=650[bed]" \
  -map "[bed]" -c:a pcm_s16le assets/audio/music-bed.wav

echo "wrote assets/audio/voice.wav and assets/audio/music-bed.wav"
