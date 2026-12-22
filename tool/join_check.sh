#!/usr/bin/env bash
# Joins real video and audio the way sites serve them (four layouts of fragmented MP4, and streams in pieces of
# MPEG-TS and AAC) with the engine, then checks each result with ffprobe and a full decode.
# Usage: tool/join_check.sh <path-to-fetch-binary>
set -euo pipefail
FETCH=$(realpath "$1")
W=$(mktemp -d)
cd "$W"
for flav in "cmaf:frag_keyframe+empty_moov+default_base_moof" "absolute:frag_keyframe+empty_moov" \
            "sidx:frag_keyframe+empty_moov+global_sidx+default_base_moof" "dash:dash+frag_keyframe"; do
  n=${flav%%:*}; f=${flav#*:}
  ffmpeg -v error -y -f lavfi -i testsrc2=size=1280x720:rate=30 -t 20 -c:v libx264 -g 60 -an -movflags "$f" "v_$n.mp4"
  ffmpeg -v error -y -f lavfi -i sine=frequency=440:sample_rate=48000 -t 20 -c:a aac -movflags "$f" "a_$n.m4a"
done
ffmpeg -v error -y -f lavfi -i testsrc2=size=1280x720:rate=30 -f lavfi -i sine=frequency=440:sample_rate=44100 -t 20 \
  -c:v libx264 -g 60 -bf 2 -c:a aac -f hls -hls_time 4 -hls_playlist_type vod both.m3u8
ffmpeg -v error -y -i both.m3u8 -map 0:v -c copy -f hls -hls_time 4 -hls_playlist_type vod pic.m3u8 \
  -map 0:a -c copy -f hls -hls_time 4 -hls_playlist_type vod snd.m3u8
PORT=$((20000 + RANDOM % 20000))
python3 -m http.server "$PORT" >/dev/null 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT
for _ in $(seq 50); do curl -sf -o /dev/null "http://127.0.0.1:$PORT/" && break; sleep 0.2; done
fail=0
cat > spec_stream.json <<JSON
{"id":"join-stream","dir":"$W/out","stem":"joined stream","ext":"mp4","mux":false,"parts":[
 {"kind":"hls","url":"http://127.0.0.1:$PORT/both.m3u8","headers":{},"ext":"mp4"}]}
JSON
cat > spec_streams.json <<JSON
{"id":"join-streams","dir":"$W/out","stem":"joined streams","ext":"mp4","mux":true,"parts":[
 {"kind":"hls","url":"http://127.0.0.1:$PORT/pic.m3u8","headers":{},"ext":"mp4"},
 {"kind":"hls","url":"http://127.0.0.1:$PORT/snd.m3u8","headers":{},"ext":"m4a"}]}
JSON
for n in cmaf absolute sidx dash; do
  cat > "spec_$n.json" <<JSON
{"id":"join-$n","dir":"$W/out","stem":"joined $n","ext":"mp4","mux":true,"parts":[
 {"kind":"http","url":"http://127.0.0.1:$PORT/v_$n.mp4","headers":{},"ext":"mp4"},
 {"kind":"http","url":"http://127.0.0.1:$PORT/a_$n.m4a","headers":{},"ext":"m4a"}]}
JSON
done
for n in cmaf absolute sidx dash stream streams; do
  out=$("$FETCH" "spec_$n.json" 2>/dev/null)
  kinds=$(ffprobe -v error -show_entries stream=codec_type -of csv=p=0 "$out" | sort | tr '\n' '+')
  dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out")
  apart=$(ffprobe -v error -show_entries stream=start_time -of csv=p=0 "$out" | sort -n | awk 'NR==1{a=$1} {b=$1} END{print (b-a<0.1)?"in step":"apart"}')
  errs=$(ffmpeg -v error -i "$out" -f null - 2>&1 | wc -l)
  echo "$n: $(basename "$out") streams=$kinds duration=$dur decode_errors=$errs $apart"
  [[ "$out" == *.mp4 && "$kinds" == "audio+video+" && "$errs" == "0" && "$apart" == "in step" ]] || fail=1
done
exit $fail
