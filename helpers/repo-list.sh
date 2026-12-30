# ==============================================================================
# REPO LIST — cloned by setup.sh into ~, removed by reset.sh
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

# Compare with locally fetched origin refs. Never assume a failed Git query
# means there are no changes. Check again after the confirmation prompt.
_repo_removal_check() (
    local path=$1 expected=$2 origin status trees commits
    [[ ! -L $path && ! -L ${path%/*} && -d $path/.git && ! -L $path/.git &&
        ! -e $path/.git/modules ]] || return 1
    cd "$path" || return 1
    [[ $(git rev-parse --show-toplevel) == "$path" ]] || return 1
    origin=$(git remote get-url origin) && [[ ${origin%.git} == "${expected%.git}" ]] || return 1
    status=$(git --no-optional-locks status --porcelain --untracked-files=all --ignored) &&
        [[ -z $status ]] || return 1
    trees=$(git worktree list --porcelain) && [[ $(grep -c '^worktree ' <<< "$trees") == 1 ]] || return 1
    [[ ! -e .git/rebase-merge && ! -e .git/rebase-apply && ! -e .git/MERGE_HEAD ]] || return 1
    status=$(git stash list) && [[ -z $status ]] || return 1
    commits=$(git rev-list -1 HEAD --branches --tags --not --remotes=origin) && [[ -z $commits ]]
)
