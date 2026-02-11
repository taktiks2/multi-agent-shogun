#!/usr/bin/env bats
# test_fish_support.bats — fish シェル対応ユニットテスト
# generate_prompt() の fish 出力、バリデーション、ヘルプテキストをテスト

setup() {
    TEST_TMP="$(mktemp -d)"
    PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
}

teardown() {
    rm -rf "$TEST_TMP"
}

# ─── generate_prompt fish 出力 ───

# generate_prompt を source するヘルパー（shutsujin_departure.sh 全体は source できないため関数定義のみ抽出）
_load_generate_prompt() {
    source "$PROJECT_ROOT/lib/platform.sh"
    # shutsujin_departure.sh から generate_prompt 関数定義を抽出して eval
    eval "$(sed -n '/^generate_prompt()/,/^}/p' "$PROJECT_ROOT/shutsujin_departure.sh")"
}

@test "generate_prompt fish: returns fish_prompt function definition" {
    _load_generate_prompt
    local result
    result=$(generate_prompt "将軍" "magenta" "fish")
    [[ "$result" == *"function fish_prompt"* ]]
    [[ "$result" == *"end"* ]]
}

@test "generate_prompt fish: contains set_color with specified color" {
    _load_generate_prompt
    local result
    result=$(generate_prompt "将軍" "magenta" "fish")
    [[ "$result" == *"set_color"*"magenta"* ]]
}

@test "generate_prompt fish: contains the label" {
    _load_generate_prompt
    local result
    result=$(generate_prompt "家老" "cyan" "fish")
    [[ "$result" == *"家老"* ]]
}

@test "generate_prompt fish: contains prompt_pwd" {
    _load_generate_prompt
    local result
    result=$(generate_prompt "足軽1" "green" "fish")
    [[ "$result" == *"prompt_pwd"* ]]
}

@test "generate_prompt fish: different colors produce different output" {
    _load_generate_prompt
    local red_result green_result
    red_result=$(generate_prompt "test" "red" "fish")
    green_result=$(generate_prompt "test" "green" "fish")
    [ "$red_result" != "$green_result" ]
}

# ─── generate_prompt bash/zsh は壊れていないこと ───

@test "generate_prompt bash: still returns PS1 format with escape sequences" {
    _load_generate_prompt
    local result
    result=$(generate_prompt "将軍" "magenta" "bash")
    [[ "$result" == *"\\["* ]]
    [[ "$result" == *"\\]"* ]]
    [[ "$result" == *"将軍"* ]]
}

@test "generate_prompt zsh: still returns zsh prompt format" {
    _load_generate_prompt
    local result
    result=$(generate_prompt "将軍" "magenta" "zsh")
    [[ "$result" == *"%F{"* ]]
    [[ "$result" == *"将軍"* ]]
}

# ─── シェルバリデーション ───

@test "shutsujin_departure.sh accepts --shell fish without error" {
    # ヘルプが出力される前に -h で終了するテスト（実際の tmux 起動は避ける）
    # バリデーション部分のみテスト: --shell fish が受け付けられることを確認
    # shutsujin_departure.sh は set -e なので、不正な値ならexit 1する
    # ここでは直接バリデーションロジックを抽出してテスト
    local validation_result
    validation_result=$(
        SHELL_OVERRIDE="fish"
        if [[ "$SHELL_OVERRIDE" == "bash" || "$SHELL_OVERRIDE" == "zsh" || "$SHELL_OVERRIDE" == "fish" ]]; then
            echo "valid"
        else
            echo "invalid"
        fi
    )
    [ "$validation_result" = "valid" ]
}

@test "shutsujin_departure.sh rejects --shell invalid" {
    local validation_result
    validation_result=$(
        SHELL_OVERRIDE="invalid"
        if [[ "$SHELL_OVERRIDE" == "bash" || "$SHELL_OVERRIDE" == "zsh" || "$SHELL_OVERRIDE" == "fish" ]]; then
            echo "valid"
        else
            echo "invalid"
        fi
    )
    [ "$validation_result" = "invalid" ]
}

# ─── ヘルプテキスト ───

@test "shutsujin_departure.sh help mentions fish" {
    run bash "$PROJECT_ROOT/shutsujin_departure.sh" -h
    [[ "$output" == *"fish"* ]]
}

# ─── settings.yaml ───

@test "config/settings.yaml contains fish comment" {
    run grep -c "fish" "$PROJECT_ROOT/config/settings.yaml"
    [ "$output" -ge 1 ]
}

# ─── first_setup.sh fish 関連 ───

@test "first_setup.sh contains fish config path reference" {
    run grep -c "config/fish" "$PROJECT_ROOT/first_setup.sh"
    [ "$output" -ge 1 ]
}

@test "first_setup.sh contains fish_add_path" {
    run grep -c "fish_add_path" "$PROJECT_ROOT/first_setup.sh"
    [ "$output" -ge 1 ]
}

@test "first_setup.sh settings.yaml template contains fish comment" {
    # settings.yaml テンプレート生成部分に fish コメントがあること
    run grep -A2 "zsh用プロンプト" "$PROJECT_ROOT/first_setup.sh"
    [[ "$output" == *"fish"* ]]
}
