#!/usr/bin/env sh

# Synopsis:
# Build the program in a folder once, so that bin/run-program.sh can run it many times.

# Arguments:
# $1: path to the folder that holds the program, with main.ua as its entry file

# Output:
# Nothing if the program compiles.
# Otherwise Uiua's errors on the error output, each error as @error_raised on the calls pipe, and exit code 1.
# The built program is left in .build/main.uasm inside the folder.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ $# -lt 1 ]; then
    echo "usage: $0 path/to/program/folder/" >&2
    exit 1
fi

# A failed build sends its errors as events on this descriptor.
events_fd=
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    printf '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n' >&9
    events_fd=9
fi

cd "$1" || exit 1

# Compiling runs none of the program, so it has no use for the caller's pipes.
unset INTEROP_CALLS INTEROP_REPLIES

mkdir -p .build

# Compile the program as the student wrote it, so an error shows the student's own text.
# worlds-uiua compiles as `uiua build` does, with the same version of Uiua.
WORLDS_EVENTS_FD="${events_fd}" worlds-uiua build main.ua .build/main.uasm || exit 1

# A caller's library can come with preprocess.awk, which rewrites the program
# so that each call to the library carries its line number.
# The rewritten copy is compiled in .build, under the name main.ua, with the files it imports next to it.
# If it doesn't compile, the program runs as the student wrote it.
if [ -f preprocess.awk ] &&
    cp ./*.ua .build/ &&
    awk -f preprocess.awk main.ua > .build/main.ua &&
    (cd .build && worlds-uiua build main.ua line-numbers.uasm) > /dev/null 2>&1; then
    mv .build/line-numbers.uasm .build/main.uasm
fi

exit 0
