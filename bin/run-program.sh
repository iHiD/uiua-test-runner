#!/usr/bin/env sh

# Synopsis:
# Run the program in a folder once, after bin/build-program.sh has built it.

# Arguments:
# $1: path to the folder that holds the program, with main.ua as its entry file

# Environment:
# INTEROP_CALLS and INTEROP_REPLIES are the paths of two named pipes, set by the caller.
# The program inherits them, and its library uses them to talk to the caller.

# Output:
# The program's output, error output and exit code.

# Example:
# INTEROP_CALLS=/tmp/calls INTEROP_REPLIES=/tmp/replies ./bin/run-program.sh path/to/program/folder/

if [ $# -lt 1 ]; then
    echo "usage: $0 path/to/program/folder/" >&2
    exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    printf '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n' >&9
    # worlds-uiua sends the lines, bindings, errors and prints of main.ua on this descriptor.
    export WORLDS_EVENTS_FD=9
fi

cd "$1" || exit 1

if [ ! -f .build/main.uasm ]; then
    echo "The program has not been built. Run bin/build-program.sh first." >&2
    exit 1
fi

exec worlds-uiua run .build/main.uasm
