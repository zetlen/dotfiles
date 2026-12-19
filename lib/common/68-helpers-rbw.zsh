# Interactive Bitwarden / Vaultwarden clipboard picker backed by rbw-ng.
# Provides `bp [query...]` with safe metadata previews (passwords and TOTP
# seeds are never printed to the terminal).

__rbw_clip() {
    emulate -L zsh
    local value
    value=$(cat)

    if [[ -n ${TERN_SESSION:-} ]] && (( $+commands[pbcopy] )); then
        printf '%s' "$value" | pbcopy
    elif [[ -n ${SSH_TTY:-} ]] && (( $+commands[osc] )); then
        printf '%s' "$value" | osc copy
    elif [[ -n ${WAYLAND_DISPLAY:-} ]] && (( $+commands[wl-copy] )); then
        printf '%s' "$value" | wl-copy
    elif [[ -n ${DISPLAY:-} ]] && (( $+commands[xclip] )); then
        printf '%s' "$value" | xclip -selection clipboard -in
    elif [[ -n ${DISPLAY:-} ]] && (( $+commands[xsel] )); then
        printf '%s' "$value" | xsel --clipboard --input
    elif [[ $OSTYPE == darwin* ]] && (( $+commands[pbcopy] )); then
        printf '%s' "$value" | pbcopy
    elif (( $+commands[osc] )); then
        printf '%s' "$value" | osc copy
    else
        print -u2 "bp: no clipboard tool found (install osc, wl-copy, xclip, xsel, or pbcopy)"
        return 1
    fi
}

__rbw_fetch_and_copy() {
    emulate -L zsh
    local label=$1 name=$2 value
    shift 2

    if ! value=$("$@"); then
        print -u2 "bp: failed to read $label for $name"
        return 1
    fi
    if [[ -z $value ]]; then
        print -u2 "bp: no $label for $name"
        return 1
    fi

    printf '%s' "$value" | __rbw_clip || return 1
    print -r -- "Copied $label for $name."
}

bp() {
    emulate -L zsh
    local cmd
    for cmd in rbw fzf jq; do
        if ! (( $+commands[$cmd] )); then
            print -u2 "bp: required command '$cmd' is not installed"
            return 1
        fi
    done

    # Unlock before starting fzf so pinentry-curses owns the TTY cleanly.
    if ! rbw unlocked >/dev/null 2>&1; then
        if ! rbw unlock; then
            print -u2 "bp: vault remains locked"
            return 1
        fi
    fi

    local entries
    if ! entries=$(RBW_NONINTERACTIVE=1 rbw list --fields id,name,user,folder); then
        print -u2 "bp: failed to list vault entries"
        return 1
    fi
    if [[ -z $entries ]]; then
        print -u2 "bp: vault has no entries"
        return 1
    fi

    # Keep preview strictly non-secret: never output .login.password,
    # .login.totp, .notes, or hidden custom field values.
    local jq_preview='
        [
            "Name: " + (.name // ""),
            (if (.login.username // "") != "" then "Username: " + .login.username else empty end),
            ((.login.uris // [])[]? | select((.uri // "") != "") | "URI: " + .uri),
            (if (.login.totp // "") != "" then "TOTP: configured" else empty end),
            (if .reprompt == 1 then "Reprompt: master password required" else empty end),
            (if ((.fields // []) | length) > 0 then
                "Fields:",
                (.fields[] | "  " + (.name // "(unnamed)") + ": " + (if .type == 0 then (.value // "") else "[hidden]" end))
            else empty end)
        ] | join("\n")
    '
    local preview_cmd="item=\$(RBW_NONINTERACTIVE=1 rbw item get {1} 2>/dev/null) && printf '%s\n' \"\$item\" | jq -r ${(qq)jq_preview} || echo 'Preview unavailable (master password re-prompt required).'"

    local selection fzf_rc
    selection=$(print -r -- "$entries" | fzf \
        --delimiter=$'\t' \
        --with-nth=2.. \
        --tabstop=4 \
        --select-1 \
        --query="$*" \
        --expect=enter,ctrl-u,ctrl-t,ctrl-f,ctrl-p \
        --header='Enter: password | Ctrl-U: username | Ctrl-T: TOTP | Ctrl-F: field | Ctrl-P: user then pass' \
        --preview="$preview_cmd" \
        --preview-window='right:45%:wrap')
    fzf_rc=$?

    if (( fzf_rc == 130 )); then
        return 0
    elif (( fzf_rc == 1 )); then
        print -u2 "bp: no matching entries"
        return 1
    elif (( fzf_rc != 0 )); then
        print -u2 "bp: fzf exited with status $fzf_rc"
        return $fzf_rc
    fi

    local key line id name user folder
    key=${selection%%$'\n'*}
    line=${selection#*$'\n'}
    if [[ $line == "$selection" || -z $line ]]; then
        print -u2 "bp: no entry selected"
        return 1
    fi
    # --select-1 auto-selects without a keypress, leaving key empty.
    [[ -z $key ]] && key=enter
    IFS=$'\t' read -r id name user folder <<< "$line"

    case $key in
        enter)
            __rbw_fetch_and_copy "password" "$name" rbw get "$id"
            ;;
        ctrl-u)
            __rbw_fetch_and_copy "username" "$name" rbw item get --field username "$id"
            ;;
        ctrl-t)
            __rbw_fetch_and_copy "TOTP code" "$name" rbw code "$id"
            ;;
        ctrl-p)
            __rbw_fetch_and_copy "username" "$name" rbw item get --field username "$id" || return 1
            read -r "?Press Enter to copy password for $name... " </dev/tty || return 1
            __rbw_fetch_and_copy "password" "$name" rbw get "$id"
            ;;
        ctrl-f)
            local fields field
            if ! fields=$(rbw get --list-fields "$id"); then
                print -u2 "bp: failed to list fields for $name"
                return 1
            fi
            if [[ -z $fields ]]; then
                print -u2 "bp: no fields for $name"
                return 1
            fi
            field=$(print -r -- "$fields" | fzf --prompt='Field> ' --select-1)
            fzf_rc=$?
            if (( fzf_rc == 130 )) || [[ -z $field ]]; then
                return 0
            elif (( fzf_rc != 0 )); then
                print -u2 "bp: field selection failed (status $fzf_rc)"
                return $fzf_rc
            fi
            __rbw_fetch_and_copy "field '$field'" "$name" rbw get --field "$field" "$id"
            ;;
        *)
            print -u2 "bp: unsupported action '$key'"
            return 1
            ;;
    esac
}
