# Shared by setup and reset. Keep running independent steps after failures.
run_failures=()

_record_failure() {
    local message
    printf -v message "$@"
    run_failures+=("$message")
    printfc "$RED" "%s" "$message"
}

_finish_run() {
    local message
    (( ${#run_failures[@]} )) || return 0
    printfc "$RED" "\n%s finished with %d failure(s)" "$1" "${#run_failures[@]}"
    for message in "${run_failures[@]}"; do
        printfc "$RED" "  - %s" "$message"
    done
    return 1
}
