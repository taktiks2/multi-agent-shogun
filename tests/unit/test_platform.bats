#!/usr/bin/env bats
# test_platform.bats — lib/platform.sh ユニットテスト
# macOS/Linux/WSL プラットフォーム抽象化レイヤーのテスト

setup() {
    TEST_TMP="$(mktemp -d)"
    PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
    source "$PROJECT_ROOT/lib/platform.sh"
}

teardown() {
    rm -rf "$TEST_TMP"
}

# ─── detect_os ───

@test "detect_os returns a valid platform string" {
    local os
    os=$(detect_os)
    [[ "$os" =~ ^(macos|linux|wsl|unknown)$ ]]
}

@test "detect_os result is consistent across calls" {
    local os1 os2
    os1=$(detect_os)
    os2=$(detect_os)
    [ "$os1" = "$os2" ]
}

# ─── is_macos / is_linux / is_wsl ───

@test "exactly one of is_macos or is_linux returns true on real system" {
    local os
    os=$(detect_os)
    if [ "$os" = "macos" ]; then
        is_macos
        ! is_wsl
    elif [ "$os" = "wsl" ]; then
        is_wsl
        is_linux
        ! is_macos
    elif [ "$os" = "linux" ]; then
        is_linux
        ! is_macos
        ! is_wsl
    fi
}

# ─── file_watch_cmd ───

@test "file_watch_cmd returns 2 on timeout (no modification)" {
    local watchfile="$TEST_TMP/watched.txt"
    echo "initial" > "$watchfile"

    run file_watch_cmd 2 "$watchfile"
    [ "$status" -eq 2 ]
}

@test "file_watch_cmd returns 0 when file is modified" {
    local watchfile="$TEST_TMP/watched.txt"
    echo "initial" > "$watchfile"

    # Modify file after 1 second in background
    ( sleep 1 && echo "modified" > "$watchfile" ) &

    run file_watch_cmd 10 "$watchfile"
    [ "$status" -eq 0 ]
}

# ─── _flock_fd ───

@test "_flock_fd acquires lock and runs inner command" {
    local lockfile="$TEST_TMP/test.lock"
    local outfile="$TEST_TMP/output.txt"

    (
        _flock_fd -x 200
        echo "locked" > "$outfile"
    ) 200>"$lockfile"

    [ -f "$outfile" ]
    [ "$(cat "$outfile")" = "locked" ]
}

@test "_flock_fd blocks concurrent access" {
    local lockfile="$TEST_TMP/test.lock"
    local outfile="$TEST_TMP/order.txt"
    > "$outfile"

    # First process: hold lock for 2 seconds
    (
        _flock_fd -x 200
        echo "first" >> "$outfile"
        sleep 2
    ) 200>"$lockfile" &
    local pid1=$!

    # Wait a bit to ensure first process has the lock
    sleep 0.5

    # Second process: should block until first releases
    (
        _flock_fd -x 200
        echo "second" >> "$outfile"
    ) 200>"$lockfile" &
    local pid2=$!

    wait $pid1
    wait $pid2

    # First should always be before second
    local first_line
    first_line=$(head -n1 "$outfile")
    [ "$first_line" = "first" ]
}

# ─── iso_timestamp ───

@test "iso_timestamp returns ISO 8601 format" {
    local ts
    ts=$(iso_timestamp)
    # Match: 2026-02-11T12:34:56+09:00 or similar
    [[ "$ts" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2} ]]
}

# ─── portable_sed_i ───

@test "portable_sed_i modifies file in place" {
    local testfile="$TEST_TMP/sedtest.txt"
    echo "hello world" > "$testfile"

    portable_sed_i "s/hello/goodbye/" "$testfile"

    [ "$(cat "$testfile")" = "goodbye world" ]
}

@test "portable_sed_i handles multiple expressions" {
    local testfile="$TEST_TMP/sedtest.txt"
    printf "line1\nline2\nline3\n" > "$testfile"

    portable_sed_i "s/line1/LINE1/" "$testfile"

    local first_line
    first_line=$(head -n1 "$testfile")
    [ "$first_line" = "LINE1" ]
}

# ─── file_watch_tool_name (helper for process detection) ───

@test "file_watch_tool_name returns inotifywait or fswatch" {
    local tool
    tool=$(file_watch_tool_name)
    [[ "$tool" =~ ^(inotifywait|fswatch)$ ]]
}
