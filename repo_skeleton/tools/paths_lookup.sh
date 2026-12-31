# paths_lookup.sh -- sourced by the shell tools and by cmd.sh; defines path_for KEY
#
#   source "$REPO/tools/paths_lookup.sh"; raw=$(path_for raw)
#
# Looks KEY up in $INVESTIGATION_PATHS if set; otherwise in
# config/paths.local.tsv (untracked, this machine only), then config/paths.tsv.
# Relative paths start at the repository root, wherever the repository is.
_repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
path_for() {
    local v f st
    local files=("$_repo_root/config/paths.local.tsv" "$_repo_root/config/paths.tsv")
    [[ -z ${INVESTIGATION_PATHS:-} ]] || files=("$INVESTIGATION_PATHS")
    for f in "${files[@]}"; do
        [[ -f $f ]] || continue
        st=0
        v=$(awk -F'\t' -v k="$1" '{sub(/\r$/, "")} $1==k {print $2; n++} END {exit n==1 ? 0 : (n ? 2 : 1)}' "$f") || st=$?
        if [[ $st -eq 1 ]]; then continue; fi
        [[ $st -eq 0 && -n $v ]] || { echo "path key '$1' duplicated or empty in $f" >&2; return 1; }
        [[ $v == /* ]] || v="$_repo_root/$v"
        realpath -ms -- "$v"
        return
    done
    echo "path key '$1' not found in ${files[*]}" >&2
    return 1
}
