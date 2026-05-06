#!/bin/sh
#
#    optimize-picture shaves bytes off your jpg and png files while keeping their pixels and metadata intact!
#    Copyright (C) 2026 Otso Rajala <ojrajala@gmail.com>
#
#    This program is free software: you can redistribute it and/or modify
#    it under the terms of the GNU General Public License as published by
#    the Free Software Foundation, either version 3 of the License, or
#    (at your option) any later version.
#
#    This program is distributed in the hope that it will be useful,
#    but WITHOUT ANY WARRANTY; without even the implied warranty of
#    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#    GNU General Public License for more details.
#
#    You should have received a copy of the GNU General Public License
#    along with this program.  If not, see <https://www.gnu.org/licenses/>.
#

# Treat unset variables as an error
set -u

# --- Global Variables ---
RECURSIVE=0
LOGGING=0
LOG_FILE=""

# Temporary file to store saved bytes safely across subshell boundaries
TMP_SAVINGS="/tmp/opt_savings_$$"
# Ensure temp file is cleaned up if the script finishes or is interrupted
trap 'rm -f "$TMP_SAVINGS"' EXIT HUP INT QUIT TERM
echo 0 > "$TMP_SAVINGS"

# --- Functions ---
print_usage() {
    echo "Usage: $0 [-h] [-r] [-L] <file_or_dir> [file_or_dir ...]"
    echo "Optimizes PNG and JPEG files losslessly, preserving metadata and pixels."
    echo ""
    echo "Options:"
    echo "  -h    Show this help message and exit."
    echo "  -r    Recursively process directories."
    echo "  -L    Enable logging to 'optimized-images.log'."
    echo "        (Logs to the current directory, or user home if not writable)."
}

# Resolves an absolute path reliably in POSIX sh
get_abs_path() {
    dir=$(dirname "$1")
    base=$(basename "$1")
    abs_dir=$(cd "$dir" >/dev/null 2>&1 && pwd)
    echo "$abs_dir/$base"
}

process_file() {
    file="$1"

    # Verify it is a regular file
    [ ! -f "$file" ] && return

    # Case-insensitive check for supported extensions
    case "$file" in
        *.[jJ][pP][gG] | *.[jJ][pP][eE][gG])
            # -q suppresses the tool's standard output so we can format our own
            cmd="jpegoptim -p --strip-none -q"
            ;;
        *.[pP][nN][gG])
            cmd="optipng -preserve -o2 -quiet"
            ;;
        *)
            return ;; # Not a supported image, silently skip
    esac

    abs_path=$(get_abs_path "$file")

    # Get original size (tr removes leading spaces added by wc on macOS/BSD)
    old_size=$(wc -c < "$file" | tr -d ' ')

    # Run the optimization
    $cmd "$file" >/dev/null 2>&1

    # Get new size
    new_size=$(wc -c < "$file" | tr -d ' ')

    saved=$((old_size - new_size))

    # Append savings to our temp file for final calculation
    echo "$saved" >> "$TMP_SAVINGS"

    # Console output
    printf "Optimized: %s | Original: %s B | New: %s B\n" "$file" "$old_size" "$new_size"

    # Log output (Append mode '>>' guarantees we don't overwrite existing logs)
    if [ "$LOGGING" -eq 1 ]; then
        printf "%s - Saved: %s B\n" "$abs_path" "$saved" >> "$LOG_FILE"
    fi
}

# --- Argument Parsing ---
while getopts "rLh" opt; do
    case "$opt" in
        r) RECURSIVE=1 ;;
        L) LOGGING=1 ;;
        h) print_usage; exit 0 ;;
        *) print_usage >&2; exit 1 ;;
    esac
done
shift $((OPTIND - 1))

# Check if targets were provided
if [ "$#" -eq 0 ]; then
    print_usage >&2
    exit 1
fi

# Verify dependencies
for dep in jpegoptim optipng; do
    if ! command -v "$dep" >/dev/null 2>&1; then
        echo "Error: Required command '$dep' is not installed." >&2
        exit 1
    fi
done

# --- Setup Logging ---
if [ "$LOGGING" -eq 1 ]; then
    # -w checks if the directory is writable
    if [ -w "." ]; then
        LOG_FILE="$(pwd)/optimized-images.log"
    elif [ -w "$HOME" ]; then
        LOG_FILE="$HOME/optimized-images.log"
    else
        echo "Warning: Cannot write to current directory or $HOME. Logging disabled." >&2
        LOGGING=0
    fi
fi

# --- Process Targets ---
for target in "$@"; do
    if [ -f "$target" ]; then
        process_file "$target"
    elif [ -d "$target" ]; then
        if [ "$RECURSIVE" -eq 1 ]; then
            # find all files recursively and pipe into a read loop
            find "$target" -type f | while IFS= read -r f; do
                process_file "$f"
            done
        else
            # Default behavior: process files in directory only (no recursion)
            for f in "$target"/*; do
                [ -f "$f" ] && process_file "$f"
            done
        fi
    else
        echo "Warning: '$target' not found or is invalid. Skipping." >&2
    fi
done

# --- Final Calculation & Output ---
TOTAL_SAVED=0
# Read through our safe temporary file to accumulate total bytes saved
while IFS= read -r val; do
    TOTAL_SAVED=$((TOTAL_SAVED + val))
done < "$TMP_SAVINGS"

SUMMARY="Total size saved: $TOTAL_SAVED bytes"

echo "----------------------------------------"
echo "$SUMMARY"

if [ "$LOGGING" -eq 1 ]; then
    echo "----------------------------------------" >> "$LOG_FILE"
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $SUMMARY" >> "$LOG_FILE"
    echo "" >> "$LOG_FILE"
fi
