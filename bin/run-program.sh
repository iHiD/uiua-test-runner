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

cd "$1" || exit 1

if [ ! -f .build/main.uasm ]; then
    echo "The program has not been built. Run bin/build-program.sh first." >&2
    exit 1
fi

exec uiua run .build/main.uasm
