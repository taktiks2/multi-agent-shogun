#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════
# lib/platform.sh — Cross-platform abstraction layer
# macOS / Linux / WSL2 の差異を吸収する共通関数群
#
# 提供関数:
#   detect_os()          → "macos" | "linux" | "wsl"
#   is_macos()           → 0=true / 1=false
#   is_wsl()             → 0=true / 1=false
#   is_linux()           → 0=true / 1=false (wsl含む)
#   file_watch_cmd()     → inotifywait/fswatch抽象化
#   file_watch_tool_name() → "inotifywait" | "fswatch"
#   _flock_fd()          → bash flock / Python fcntl.flock()
#   iso_timestamp()      → ISO 8601 タイムスタンプ
#   portable_sed_i()     → GNU/BSD sed -i 抽象化
# ═══════════════════════════════════════════════════════════════

# ─── OS Detection ───
# Cache result to avoid repeated detection
_PLATFORM_OS=""

detect_os() {
    if [ -n "$_PLATFORM_OS" ]; then
        echo "$_PLATFORM_OS"
        return 0
    fi
    case "$(uname -s)" in
        Darwin)
            _PLATFORM_OS="macos"
            ;;
        Linux)
            if grep -qi microsoft /proc/version 2>/dev/null; then
                _PLATFORM_OS="wsl"
            else
                _PLATFORM_OS="linux"
            fi
            ;;
        *)
            _PLATFORM_OS="unknown"
            ;;
    esac
    echo "$_PLATFORM_OS"
}

is_macos() { [ "$(detect_os)" = "macos" ]; }
is_wsl()   { [ "$(detect_os)" = "wsl" ]; }
is_linux() {
    local os
    os=$(detect_os)
    [ "$os" = "linux" ] || [ "$os" = "wsl" ]
}

# ─── File Watching ───
# file_watch_cmd <timeout_sec> <file_path>
# Blocks until file is modified or timeout.
# Returns: 0=event detected, 1=inode changed (Linux only), 2=timeout
file_watch_cmd() {
    local timeout_sec="$1"
    local file_path="$2"

    if is_macos; then
        _file_watch_fswatch "$timeout_sec" "$file_path"
    else
        _file_watch_inotify "$timeout_sec" "$file_path"
    fi
}

_file_watch_inotify() {
    local timeout_sec="$1"
    local file_path="$2"
    inotifywait -q -t "$timeout_sec" -e modify -e close_write "$file_path" 2>/dev/null
    # rc=0: event, rc=1: inode changed (atomic write), rc=2: timeout
}

_file_watch_fswatch() {
    local timeout_sec="$1"
    local file_path="$2"
    local fswatch_pid=""
    local sleep_pid=""
    local rc=0

    # fswatch -1: exit after first event. --latency 1: prevent FSEvents false positives
    fswatch -1 --latency 1 "$file_path" >/dev/null 2>&1 &
    fswatch_pid=$!

    # Background timeout killer
    ( sleep "$timeout_sec" && kill "$fswatch_pid" 2>/dev/null ) &
    sleep_pid=$!

    wait "$fswatch_pid" 2>/dev/null
    rc=$?

    # Cancel timeout if fswatch exited naturally (event detected)
    kill "$sleep_pid" 2>/dev/null
    wait "$sleep_pid" 2>/dev/null

    # SIGTERM=143, SIGKILL=137 → map to timeout (rc=2)
    if [ "$rc" -eq 143 ] || [ "$rc" -eq 137 ]; then
        return 2
    fi
    return 0
}

# file_watch_tool_name — returns the name of the file watching tool for this platform
file_watch_tool_name() {
    if is_macos; then
        echo "fswatch"
    else
        echo "inotifywait"
    fi
}

# ─── File Locking ───
# _flock_fd <-x|-s> <fd_number>
# Drop-in replacement for bash `flock` command.
# On Linux: delegates to native flock.
# On macOS: uses Python fcntl.flock() on the inherited FD.
#
# Usage (same pattern as existing code):
#   ( _flock_fd -x 200; ... ) 200>"$LOCKFILE"
_flock_fd() {
    local mode="$1"
    local fd="$2"

    if command -v flock &>/dev/null; then
        # Linux: native flock command
        flock "$mode" "$fd"
    else
        # macOS: Python fcntl.flock() on inherited FD
        local lock_type="fcntl.LOCK_EX"
        [ "$mode" = "-s" ] && lock_type="fcntl.LOCK_SH"
        python3 -c "
import fcntl
fcntl.flock($fd, $lock_type)
"
    fi
}

# ─── ISO Timestamp ───
# iso_timestamp — returns ISO 8601 timestamp with timezone offset
iso_timestamp() {
    # Try GNU date first (Linux, macOS Sequoia+)
    if date -Iseconds 2>/dev/null; then
        return 0
    fi
    # Fallback: Python (older macOS)
    python3 -c "from datetime import datetime; print(datetime.now().astimezone().replace(microsecond=0).isoformat())"
}

# ─── Portable sed -i ───
# portable_sed_i <expression> <file>
# Handles GNU sed (-i) vs BSD sed (-i '') difference.
portable_sed_i() {
    if is_macos; then
        sed -i '' "$@"
    else
        sed -i "$@"
    fi
}

# ─── Portable timeout ───
# If GNU timeout (or gtimeout) is not available, provide a shell function fallback.
# Usage is identical to GNU timeout: timeout DURATION COMMAND [ARGS...]
if ! command -v timeout &>/dev/null; then
    if command -v gtimeout &>/dev/null; then
        timeout() { gtimeout "$@"; }
    else
        timeout() {
            local duration="$1"; shift
            perl -e '
                alarm shift @ARGV;
                $SIG{ALRM} = sub { kill "TERM", $pid; exit 124 };
                $pid = fork // die "fork: $!";
                if ($pid == 0) { exec @ARGV or die "exec: $!" }
                waitpid($pid, 0);
                exit($? >> 8);
            ' "$duration" "$@"
        }
    fi
fi
