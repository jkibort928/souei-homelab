#!/bin/bash

# Exit immediately if a command exits with a non-zero status
set -e

# Check if a local file is provided
if [ -z "$1" ]; then
  echo "Error: No local file specified."
  echo "Usage: $0 \"local_file_name.mkv\""
  exit 1
fi

LOCAL_FILE="$1"

# Extract file details for naming
FILENAME=$(basename "$LOCAL_FILE")
BASENAME="${FILENAME%.*}"
OUTPUT_FILE="${BASENAME}_Optimized.mkv"

echo "=== Transcoding $FILENAME ==="
ffmpeg -i "$LOCAL_FILE" \
  -map 0 \
  -c:v libx265 \
  -crf 20 \
  -preset medium \
  -pix_fmt yuv420p10le \
  -c:a copy \
  -c:s copy \
  "$OUTPUT_FILE"

echo "=== Done! Output is ready for sftp: $OUTPUT_FILE ==="