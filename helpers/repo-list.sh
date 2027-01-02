# ==============================================================================
# REPO LIST — shared by setup, reset, cup and uprep
# Format: "url|dest"
#   url  — git clone source (HTTPS)
#   dest — destination path relative to $HOME
#
# Add/remove lines here and both setup.sh and reset.sh pick them up.
# ==============================================================================
CLONE_REPOS=(
    "https://github.com/jehan593/my-wallpapers|~/Pictures"
    "https://github.com/jehan593/notesnook-clipper|~/browser-extensions"
    "https://github.com/jehan593/chrome-newtab-dashboard|~/browser-extensions"
    "https://github.com/jehan593/webtime-tracker|~/browser-extensions"
    "https://github.com/jehan593/refocus|~/browser-extensions"
    "https://github.com/jehan593/link-cleaner|~/browser-extensions"
    "https://github.com/jehan593/extension-manager|~/browser-extensions"
)

# Set repo_url, repo_name and repo_path in the caller.
_repo_entry() {
    local dest
    IFS='|' read -r repo_url dest <<< "$1"
    repo_name=${repo_url##*/}
    repo_name=${repo_name%.git}
    repo_path="${dest/#\~/$HOME}/$repo_name"
}

_repo_matches() {
    local path=$1 expected=$2 origin
    [[ ! -L $path && ! -L ${path%/*} && -d $path/.git && ! -L $path/.git ]] &&
        [[ $(git -C "$path" rev-parse --show-toplevel) == "$path" ]] &&
        origin=$(git -C "$path" remote get-url origin) &&
        [[ ${origin%.git} == "${expected%.git}" ]]
}

# Only managed clones have a prescribed origin. The config checkout uses
# its own upstream. Git can exit zero after an autostash leaves conflicts.
_git_update_check() {
    local path=$1 expected=${2:-} branch unmerged
    if [[ ! -d $path/.git && ! -f $path/.git ]]; then
        echo "missing checkout"
    elif [[ -n $expected ]] && ! _repo_matches "$path" "$expected"; then
        echo "unexpected checkout or origin"
    elif ! unmerged=$(git -C "$path" ls-files --unmerged); then
        echo "could not check Git index"
    elif [[ -n $unmerged ]]; then
        echo "unresolved conflicts, check git status and git stash list"
    elif [[ -n $expected ]]; then
        branch=$(git -C "$path" branch --show-current) && [[ -n $branch ]] &&
            [[ $(git -C "$path" config --get "branch.$branch.remote") == origin ]] && return 0
        echo "expected a branch tracking origin"
    else
        return 0
    fi
    return 1
}

# Compare with locally fetched origin refs. Never assume a failed Git query
# means there are no changes. Check again after the confirmation prompt.
_repo_removal_check() (
    local path=$1 expected=$2 status trees commits
    _repo_matches "$path" "$expected" && [[ ! -e $path/.git/modules ]] && cd "$path" || return 1
    status=$(git --no-optional-locks status --porcelain --untracked-files=all --ignored) &&
        [[ -z $status ]] || return 1
    trees=$(git worktree list --porcelain) && [[ $(grep -c '^worktree ' <<< "$trees") == 1 ]] || return 1
    [[ ! -e .git/rebase-merge && ! -e .git/rebase-apply && ! -e .git/MERGE_HEAD ]] || return 1
    status=$(git stash list) && [[ -z $status ]] || return 1
    commits=$(git rev-list -1 HEAD --branches --tags --not --remotes=origin) && [[ -z $commits ]]
)
