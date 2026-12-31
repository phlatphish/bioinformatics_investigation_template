#!/usr/bin/env bash
# start_run.sh -- launch a run made by new_run.sh, recording what ran
#
#   tools/start_run.sh <run_dir> [--env <name> ...]
#
# Refuses to launch if: the run was launched before; anything in scripts/,
# tools/, workflow/, config/ or envs/ is uncommitted; or inputs.tsv or cmd.sh
# would fail the standalone check (undeclared or unregistered input, wrong
# size, machine path, missing script).
# Then records commit, host, user, conda environment and the checksum of cmd.sh
# in provenance.tsv, runs cmd.sh in the run directory with REPO set, shows its
# output and logs it (STDOUT and STDERR) to run.log, and records exit status.
#   --env <name>   also export this conda environment, for each one cmd.sh
#                  uses besides the active one
# One launch per run: after a failure, finish the run and make a new one.
# Exits with cmd.sh's own status; 2: bad arguments; 1: refused.
set -euo pipefail
source "$(dirname "$0")/paths_lookup.sh"

usage() { sed -n '2,18p' "$0" >&2; exit 2; }
run_arg=""; envs=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --env) [[ $# -ge 2 && $2 =~ ^[A-Za-z0-9._-]+$ ]] || usage; envs+=("$2"); shift 2 ;;
        -*) usage ;;
        *) [[ -z $run_arg ]] || usage; run_arg=$1; shift ;;
    esac
done
[[ -n $run_arg && -d $run_arg ]] || usage
run_dir=$(cd "$run_arg" && pwd -P)
work=$(cd "$(path_for work)" && pwd -P)
[[ $run_dir == "$work"/*/* && $run_dir != "$work"/*/*/* ]] || { echo "not a run directory under $work: $run_dir" >&2; exit 2; }
for f in cmd.sh inputs.tsv provenance.tsv; do
    [[ -f $run_dir/$f ]] || { echo "no $f; was this made by new_run.sh?" >&2; exit 2; }
done
[[ ! -e $run_dir/run.log ]] || { echo "already launched: $run_dir. Finish it, then make a new run" >&2; exit 1; }

commit=$(git -C "$_repo_root" rev-parse --verify -q HEAD) || { echo "the repository has no commit yet" >&2; exit 1; }
dirty=$(git -C "$_repo_root" status --porcelain -- scripts tools workflow config envs)
[[ -z $dirty ]] || { printf 'commit these before launching:\n%s\n' "$dirty" >&2; exit 1; }

conda_env=${CONDA_DEFAULT_ENV:-none}
if [[ $conda_env != none || ${#envs[@]} -gt 0 ]]; then
    conda_bin=${CONDA_EXE:-$(type -P conda || true)}
    [[ -n $conda_bin ]] || { echo "a conda environment is in use but conda was not found" >&2; exit 1; }
fi
if [[ $conda_env != none ]]; then
    "$conda_bin" env export --no-builds > "$run_dir/env.yml" || { echo "conda env export failed" >&2; exit 1; }
fi
for e in ${envs[@]+"${envs[@]}"}; do
    "$conda_bin" env export --no-builds -n "$e" > "$run_dir/env_$e.yml" || { echo "conda env export failed: $e" >&2; exit 1; }
done

perl "$_repo_root/tools/check_standalone.pl" --run "$run_dir" --conda-env "$conda_env" >&2 \
    || { echo "not launched: fix the FAIL lines above" >&2; exit 1; }

# creating run.log claims the run; a second launch at the same moment fails here
( set -o noclobber; : > "$run_dir/run.log" ) 2>/dev/null || { echo "already launched: $run_dir" >&2; exit 1; }
{
    printf 'started\t%s\n' "$(date -Iseconds)"
    printf 'host\t%s\n' "$(hostname -s)"
    printf 'user\t%s\n' "$(id -un)"
    printf 'repo\t%s\n' "$_repo_root"
    printf 'repo_commit\t%s\n' "$commit"
    printf 'code_clean\tyes\n'
    printf 'cmd_sha256\t%s\n' "$(sha256sum < "$run_dir/cmd.sh" | cut -c1-64)"
    printf 'conda_env\t%s\n' "$conda_env"
} >> "$run_dir/provenance.tsv"

echo "launching $run_dir" >&2
echo "log: $run_dir/run.log" >&2
cd "$run_dir"
set +e
REPO="$_repo_root" bash cmd.sh 2>&1 | tee -a run.log
status=("${PIPESTATUS[@]}")
set -e
rc=${status[0]}
if [[ $rc -eq 0 && ${status[1]} -ne 0 ]]; then rc=1; echo "run.log could not be written" >&2; fi
printf 'ended\t%s\nexit_status\t%s\n' "$(date -Iseconds)" "$rc" >> provenance.tsv
echo "exit status $rc. Next: tools/finish_run.sh $run_dir [file ...]" >&2
exit "$rc"
