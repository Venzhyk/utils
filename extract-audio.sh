#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   ./extract-audio.sh [directory]
# Examples:
#   ./extract-audio.sh            # run in current dir
#   ./extract-audio.sh Meditations

# Config
DIR="${1:-.}"
VERBOSE=${VERBOSE:-1}    # 0=quiet, 1=info, 2=trace
BITRATE="${BITRATE:-}"   # e.g. "192k" to force CBR; otherwise leave empty to use VBR
VBR_QUALITY="${VBR_QUALITY:-2}"  # libmp3lame qscale 0..9 (0=best)

# Enable tracing only when requested
if [[ "${VERBOSE}" -ge 2 ]]; then
  set -x
fi

log_info() { [[ "${VERBOSE}" -ge 1 ]] && printf "[INFO] %s\n" "$*"; }
log_warn() { printf "[WARN] %s\n" "$*" >&2; }
log_err()  { printf "[ERROR] %s\n" "$*" >&2; }

# Ensure bash is used (array and process-substitution)
if [[ -z "${BASH_VERSION:-}" ]]; then
  log_err "Please run with bash: bash ./extract-audio.sh"
  exit 2
fi

# Dependencies
if ! command -v ffmpeg >/dev/null 2>&1 || ! command -v ffprobe >/dev/null 2>&1; then
  log_err "ffmpeg and ffprobe are required in PATH."
  exit 3
fi

# Video extensions to search (case-insensitive)
VIDEO_EXTS=(mp4 mkv mov avi webm flv mpeg mpg wmv m4v 3gp ts ogv m2ts mts rm vob asf mxf)

# Build the find expression string (portable)
find_expr="\( "
first=1
for ext in "${VIDEO_EXTS[@]}"; do
  if [[ $first -eq 1 ]]; then
    find_expr+=" -iname '*.${ext}'"
    first=0
  else
    find_expr+=" -o -iname '*.${ext}'"
  fi
done
find_expr+=" \)"

log_info "Searching for video files in: ${DIR}"

# Use find -print0 and read -d '' to handle any filenames safely
file_count=0
while IFS= read -r -d '' file; do
  # strip leading ./ if present when find returned relative paths
  # (find may return e.g. ./file.mp4). Normalize to plain path.
  if [[ "$file" == ./* ]]; then
    file="${file#./}"
  fi

  ((file_count++))
  base="${file%.*}"
  out="${base}.mp3"

  log_info "Processing: $file"

  if [[ -e "$out" ]]; then
    log_info "Skipping (output exists): $out"
    continue
  fi

  # detect first audio codec
  codec=$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name \
          -of default=nokey=1:noprint_wrappers=1 "$file" || true)

  if [[ -z "$codec" ]]; then
    log_warn "No audio stream found: $file"
    continue
  fi

  log_info "Detected audio codec: $codec"

  if [[ "$codec" == "mp3" ]]; then
    log_info "Copying mp3 stream → $out"
    ffmpeg -y -v error -i "$file" -map 0:a:0 -c:a copy -vn "$out"
  else
    log_info "Converting to mp3 ($codec → mp3) → $out"
    if [[ -n "$BITRATE" ]]; then
      ffmpeg -y -v error -i "$file" -map 0:a:0 -c:a libmp3lame -b:a "$BITRATE" -vn "$out"
    else
      ffmpeg -y -v error -i "$file" -map 0:a:0 -c:a libmp3lame -q:a "${VBR_QUALITY}" -vn "$out"
    fi
  fi

  log_info "✓ Extracted: $out"

done < <(cd "$DIR" && eval "find . -maxdepth 1 -type f ${find_expr} -print0")

if [[ $file_count -eq 0 ]]; then
  log_info "No video files found in: ${DIR}"
else
  log_info "Done. Processed ${file_count} file(s) in ${DIR}."
fi