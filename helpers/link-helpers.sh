# ==============================================================================
# LINK HELPERS — shared by setup.sh/reset.sh to walk mirrored file trees
# ==============================================================================

# Walks every file under etc/ (mirrors /etc exactly, any depth)
# calling _etc_file_action(src, dest) for each — the caller (setup.sh/reset.sh)
# defines that function to either install or remove the policy file.
_each_etc_file() {
    [[ -d "$DOTDIR/etc" ]] || return 0

    local file rel
    while IFS= read -r -d '' file; do
        rel="${file#"$DOTDIR"/}"
        _etc_file_action "$file" "/$rel"
    done < <(find "$DOTDIR/etc" -type f -print0)
}

# Walks every file under home/ (mirrors $HOME's structure exactly, any depth)
# calling _home_file_action(src, target) for each — the caller
# (setup.sh/reset.sh) defines that function to either create or remove the symlink.
_each_home_file() {
    [[ -d "$DOTDIR/home" ]] || return 0

    local file rel
    while IFS= read -r -d '' file; do
        rel="${file#"$DOTDIR"/home/}"
        _home_file_action "$file" "$HOME/$rel"
    done < <(find "$DOTDIR/home" -type f -print0)
}

# Walks each script under tools/, calling _tool_file_action(name, src) for
# each — the caller (setup.sh/reset.sh) defines that function to either link
# or unlink it from /usr/local/bin.
_each_tool_file() {
    [[ -d "$DOTDIR/tools" ]] || return 0

    local src name
    for src in "$DOTDIR/tools/"*.sh; do
        [[ -f "$src" ]] || continue
        name=$(basename "$src" .sh)
        _tool_file_action "$name" "$src"
    done
}

# Recognize only our fixed backup and the two timestamp formats used by older
# releases. Prefer the fixed backup, otherwise the newest legacy timestamp.
_link_backup_path() {
    local target="$1" file latest=""
    if [[ ! -e "$target.arch-config.bak" && ! -L "$target.arch-config.bak" ]]; then
        for file in "$target".bak.*; do
            [[ ${file#"$target.bak."} =~ ^([0-9]{8}_[0-9]{6}|[0-9]{10})$ ]] || continue
            [[ -e "$file" || -L "$file" ]] && latest="$file"
        done
    fi
    printf '%s\n' "${latest:-$target.arch-config.bak}"
}

_install_managed_link() {
    local src="$1" target="$2" backup moved=false
    [[ -L "$target" && "$(readlink "$target")" == "$src" ]] && return 0
    mkdir -p "$(dirname "$target")" || return 1
    if [[ -e "$target" || -L "$target" ]]; then
        backup="$(_link_backup_path "$target")"
        if [[ -e "$backup" || -L "$backup" ]]; then
            printfc "$YELLOW" "Keeping %s because a backup already exists at %s" "$target" "$backup"
            return 0
        fi
        mv -T -- "$target" "$backup" || return 1
        moved=true
    fi
    if ! ln -sT -- "$src" "$target"; then
        if [[ "$moved" == true ]]; then
            mv -nT -- "$backup" "$target"
        fi
        return 1
    fi
    printfc "$GREEN" "Linked %s" "$target"
}

_restore_managed_link() {
    local src="$1" target="$2" backup
    [[ -L "$target" && "$(readlink "$target")" == "$src" ]] || return 0
    backup="$(_link_backup_path "$target")"
    rm -- "$target" || return 1
    if [[ -e "$backup" || -L "$backup" ]]; then
        if ! mv -T -- "$backup" "$target"; then
            ln -sT -- "$src" "$target"
            return 1
        fi
        printfc "$GREEN" "Restored %s" "$target"
    else
        printfc "$GREEN" "Removed symlink: %s" "$target"
    fi
}
