#!/usr/bin/env zsh
# Hermetic tests for bp (lib/common/68-helpers-rbw.zsh): verifies unlock order,
# fzf selection dispatch (password, username, TOTP, custom field, auto-select),
# secret-free preview rendering, and clipboard routing without touching any
# live vault or system clipboard.

if ! jq_bin=$(path=(${path:#*/mise/shims}) whence -p jq || mise which jq 2>/dev/null); then
    print "FAIL jq is not installed; install jq to run this test"
    exit 1
fi
zsh_bin=$(whence -p zsh)

repo=${0:A:h:h}
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

stub_bin=$scratch/bin
state=$scratch/state
mkdir -p "$stub_bin" "$state"

cat >"$stub_bin/rbw" <<'EOF'
#!/usr/bin/env zsh
state=${TEST_STATE_DIR:?}
print -r -- "rbw $*" >>"$state/log"
case "$1" in
    unlocked)
        [[ -f $state/unlocked ]] && exit 0
        exit 1
        ;;
    unlock)
        if [[ -f $state/fail_unlock ]]; then
            print -u2 "unlock cancelled"
            exit 1
        fi
        : >"$state/unlocked"
        exit 0
        ;;
    list)
        if [[ -f $state/empty_vault ]]; then
            exit 0
        fi
        printf '%s\t%s\t%s\t%s\n' "id-1" "GitHub Work" "alice@example.com" "Work"
        printf '%s\t%s\t%s\t%s\n' "id-2" "Reprompt Bank" "bob@example.com" "Finance"
        exit 0
        ;;
    get)
        shift
        if [[ $1 == "--list-fields" ]]; then
            printf 'Recovery Code\nPIN\n'
            exit 0
        elif [[ $1 == "--field" ]]; then
            field=$2
            id=$3
            print -r -- "field-val-${field}-${id}"
            exit 0
        else
            print -r -- "s3cr3t-pass-$1"
            exit 0
        fi
        ;;
    code)
        print -r -- "482910"
        exit 0
        ;;
    item)
        if [[ $2 == "get" && $3 == "--field" && $4 == "username" ]]; then
            print -r -- "alice@example.com"
            exit 0
        elif [[ $2 == "get" ]]; then
            if [[ $3 == "id-2" ]]; then
                exit 1
            fi
            cat <<'JSON'
{
  "id": "id-1",
  "name": "GitHub Work",
  "reprompt": 0,
  "notes": "SUPER-SECRET-NOTE",
  "login": {
    "username": "alice@example.com",
    "password": "SUPER-SECRET-PASSWORD",
    "totp": "otpauth://totp/SUPER-SECRET-SEED",
    "uris": [{"uri": "https://github.com"}]
  },
  "fields": [
    {"name": "Team", "value": "Platform", "type": 0},
    {"name": "API Token", "value": "SUPER-SECRET-TOKEN", "type": 1}
  ]
}
JSON
            exit 0
        fi
        ;;
esac
exit 1
EOF

cat >"$stub_bin/fzf" <<'EOF'
#!/usr/bin/env zsh
state=${TEST_STATE_DIR:?}
print -r -- "fzf $*" >>"$state/log"
local arg
for arg in "$@"; do
    if [[ $arg == --preview=* ]]; then
        print -r -- "${arg#--preview=}" >"$state/preview_cmd"
    fi
done
if [[ -f $state/fzf_rc ]]; then
    exit "$(<"$state/fzf_rc")"
fi
if [[ "$*" == *"Field>"* ]]; then
    print -r -- "Recovery Code"
    exit 0
fi
key=""
[[ -f $state/fzf_key ]] && key=$(<"$state/fzf_key")
first_line=$(head -n 1)
printf '%s\n%s\n' "$key" "$first_line"
EOF

cat >"$stub_bin/osc" <<'EOF'
#!/usr/bin/env zsh
state=${TEST_STATE_DIR:?}
print -r -- "osc $*" >>"$state/log"
cat >"$state/clip_osc"
EOF

cat >"$stub_bin/pbcopy" <<'EOF'
#!/usr/bin/env zsh
state=${TEST_STATE_DIR:?}
print -r -- "pbcopy" >>"$state/log"
cat >"$state/clip_pbcopy"
EOF

chmod +x "$stub_bin"/*

fail=0
reset_state() {
    rm -rf -- "${state:?}"/*(N)
    : >"$state/unlocked"
}

run_bp() {
    local extra_env=("${@:1:-1}")
    local bp_cmd=${@[-1]}
    env -i \
        HOME="$scratch" \
        PATH="$stub_bin:${jq_bin:h}:/usr/bin:/bin" \
        TEST_STATE_DIR="$state" \
        "${extra_env[@]}" \
        "$zsh_bin" -fc "source ${(q)repo}/lib/common/68-helpers-rbw.zsh && $bp_cmd" \
        >"$state/stdout" 2>"$state/stderr"
}

assert_eq() {
    local name=$1 got=$2 want=$3
    if [[ $got == "$want" ]]; then
        print "ok   $name"
    else
        print "FAIL $name (got: ${(qq)got}, want: ${(qq)want})"
        fail=1
    fi
}

# 1. Default enter copies password without trailing newline and hides secret from output
reset_state
print -n "enter" >"$state/fzf_key"
run_bp "SSH_TTY=/dev/pts/0" "bp"
rc=$?
assert_eq "enter exits 0" "$rc" "0"
assert_eq "enter copies exact password via osc" "$(<"$state/clip_osc")" "s3cr3t-pass-id-1"
assert_eq "enter prints plain outcome" "$(<"$state/stdout")" "Copied password for GitHub Work."
if grep -q "s3cr3t-pass-id-1" "$state/stdout" "$state/stderr"; then
    print "FAIL password leaked to stdout or stderr"
    fail=1
else
    print "ok   password not leaked to stdout or stderr"
fi

# 2. Auto-select (--select-1 leaves expect key empty) defaults to copying password
reset_state
: >"$state/fzf_key"
run_bp "SSH_TTY=/dev/pts/0" "bp GitHub"
assert_eq "auto-select copies password" "$(<"$state/clip_osc")" "s3cr3t-pass-id-1"

# 3. Ctrl-U copies username, Ctrl-T copies TOTP, Ctrl-F copies selected custom field
reset_state
print -n "ctrl-u" >"$state/fzf_key"
run_bp "SSH_TTY=/dev/pts/0" "bp"
assert_eq "ctrl-u copies username" "$(<"$state/clip_osc")" "alice@example.com"

reset_state
print -n "ctrl-t" >"$state/fzf_key"
run_bp "SSH_TTY=/dev/pts/0" "bp"
assert_eq "ctrl-t copies TOTP code" "$(<"$state/clip_osc")" "482910"

reset_state
print -n "ctrl-f" >"$state/fzf_key"
run_bp "SSH_TTY=/dev/pts/0" "bp"
assert_eq "ctrl-f copies chosen field" "$(<"$state/clip_osc")" "field-val-Recovery Code-id-1"

# 4. Locked vault unlocks before running fzf; failed unlock aborts before fzf
reset_state
rm -f "$state/unlocked"
print -n "enter" >"$state/fzf_key"
run_bp "SSH_TTY=/dev/pts/0" "bp"
assert_eq "locked vault unlocks and succeeds" "$?" "0"
unlock_line=$(grep -n "^rbw unlock$" "$state/log" | head -n 1 | cut -d: -f1)
fzf_line=$(grep -n "^fzf " "$state/log" | head -n 1 | cut -d: -f1)
if [[ -n $unlock_line && -n $fzf_line ]] && (( unlock_line < fzf_line )); then
    print "ok   rbw unlock runs before fzf"
else
    print "FAIL unlock did not precede fzf (unlock=$unlock_line fzf=$fzf_line)"
    fail=1
fi

reset_state
rm -f "$state/unlocked"
: >"$state/fail_unlock"
run_bp "SSH_TTY=/dev/pts/0" "bp"
rc=$?
assert_eq "failed unlock returns nonzero" "$rc" "1"
if grep -q "^fzf " "$state/log"; then
    print "FAIL fzf ran after failed unlock"
    fail=1
else
    print "ok   failed unlock aborts before fzf"
fi

# 5. Clipboard routing: Tern session uses pbcopy; SSH uses osc even with pbcopy on PATH
reset_state
print -n "enter" >"$state/fzf_key"
run_bp "TERN_SESSION=1" "bp"
assert_eq "TERN_SESSION routes to pbcopy" "$(<"$state/clip_pbcopy")" "s3cr3t-pass-id-1"

reset_state
print -n "enter" >"$state/fzf_key"
run_bp "SSH_TTY=/dev/pts/0" "bp"
if [[ -f $state/clip_osc && ! -f $state/clip_pbcopy ]]; then
    print "ok   SSH_TTY prefers osc over non-Tern pbcopy"
else
    print "FAIL SSH_TTY did not prefer osc over pbcopy"
    fail=1
fi

# 6. Captured fzf preview command shows safe metadata and redacts secrets
preview_tpl=$(<"$state/preview_cmd")
preview_ok=$(env -i PATH="$stub_bin:${jq_bin:h}:/usr/bin:/bin" TEST_STATE_DIR="$state" \
    /bin/sh -c "${preview_tpl//\{1\}/id-1}")
if [[ $preview_ok == *"Name: GitHub Work"* \
    && $preview_ok == *"Username: alice@example.com"* \
    && $preview_ok == *"URI: https://github.com"* \
    && $preview_ok == *"TOTP: configured"* \
    && $preview_ok == *"Team: Platform"* \
    && $preview_ok == *"API Token: [hidden]"* ]]; then
    print "ok   preview renders safe metadata and hides type-1 fields"
else
    print "FAIL preview metadata unexpected: $preview_ok"
    fail=1
fi
if [[ $preview_ok == *"SUPER-SECRET"* ]]; then
    print "FAIL preview leaked a secret: $preview_ok"
    fail=1
else
    print "ok   preview never leaks password, TOTP seed, notes, or hidden field"
fi

preview_reprompt=$(env -i PATH="$stub_bin:${jq_bin:h}:/usr/bin:/bin" TEST_STATE_DIR="$state" \
    /bin/sh -c "${preview_tpl//\{1\}/id-2}")
assert_eq "preview fallback on reprompt failure" "$preview_reprompt" "Preview unavailable (master password re-prompt required)."

# 7. Cancel in fzf (exit 130) returns 0 without copying
reset_state
print -n "130" >"$state/fzf_rc"
run_bp "SSH_TTY=/dev/pts/0" "bp"
assert_eq "fzf cancel exits 0" "$?" "0"
if [[ ! -f $state/clip_osc && ! -f $state/clip_pbcopy ]]; then
    print "ok   fzf cancel does not write clipboard"
else
    print "FAIL fzf cancel wrote clipboard"
    fail=1
fi

# 8. Missing clipboard tool fails with diagnostic on stderr
reset_state
no_clip_bin=$scratch/bin-noclip
mkdir -p "$no_clip_bin"
ln -sf "$stub_bin/rbw" "$no_clip_bin/rbw"
ln -sf "$stub_bin/fzf" "$no_clip_bin/fzf"
print -n "enter" >"$state/fzf_key"
env -i \
    HOME="$scratch" \
    PATH="$no_clip_bin:${jq_bin:h}:/usr/bin:/bin" \
    TEST_STATE_DIR="$state" \
    "$zsh_bin" -fc "source ${(q)repo}/lib/common/68-helpers-rbw.zsh && bp" \
    >"$state/stdout" 2>"$state/stderr"
rc=$?
assert_eq "missing clipboard tool returns 1" "$rc" "1"
if [[ $(<"$state/stderr") == *"no clipboard tool found"* ]]; then
    print "ok   missing clipboard tool logs error to stderr"
else
    print "FAIL missing clipboard tool stderr unexpected: $(<"$state/stderr")"
    fail=1
fi

exit $fail
