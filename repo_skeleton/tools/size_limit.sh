# size_limit.sh -- sourced by finish_run.sh and promote_run.sh
# Largest file kept in git: 50 MB. check_standalone.pl uses the same number.
SIZE_LIMIT=50000000

# check_sizes <run_dir> file ... -- external_file ...
# Stops, before anything has changed, on a missing or repeated file, a file too
# large for git, or a small file sent outside.
check_sizes() {
    local run_dir=$1 where=git f n dups; shift
    dups=$(printf '%s\n' "$@" | grep -vx -e '--' | sort | uniq -d || true)
    [[ -z $dups ]] || { echo "file listed more than once: $dups" >&2; exit 2; }
    for f in "$@"; do
        if [[ $f == -- ]]; then where=external; continue; fi
        [[ /$f/ != */../* && /$f/ != */./* && $f != /* && $f != *//* ]] || { echo "give a plain path relative to the run: $f" >&2; exit 2; }
        [[ -f $run_dir/$f && ! -L $run_dir/$f ]] || { echo "not a file in the run: $f" >&2; exit 2; }
        n=$(stat -c %s -- "$run_dir/$f")
        if [[ $where == git && $n -gt $SIZE_LIMIT ]]; then
            echo "$f is $n bytes, over the $SIZE_LIMIT limit for git. Decide: --external $f keeps it outside and registers it; or cite a smaller summary table" >&2; exit 1
        elif [[ $where == external && $n -le $SIZE_LIMIT ]]; then
            echo "$f is $n bytes, small enough for git; list it without --external" >&2; exit 1
        fi
    done
    # run.log is part of every record, so it is checked even when not listed
    if [[ -f $run_dir/run.log && $(stat -c %s -- "$run_dir/run.log") -gt $SIZE_LIMIT ]]; then
        for f in "$@"; do [[ $f != run.log ]] || return 0; done
        [[ -e $run_dir/outputs.sha256 && -e $_repo_root/runs/${run_dir#"$work"/}/outputs.sha256 ]] \
            || { echo "run.log is over the $SIZE_LIMIT limit for git; add --external run.log" >&2; exit 1; }
    fi
}
