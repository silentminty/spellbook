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
ffmpeg -loglevel error -y -f lavfi -i "gradients=s=4000x1000:c0=0x023e8a:c1=0xffba08:seed=3" -frames:v 1 pano.jpg
for f in land_*.jpg port_*.jpg pano.jpg; do
  ffmpeg -loglevel error -y -i "$f" -vf "scale=250:-1" "t_$f"
  ffmpeg -loglevel error -y -i "$f" -vf "scale=1440:-1" "p_$f"
  ffmpeg -loglevel error -y -i "$f" -vf "scale=32:32" -f rawvideo -pix_fmt rgba "r_${f%.jpg}.rgba"
done
