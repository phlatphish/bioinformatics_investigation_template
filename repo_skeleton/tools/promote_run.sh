#!/usr/bin/env bash
# promote_run.sh -- keep files from a finished run as evidence
#
#   tools/promote_run.sh <run_dir> [file ...] [--external file ...]
#
# Each file (path relative to the run directory, as in outputs.sha256) must
# match its recorded checksum. It is copied to
#   results/<module>/<run_id>/ in the repository   if it is 50 MB or smaller
#   {results}/<module>/<run_id>/ outside git       if given with --external,
#       which also adds its row to docs/reference/external_locations.tsv
# A file over 50 MB listed without --external stops the tool before it changes
# anything. Can be repeated to add files. Never replaces a file: one already in
# place is left alone if identical, and refused if different.
# Copies are checked, and get the permissions of any new file in that folder
# (umask or default ACL). Outside copies are write-protected.
# Commits nothing. Exit 2: bad arguments or run; 1: refused.
set -euo pipefail
tools=$(cd "$(dirname "$0")" && pwd -P)
source "$tools/paths_lookup.sh"
source "$tools/size_limit.sh"

usage() { sed -n '2,17p' "$0" >&2; exit 2; }
run_arg=""; files=(); external=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --external) [[ $# -ge 2 ]] || usage; external+=("$2"); shift 2 ;;
        -*) usage ;;
        *) if [[ -z $run_arg ]]; then run_arg=$1; else files+=("$1"); fi; shift ;;
    esac
done
[[ -n $run_arg && -d $run_arg && $(( ${#files[@]} + ${#external[@]} )) -gt 0 ]] || usage
run_dir=$(cd "$run_arg" && pwd -P)
work=$(cd "$(path_for work)" && pwd -P)
[[ $run_dir == "$work"/*/* && $run_dir != "$work"/*/*/* ]] || { echo "not a run directory under $work: $run_dir" >&2; exit 2; }
rel=${run_dir#"$work"/}
[[ -f $run_dir/outputs.sha256 && -f $_repo_root/runs/$rel/outputs.sha256 ]] \
    || { echo "run not finished; use tools/finish_run.sh: $run_dir" >&2; exit 2; }
cmp -s "$run_dir/outputs.sha256" "$_repo_root/runs/$rel/outputs.sha256" \
    || { echo "outputs.sha256 differs from the record in runs/$rel" >&2; exit 1; }
check_sizes "$run_dir" ${files[@]+"${files[@]}"} -- ${external[@]+"${external[@]}"}

# everything is checked before anything is copied
sum_of() { awk -v f="$1" 'substr($0, 67) == f {print substr($0, 1, 64); n++} END {exit n==1 ? 0 : 1}' "$run_dir/outputs.sha256"; }
sha() { sha256sum < "$1" | cut -c1-64; }
in_git="$_repo_root/results/$rel"; outside="$(path_for results)/$rel"
check_one() {   # file, destination
    local want; want=$(sum_of "$1") || { echo "not in outputs.sha256 of the run: $1" >&2; exit 2; }
    [[ $(sha "$run_dir/$1") == "$want" ]] || { echo "differs from its recorded checksum; not promoting: $1" >&2; exit 1; }
    [[ ! -e $2 || ( -f $2 && $(sha "$2") == "$want" ) ]] || { echo "a different file is in place, not overwriting: $2" >&2; exit 1; }
}
for f in ${files[@]+"${files[@]}"};       do check_one "$f" "$in_git/$f"; done
for f in ${external[@]+"${external[@]}"}; do check_one "$f" "$outside/$f"; done

tmp=""; trap '[[ -z $tmp ]] || rm -f "$tmp"' EXIT
copy_one() {    # file, destination
    [[ ! -e $2 ]] || { echo "already in place: $2"; return 0; }
    mkdir -p "$(dirname "$2")"
    tmp="$(dirname "$2")/.staging_$$"
    cat "$run_dir/$1" > "$tmp"
    touch -r "$run_dir/$1" "$tmp"
    [[ $(sha "$tmp") == "$(sum_of "$1")" ]] || { echo "checksum mismatch after copy: $1" >&2; exit 1; }
    mv -T "$tmp" "$2"; tmp=""
    echo "promoted: $2"
}
for f in ${files[@]+"${files[@]}"}; do copy_one "$f" "$in_git/$f"; done
if [[ ${#external[@]} -gt 0 ]]; then
    [[ ! -d $outside ]] || find "$outside" -type d -exec chmod u+w {} +
    for f in "${external[@]}"; do copy_one "$f" "$outside/$f"; done
    chmod -R a-w "$outside"
    for f in "${external[@]}"; do
        perl "$tools/register_external.pl" "{results}/$rel/$f" --kind run_output --regenerate-by "runs/$rel" --if-missing
    done
    echo "to commit: git add docs/reference/external_locations.tsv"
fi
[[ ${#files[@]} -eq 0 ]] || echo "to commit: git add results/$rel"
[[ $(awk -F'\t' '$1=="exit_status" {print $2}' "$run_dir/provenance.tsv") == 0 ]] \
    || echo "note: this run did not exit 0, so claims cannot cite these files" >&2
