#!/bin/sh
# Panel-video workflow: rehearse live at low res, replay the take through Movie Maker at full quality, encode.
#
#   tools/take.sh rehearse NAME                 play in first person (1280x720), every input recorded. F10 ends the take.
#   tools/take.sh render NAME [WxH] [FPS] [Q] [SHOTS...]
#                                               replay the take once per camera angle and encode each to its own mp4:
#                                               takes/NAME/<shot>/NAME_<shot>.mp4. All angles run in parallel.
#                                               Starts LEAD (30) s before the turbine trip is first reset / stop valve opened.
#                                               Defaults: 1920x1080 60 Q=1, all shots.
#                                               Q: 1 project settings, 2 = 4x MSAA at native resolution, 3 = 4x MSAA + 2x supersampling.
#   tools/take.sh audio NAME [FPS] [SHOTS...]   audio-only pass per angle (fast): takes/NAME/<shot>/NAME_<shot>_audio.wav
#   tools/take.sh clip NAME SHOT FROM TO [WxH] [FPS] [Q]   one angle, a tick window, no audio -> takes/NAME/clips/
#   tools/take.sh stills                        one screenshot per camera -> takes/stills/ (framing check)
#
# Rehearse in first person (the arm, M = walk to the point-and-call mark). Angles: operator wide sync_side sync_front mwe buttons
set -e
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
cmd=$1; name=$2
case "$cmd" in
  rehearse)
    rm -f override.cfg
    exec "$GODOT" --path . --windowed --resolution 1280x720 -- --rehearse="$name" ;;
  render)
    res=${3:-1920x1080}; fps=${4:-60}; q=${5:-1}; lead=${LEAD:-30}
    if [ $# -gt 5 ]; then shift 5; shots="$*"; else shots="operator sync_side sync_front mwe wide buttons"; fi
    w=${res%x*}; h=${res#*x}
    # render at a fixed internal size no matter what size the window manager gives us (Movie Maker records the root viewport).
    # MJPEG avi instead of PNG frames: ~4x faster at 1080p.
    printf '[display]\nwindow/size/mode=0\nwindow/size/viewport_width=%s\nwindow/size/viewport_height=%s\nwindow/stretch/mode="viewport"\nwindow/stretch/aspect="keep"\n[editor]\nmovie_writer/mjpeg_quality=0.95\n' "$w" "$h" > override.cfg
    trap 'rm -f override.cfg' EXIT INT TERM
    # skip the idle start: begin LEAD seconds before the turbine trip is first reset / the stop valve first opened
    first=$("$GODOT" --path . --fixed-fps 60 --resolution "$res" --audio-driver Dummy -- --replay="$name" --find-start 2>&1 | sed -n 's/.*START_TICK \([0-9]*\).*/\1/p')
    start=0
    if [ -n "$first" ]; then start=$(( first - lead * 60 )); [ "$start" -lt 0 ] && start=0; fi
    echo "first reset/open at tick ${first:-none}; rendering from tick $start ($((start / 60)) s into the take)"
    mkdir -p "takes/$name"
    for shot in $shots; do
      (
        dir="takes/$name/$shot"; rm -rf "$dir"; mkdir -p "$dir"
        "$GODOT" --path . --write-movie "$dir/f.avi" --fixed-fps "$fps" --resolution "$res" -- --replay="$name" --shot="$shot" --quality="$q" --start="$start" > "$dir/log.txt" 2>&1
        sf=$(sed -n 's/.*START_FRAME \([0-9]*\).*/\1/p' "$dir/log.txt")
        ffmpeg -y -loglevel error -ss "$(awk -v f="${sf:-0}" -v r="$fps" 'BEGIN{printf "%.6f", f/r}')" -i "$dir/f.avi" \
          -c:v libx264 -preset slow -crf 14 -pix_fmt yuv420p -c:a aac -b:a 192k "$dir/${name}_$shot.mp4" && rm -f "$dir/f.avi"
        echo "wrote $dir/${name}_$shot.mp4"
      ) &
    done
    wait ;;
  audio)
    # audio only, per camera angle (positional sounds follow the angle's camera). Lines up with the video from the same start point.
    fps=${3:-60}; lead=${LEAD:-30}
    if [ $# -gt 3 ]; then shift 3; shots="$*"; else shots="operator sync_side sync_front mwe wide buttons"; fi
    printf '[display]\nwindow/size/mode=0\nwindow/size/viewport_width=320\nwindow/size/viewport_height=180\nwindow/stretch/mode="viewport"\nwindow/stretch/aspect="keep"\n' > override.cfg
    trap 'rm -f override.cfg' EXIT INT TERM
    if [ -n "$START" ]; then start=$START   # START=<tick> skips the find-start pass
    else
      first=$("$GODOT" --path . --fixed-fps 60 --resolution 320x180 --audio-driver Dummy -- --replay="$name" --find-start 2>&1 | sed -n 's/.*START_TICK \([0-9]*\).*/\1/p')
      start=0
      if [ -n "$first" ]; then start=$(( first - lead * 60 )); [ "$start" -lt 0 ] && start=0; fi
    fi
    echo "audio from tick $start"
    for shot in $shots; do
      (
        dir="takes/$name/$shot"; mkdir -p "$dir"
        "$GODOT" --path . --write-movie "$dir/audio_tmp.avi" --fixed-fps "$fps" --resolution 320x180 -- --replay="$name" --shot="$shot" --start="$start" --audio-only > "$dir/audio_log.txt" 2>&1
        sf=$(sed -n 's/.*START_FRAME \([0-9]*\).*/\1/p' "$dir/audio_log.txt")
        ffmpeg -y -loglevel error -ss "$(awk -v f="${sf:-0}" -v r="$fps" 'BEGIN{printf "%.6f", f/r}')" -i "$dir/audio_tmp.avi" -vn -c:a pcm_s16le -ar 48000 "$dir/${name}_${shot}_audio.wav" && rm -f "$dir/audio_tmp.avi"
        echo "wrote $dir/${name}_${shot}_audio.wav"
      ) &
    done
    wait ;;
  clip)
    # clip NAME SHOT FROM_TICK TO_TICK [WxH] [FPS] [Q] : render one angle for a window of the take, no audio -> takes/NAME/clips/
    shot=$3; from=$4; to=$5; res=${6:-1920x1080}; fps=${7:-60}; q=${8:-1}
    w=${res%x*}; h=${res#*x}
    printf '[display]\nwindow/size/mode=0\nwindow/size/viewport_width=%s\nwindow/size/viewport_height=%s\nwindow/stretch/mode="viewport"\nwindow/stretch/aspect="keep"\n[editor]\nmovie_writer/mjpeg_quality=0.95\n' "$w" "$h" > override.cfg
    trap 'rm -f override.cfg' EXIT INT TERM
    dir="takes/$name/clips"; mkdir -p "$dir"
    "$GODOT" --path . --write-movie "$dir/tmp.avi" --fixed-fps "$fps" --resolution "$res" -- --replay="$name" --shot="$shot" --quality="$q" --start="$from" --end="$to" > "$dir/log.txt" 2>&1
    sf=$(sed -n 's/.*START_FRAME \([0-9]*\).*/\1/p' "$dir/log.txt")
    ffmpeg -y -loglevel error -ss "$(awk -v f="${sf:-0}" -v r="$fps" 'BEGIN{printf "%.6f", f/r}')" -i "$dir/tmp.avi" -an \
      -c:v dnxhd -profile:v dnxhr_lb -pix_fmt yuv422p "$dir/${name}_${shot}_${from}-${to}.mov" && rm -f "$dir/tmp.avi"
    echo "wrote $dir/${name}_${shot}_${from}-${to}.mov" ;;
  stills)
    exec "$GODOT" --path . --windowed --resolution 1920x1080 -- --shots-test="$(pwd)/takes/stills" ;;
  *)
    sed -n '2,9p' "$0"; exit 1 ;;
esac
