#!/usr/bin/env sh

# Synopsis:
# Test bin/build-program.sh and bin/run-program.sh by building the programs in
# program-tests and running one of them with a stand-in for the caller on the
# other end of the two named pipes.

# Output:
# One line per test, and the differences for each test that fails.

# Example:
# ./bin/run-program-tests.sh

exit_code=0

report() {
    if [ "$2" = "$3" ]; then
        echo "$1: passed"
    else
        echo "$1: failed"
        echo "expected '$2', got '$3'"
        exit_code=1
    fi
}

# Copies a program to a new folder, because the build writes into the program's folder.
copy_of() {
    copy=$(mktemp -d)
    cp "program-tests/$1"/* "${copy}"
    echo "${copy}"
}

# Copies a program's main.ua to a new folder, next to the maze's library.
maze_program() {
    copy=$(copy_of maze)
    cp "program-tests/$1/main.ua" "${copy}"
    bin/build-program.sh "${copy}" > /dev/null 2>&1
    echo "${copy}"
}

# Runs the program, answers each call with the next argument (or "ok" once
# they run out), and compares the calls, the output and the exit code.
check() {
    name="$1"
    program_dir="$2"
    expected=$(printf 'calls:\n%b\noutput:\n%s\nexit code: %s' "$3" "$4" "$5")
    shift 5
    work_dir=$(mktemp -d)
    mkfifo "${work_dir}/calls" "${work_dir}/replies"
    : > "${work_dir}/received"

    INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
        bin/run-program.sh "${program_dir}" > "${work_dir}/output" 2>&1 &
    pid=$!

    exec 3< "${work_dir}/calls" 4> "${work_dir}/replies"
    while IFS= read -r line <&3; do
        printf '%s\n' "${line}" >> "${work_dir}/received"
        case "${line}" in @*) continue ;; esac
        printf '%b\n' "${1:-ok}" >&4
        [ $# -gt 0 ] && shift
    done
    exec 3<&- 4>&-

    wait "${pid}"
    actual_exit_code=$?
    actual=$(printf 'calls:\n%s\noutput:\n%s\nexit code: %s' "$(cat "${work_dir}/received")" "$(cat "${work_dir}/output")" "${actual_exit_code}")
    report "${name}" "${expected}" "${actual}"
}

maze=$(copy_of maze)
output=$(bin/build-program.sh "${maze}" 2>&1)
report "a program that compiles builds with no output" "0: " "$?: ${output}"

check "calls carry their lines and replies reach the program" "${maze}" \
    '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\nprogram_started\t0\n@line_started\t3\nmove\t3\n@line_started\t7\ncan_move\t7\n@line_started\t4\n@line_started\t6\nturn_left\t6\n@line_started\t8\n@stdout_written\t8\tfinished\\n\n@line_started\t9' "finished" 3 \
    'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" "${maze}" \
    '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\nprogram_started\t0\n@line_started\t3\nmove\t3\n@line_started\t7\ncan_move\t7\n@line_started\t4\n@line_started\t5\nturn_right\t5\n@line_started\t8\n@stdout_written\t8\tfinished\\n\n@line_started\t9' "finished" 3 \
    'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" "${maze}" \
    '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\nprogram_started\t0\n@line_started\t3\nmove\t3' "" 1 \
    'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" "${maze}" \
    '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\nprogram_started\t0\n@line_started\t3\nmove\t3' "" 0 \
    'ok' 'done'

lines=$(maze_program lines)
check "lines, bindings and loop passes are sent as they run" "${lines}" \
    '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\nprogram_started\t0\n@line_started\t2\n@variable_changed\t2\tSteps\t2\n@line_started\t8\n@line_started\t3\nmove\t3\n@line_started\t3\nmove\t3\n@line_started\t9\ncan_move\t9\n@variable_changed\t9\tFree\t1\n@line_started\t10\n@line_started\t5\nturn_left\t5\n@line_started\t6\nturn_left\t6\n@line_started\t11\n@stdout_written\t11\tpass\\n\n@line_started\t11\n@stdout_written\t11\tpass\\n' "pass
pass" 0 \
    'ok' 'ok' 'ok' 'ok\ttrue'

limit=$(maze_program line-limit)
# The world call on line 5 gives the loop on line 2 a value that is only known at run time,
# so Uiua can't work the loop out while it compiles. Its body takes turns on lines 3 and 4.
lines_sent=$(seq 9998 | awk '{ printf "@line_started\\t%d\\n", NR % 2 ? 3 : 4 }')
check "after 10,000 lines the program goes on with no line events" "${limit}" \
    "@launched\\tprograms.stdout\\tprograms.executed_lines\\tprograms.structured_errors\\tprograms.stdout_per_line\\nprogram_started\\t0\\n@line_started\\t5\\ncan_move\\t5\\n@line_started\\t2\\n${lines_sent}@lines_stopped\\t3\\nmove\\t6" "" 0 \
    'ok' 'ok\ttrue'

prints=$(maze_program prints)
check "each print is sent with the line it was written on" "${prints}" \
    '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\nprogram_started\t0\n@line_started\t7\n@line_started\t4\n@stdout_written\t4\thalf\\n\n@line_started\t5\n@line_started\t2\n@stdout_written\t7\t9\\n\n@line_started\t8\n@stdout_written\t8\ta\n@line_started\t8\n@stdout_written\t8\ta\n@line_started\t9\n@stdout_written\t9\t[1 2]\\n\n@line_started\t10\nmove\t10\n@line_started\t11\n@stdout_written\t11\tmulti\\nline\\n' \
    "$(printf 'half\n9\naa[1 2]\nmulti\nline')" 0

broken=$(copy_of compile-error)
output=$(bin/build-program.sh "${broken}" 2>&1)
status=$?
report "a compile error fails the build" 1 "${status}"
report "a compile error names its line" "  at main.ua:3:1" "$(echo "${output}" | grep 'main.ua')"

# Builds a program with a file in place of the calls pipe, and prints the events after @launched.
build_events() {
    events=$(mktemp)
    INTEROP_CALLS="${events}" bin/build-program.sh "$1" > /dev/null 2>&1
    tail -n +2 "${events}"
}

report "a compile error is sent as data" \
    "$(printf '@error_raised\tcompile\t3\t\tUnknown identifier `Moev`\tfile\tmain.ua\tstart_column\t1\tend_line\t3\tend_column\t5')" \
    "$(build_events "${broken}")"

report "a syntax error is sent with the parse error's kind as its type" \
    "$(printf '@error_raised\tsyntax\t3\tExpected\tExpected term or `)`\tfile\tmain.ua\tstart_column\t9\tend_line\t4\tend_column\t1')" \
    "$(build_events "$(copy_of syntax-error)")"

failing=$(maze_program runtime-error)
check "a run-time error is sent with the functions it was inside" "${failing}" \
    '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\nprogram_started\t0\n@line_started\t6\nmove\t6\n@line_started\t7\n@line_started\t3\nturn_left\t3\n@line_started\t4\n@error_raised\truntime\t4\tassert\todd\tfile\tmain.ua\tstart_column\t3\tend_line\t4\tend_column\t4\n@error_frame_added\t7\tmain.ua\tTurn' \
    "$(printf 'Error: odd\n  at main.ua:4:3\n4 |   ⍤"odd" =0◿2\n      ─\n  in Turn at main.ua:7:1')" 1

output=$(bin/run-program.sh "${broken}" 2>&1)
report "a program that was not built does not run" \
    "1: The program has not been built. Run bin/build-program.sh first." "$?: ${output}"

exit ${exit_code}
