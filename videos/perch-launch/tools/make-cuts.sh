#!/bin/bash
# Makes the 30-second cut and the thumbnail from the rendered 60-second master.
#   tools/make-cuts.sh [master.mp4] [output folder]
# Picture comes from the master. Sound is rebuilt for this length: the same music
# and sound effects cut at the same points, with its own shorter narration
# (assets/voice/short/line-1.wav … line-6.wav), so no sentence is cut in half.
# Every cut point sits on a beat of the 120 BPM soundtrack (multiples of 0.5 s).
set -euo pipefail
cd "$(dirname "$0")/.."
MASTER="${1:-renders/perch-launch-60s.mp4}"
OUT="${2:-renders}"
FADE=0.14   # picture fade at each join
AF=0.05     # sound fade at each join

# start end  — film seconds in the master
SEGS=(
  "6.5 11.0"    # reveal: the notch opens, "Meet Perch."
  "11.5 16.5"   # chat: type, send, the agent's steps
  "23.5 28.0"   # Continue Here: the terminal session opens in the notch
  "29.0 33.0"   # the dock: sessions, models, "One space. Multiple agents."
  "38.5 43.0"   # approval: Allow, "You're still in control."
  "52.5 60.0"   # finale: icon, wordmark, call to action, pet
)
# Second in the 30-second cut at which each short narration line starts.
VOICE_AT=(0.3 5.6 10.4 14.9 19.4 23.6)

# inputs: 0 master, 1 music, 2 sound effects, 3… narration lines
inputs=(-i "$MASTER" -i assets/audio/music.wav -i assets/audio/sfx.wav)
filter=""; vl=""; ml=""; sl=""; i=0
for seg in "${SEGS[@]}"; do
  read -r s e <<<"$seg"
  d=$(echo "$e - $s" | bc -l)
  fo=$(echo "$d - $FADE" | bc -l)
  ao=$(echo "$d - $AF" | bc -l)
  filter+="[0:v]trim=${s}:${e},setpts=PTS-STARTPTS,fade=t=in:st=0:d=${FADE},fade=t=out:st=${fo}:d=${FADE}[v$i];"
  filter+="[1:a]atrim=${s}:${e},asetpts=PTS-STARTPTS,afade=t=in:st=0:d=${AF},afade=t=out:st=${ao}:d=${AF}[m$i];"
  filter+="[2:a]atrim=${s}:${e},asetpts=PTS-STARTPTS,afade=t=in:st=0:d=${AF},afade=t=out:st=${ao}:d=${AF}[s$i];"
  vl+="[v$i]"; ml+="[m$i]"; sl+="[s$i]"
  i=$((i + 1))
done
filter+="${vl}concat=n=${i}:v=1:a=0[v];${ml}concat=n=${i}:v=0:a=1[music];${sl}concat=n=${i}:v=0:a=1,volume=0.45[sfx];"

ll=""
for j in "${!VOICE_AT[@]}"; do
  n=$((j + 1))
  ms=$(echo "${VOICE_AT[$j]} * 1000 / 1" | bc)
  inputs+=(-i "assets/voice/short/line-$n.wav")
  filter+="[$((j + 3)):a]aresample=48000,aformat=channel_layouts=stereo,adelay=${ms}:all=1[l$j];"
  ll+="[l$j]"
done
# Same voice treatment and music dip as tools/make-voice.sh.
filter+="${ll}amix=inputs=${#VOICE_AT[@]}:normalize=0,highpass=f=75,equalizer=f=180:t=q:w=1:g=1.5,equalizer=f=9000:t=q:w=0.8:g=1.5,acompressor=threshold=-20dB:ratio=2.5:attack=8:release=140:makeup=2,apad=whole_dur=30,atrim=0:30,asplit[voice][sc];"
filter+="[music]lowpass=f=5200,volume=0.62[soft];[soft][sc]sidechaincompress=threshold=0.02:ratio=6:attack=40:release=650[bed];"
filter+="[voice]volume=0.88[vo];[bed][sfx][vo]amix=inputs=3:normalize=0[a]"

ffmpeg -v error -y "${inputs[@]}" -filter_complex "$filter" -map "[v]" -map "[a]" \
  -c:v libx264 -preset slow -crf 16 -pix_fmt yuv420p -movflags +faststart \
  -c:a aac -b:a 256k -t 30 "$OUT/perch-launch-30s.mp4"

# Thumbnail: the reveal, with the notch open and the title on screen.
ffmpeg -v error -y -ss 10.0 -i "$MASTER" -frames:v 1 -update 1 "$OUT/perch-thumbnail.png"

echo "wrote $OUT/perch-launch-30s.mp4 and $OUT/perch-thumbnail.png"
