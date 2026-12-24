#!/bin/bash
set -e
cd "$(dirname "$0")" && mkdir -p media && cd media
colors=("ff8a4c:6b4cff" "1fa2a8:f4d35e" "e63946:1d3557" "2a9d8f:e9c46a" "ff006e:3a86ff" "8338ec:ffbe0b" "06d6a0:118ab2" "ef476f:ffd166" "264653:f4a261" "5f0f40:fb8b24" "0b132b:5bc0be" "d00000:ffba08" "3d5a80:ee6c4d" "720026:ffe8e1" "283618:dda15e" "003049:fcbf49" "7400b8:80ffdb" "9d0208:f48c06" "023e8a:90e0ef" "386641:a7c957")
i=0
for c in "${colors[@]}"; do
  a="${c%%:*}"; b="${c##*:}"
  ffmpeg -loglevel error -y -f lavfi -i "gradients=s=1600x1200:c0=0x${a}:c1=0x${b}:seed=${i},drawbox=x=620:y=300:w=360:h=420:color=white@0.25:t=fill" -frames:v 1 "land_${i}.jpg"
  ffmpeg -loglevel error -y -f lavfi -i "gradients=s=1200x1600:c0=0x${b}:c1=0x${a}:seed=${i},drawbox=x=420:y=420:w=360:h=420:color=white@0.25:t=fill" -frames:v 1 "port_${i}.jpg"
  i=$((i+1))
done
ffmpeg -loglevel error -y -f lavfi -i "testsrc2=s=1280x720:d=8" -f lavfi -i "sine=frequency=440:d=8" -f lavfi -i "anoisesrc=d=8:a=0.3" -filter_complex "[1][2]amix=inputs=2[a]" -map 0:v -map "[a]" -c:v libx264 -pix_fmt yuv420p -c:a aac -shortest video.mp4
ffmpeg -loglevel error -y -f lavfi -i "testsrc=s=1080x1440:d=3" -f lavfi -i "sine=frequency=880:d=3" -c:v libx264 -pix_fmt yuv420p -c:a aac -shortest live.mp4
# Panoramas (4:1): sky, sea or ground below a level horizon, and something different along the width
# (towers that get taller from left to right, and a square sun off center).
# box X Y W H COLOR
box() { echo "drawbox=x=$1:y=$2:w=$3:h=$4:color=$5:t=fill"; }
panos=("7ec8e3:2a6f97:ffd60a:6d597a:2600" "ffb4a2:7f5539:fff3b0:355070:700" "bde0fe:588157:ffffff:bc4749:1800" "3a0ca3:14213d:e0e1dd:f77f00:3100")
i=0
for p in "${panos[@]}"; do
  IFS=: read -r sky ground sun tower sunx <<< "$p"
  f="$(box 0 600 4000 400 0x$ground),$(box "$sunx" 130 160 160 0x$sun)"
  for k in 0 1 2 3 4 5 6; do
    f="$f,$(box $((180 + k * 560)) $((540 - k * 55)) $((90 + (k % 3) * 60)) $((60 + k * 55)) 0x$tower)"
  done
  ffmpeg -loglevel error -y -f lavfi -i "color=c=0x${sky}:s=4000x1000" -vf "$f" -frames:v 1 "pano_${i}.jpg"
  i=$((i+1))
done
# A wide picture that will have no camera details, so Wide world leaves it out.
ffmpeg -loglevel error -y -f lavfi -i "gradients=s=3000x1000:c0=0x444444:c1=0xbbbbbb:seed=5" -vf "$(box 300 400 2400 200 white)" -frames:v 1 banner.jpg
# A 360° picture (2:1, equirectangular): a line every 30°, the horizon, and at each quarter turn a color with
# one to four blocks, plus marks overhead (white) and underfoot (black).
f="$(box 0 1024 4096 1024 0x3a5a40),drawgrid=w=4096/12:h=2048/6:t=6:color=white@0.5,$(box 0 1018 4096 12 white)"
colors360=(e63946 ffbe0b 3a86ff 8338ec)
for q in 0 1 2 3; do
  for k in $(seq 0 $q); do
    f="$f,$(box $((q * 1024 + 392)) $((900 - k * 130)) 240 100 0x${colors360[$q]})"
  done
done
f="$f,$(box 0 0 4096 120 white@0.8),$(box 0 1928 4096 120 black@0.8)"
ffmpeg -loglevel error -y -f lavfi -i "color=c=0x8ecae6:s=4096x2048" -vf "$f" -frames:v 1 sphere.jpg
for f in land_*.jpg port_*.jpg pano_*.jpg banner.jpg sphere.jpg; do
  ffmpeg -loglevel error -y -i "$f" -vf "scale=250:-1" "t_$f"
  ffmpeg -loglevel error -y -i "$f" -vf "scale=1440:-1" "p_$f"
  ffmpeg -loglevel error -y -i "$f" -vf "scale=32:32" -f rawvideo -pix_fmt rgba "r_${f%.jpg}.rgba"
done
