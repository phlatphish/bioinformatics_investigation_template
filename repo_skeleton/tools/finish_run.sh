#!/usr/bin/env bash
# finish_run.sh -- checksum and write-protect a run, and put its record in git
#
#   tools/finish_run.sh [--interrupted] <run_dir> [file ...] [--external file ...]
#
# 1. Checks that the run was launched by start_run.sh, that cmd.sh is unchanged
#    since, and that its inputs and tool versions are recorded.
# 2. Writes <run_dir>/outputs.sha256 for every file in the run and
#    write-protects it. To delete a run later on purpose:
#    chmod -R u+w <run_dir> && rm -r <run_dir>.
# 3. Copies the run's record to runs/<module>/<run_id>/ in the repository.
# 4. Promotes any listed files (paths relative to the run directory) with
#    promote_run.sh; see there for --external, needed for files over 50 MB.
#    For a run.log over 50 MB, give --external run.log.
#   --interrupted   the run was killed before its exit status was written
# A failed run is finished the same way; claims cannot cite it.
# If finishing was itself interrupted, run the same command again.
# Commits nothing. Exit 2: bad arguments; 1: refused.
set -euo pipefail
tools=$(cd "$(dirname "$0")" && pwd -P)
source "$tools/paths_lookup.sh"
source "$tools/size_limit.sh"

usage() { sed -n '2,20p' "$0" >&2; exit 2; }
run_arg=""; interrupted=no; files=(); external=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --interrupted) interrupted=yes; shift ;;
        --external) [[ $# -ge 2 ]] || usage; external+=("$2"); shift 2 ;;
        -*) usage ;;
        *) if [[ -z $run_arg ]]; then run_arg=$1; else files+=("$1"); fi; shift ;;
    esac
done
[[ -n $run_arg && -d $run_arg ]] || usage
run_dir=$(cd "$run_arg" && pwd -P)
work=$(cd "$(path_for work)" && pwd -P)
[[ $run_dir == "$work"/*/* && $run_dir != "$work"/*/*/* ]] || { echo "not a run directory under $work: $run_dir" >&2; exit 2; }
prov="$run_dir/provenance.tsv"
[[ -f $prov ]] || { echo "no provenance.tsv; was this made by new_run.sh?" >&2; exit 2; }
run_id=$(basename "$run_dir"); module=$(basename "$(dirname "$run_dir")")
record="$_repo_root/runs/$module/$run_id"
field() { awk -F'\t' -v k="$1" '$1==k {print $2}' "$prov"; }

check_sizes "$run_dir" ${files[@]+"${files[@]}"} -- ${external[@]+"${external[@]}"}
is_external() { local x; for x in ${external[@]+"${external[@]}"}; do [[ $x != "$1" ]] || return 0; done; return 1; }

if [[ -e $run_dir/outputs.sha256 ]]; then
    [[ ! -e $record ]] || { echo "already finished: $run_dir. To promote more files use tools/promote_run.sh" >&2; exit 1; }
    echo "run was checksummed but its record is missing; completing" >&2
else
    [[ -n $(field started) ]] || { echo "never launched: use tools/start_run.sh $run_dir" >&2; exit 1; }
    [[ ! -e $record ]] || { echo "a different run is already recorded at runs/$module/$run_id" >&2; exit 1; }
    if [[ -z $(field exit_status) && $interrupted == no ]]; then
        echo "no exit status: the run is still going, or was killed. If killed, add --interrupted" >&2; exit 1
    fi
    if [[ -n $(field exit_status) && $interrupted == yes && $(field exit_status) != interrupted ]]; then
        echo "the run ended with exit status $(field exit_status); --interrupted does not apply" >&2; exit 1
    fi
    [[ $(sha256sum < "$run_dir/cmd.sh" | cut -c1-64) == "$(field cmd_sha256)" ]] \
        || { echo "cmd.sh changed after launch; restore the version that ran" >&2; exit 1; }
    perl "$tools/check_standalone.pl" --run "$run_dir" --conda-env "$(field conda_env)" --commit "$(field repo_commit)" --finishing >&2 \
        || { echo "not finished: fix the FAIL lines above" >&2; exit 1; }
    odd=$(cd "$run_dir" && find . -name '*[\\'$'\n'']*' -print -quit)
    [[ -z $odd ]] || { echo "file name contains a newline or backslash: $odd" >&2; exit 1; }

    [[ $interrupted == no || -n $(field exit_status) ]] || printf 'ended\tunknown\nexit_status\tinterrupted\n' >> "$prov"
    [[ -n $(field finished) ]] || printf 'finished\t%s\n' "$(date -Iseconds)" >> "$prov"
    sums=$(mktemp); trap 'rm -f "$sums"' EXIT
    ( cd "$run_dir" && find . -type f ! -path ./outputs.sha256 ! -path ./outputs.sha256.tmp -printf '%P\0' \
        | sort -z | xargs -0 -r sha256sum ) > "$sums"
    [[ -s $sums ]] || { echo "run has no files" >&2; exit 1; }
    cat "$sums" > "$run_dir/outputs.sha256.tmp"
    mv "$run_dir/outputs.sha256.tmp" "$run_dir/outputs.sha256"
fi
chmod -R a-w "$run_dir"
echo "finished and write-protected: $run_dir ($(wc -l < "$run_dir/outputs.sha256") files)"

# the record: staged, then renamed into place. mkdir and cat, not mktemp and cp,
# so that permissions are those of any new file there (umask or default ACL)
mkdir -p "$(dirname "$record")"
stage="$(dirname "$record")/.staging_${run_id}_$$"
mkdir "$stage"
trap 'rm -rf "${sums:-}" "$stage"' EXIT
for f in cmd.sh provenance.tsv inputs.tsv tool_versions.tsv run.log outputs.sha256 env.yml "$run_dir"/env_*.yml; do
    f=${f#"$run_dir/"}
    [[ -f $run_dir/$f ]] || continue
    if is_external "$f"; then continue; fi
    cat "$run_dir/$f" > "$stage/$f"
    touch -r "$run_dir/$f" "$stage/$f"
    cmp -s "$run_dir/$f" "$stage/$f" || { echo "copy differs: $f" >&2; exit 1; }
done
mv -T "$stage" "$record"
echo "record: runs/$module/$run_id/"
[[ $(field exit_status) == 0 ]] || echo "note: exit status $(field exit_status); claims cannot cite this run" >&2

if [[ ${#files[@]} -gt 0 || ${#external[@]} -gt 0 ]]; then
    args=(${files[@]+"${files[@]}"})
    for f in ${external[@]+"${external[@]}"}; do args+=(--external "$f"); done
    "$tools/promote_run.sh" "$run_dir" "${args[@]}"
fi
echo "to commit: git add runs/$module/$run_id"
