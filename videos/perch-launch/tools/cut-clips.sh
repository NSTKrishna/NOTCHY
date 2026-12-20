#!/bin/zsh
# Cuts the film's clips from the raw window recordings (ProRes 4444 with alpha) into VP9 WebM with alpha.
# usage: tools/cut-clips.sh <folder with the raw takes>
SRC=${1:?raw takes folder}; OUT=${0:A:h}/../assets/recordings; STILLS=${0:A:h}/../assets/stills
cut() { # name take start duration size
  ffmpeg -v error -y -ss $3 -t $4 -i $SRC/$2.mov -vf "fps=60,scale=${5}:flags=lanczos" -c:v libvpx-vp9 -pix_fmt yuva420p -b:v 0 -crf 18 -row-mt 1 -cpu-used 3 -g 30 -an $OUT/$1.webm && echo "$1 $2 $3 $4"
}
still() { ffmpeg -v error -y -ss $3 -i $SRC/$2.mov -frames:v 1 -vf "scale=${4}:flags=lanczos" $STILLS/$1.png; }
N=1536:1734; D=792:1440
cut notch-reveal        E-notch  0.00 3.30 $N &
cut notch-chat-type     B-notch  2.80 4.90 $N &
cut notch-chat-steps    A-notch 14.50 2.25 $N &
cut notch-chat-retract  B-notch 11.55 2.80 $N &
wait
cut notch-outside       C-notch  4.50 6.20 $N &
cut notch-continue      C-notch 20.50 3.60 $N &
cut dock-live-a         C-dock  14.20 1.35 $D &
cut dock-live-b         C-dock  16.80 0.95 $D &
cut dock-live-c         C-dock  19.60 1.70 $D &
wait
cut notch-multi-a       D-notch 14.50 7.60 $N &
cut notch-multi-b       D-notch 26.90 1.80 $N &
cut dock-multi-a        D-dock  14.70 1.85 $D &
cut dock-multi-b        D-dock  18.40 3.55 $D &
cut dock-multi-c        D-dock  22.40 1.75 $D &
cut dock-multi-d        D-dock  26.60 1.80 $D &
wait
cut notch-approval      A-notch 15.20 7.20 $N &
cut notch-attach        E-notch  2.90 1.85 $N &
cut dock-switch         E-dock  13.90 2.80 $D &
cut notch-done          B-notch 27.40 3.60 $N &
wait
still notch-closed   B-notch 0.5 $N
still notch-open-new E-notch 3.2 $N
still dock-tab       D-dock 1.0 $D
still notch-done     B-notch 30.5 $N
