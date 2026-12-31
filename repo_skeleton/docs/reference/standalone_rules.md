# Standalone rules

`perl tools/check_standalone.pl` lists every claim, run, input and script that a clone of this repository could not account for. It reads only the repository, even where the large data are reachable, so it gives the same answer in the working copy and in a clone. It changes nothing.

Each finding is one line: level, rule, item, message. Any FAIL gives exit 1. WARN is listed but doesn't fail. Exit 2 means the check could not run, for example in a shallow clone. "Tracked" means in git and present on disk. 50 MB is 50,000,000 bytes.

## Repository

| Rule | FAIL when |
|---|---|
| G1 | There are uncommitted or untracked files. The other rules still run |
| G2 | A tracked file is over 50 MB, a Git LFS pointer, a submodule, or a link leading outside the repository |
| G3 | `paths.tsv` holds an absolute path, or `paths.local.tsv` is tracked |
| G4 | `cmd.sh` or a file in `scripts/` or `workflow/` contains a machine path: one under a usual data root (`/home`, `/data`, `/mnt` and similar) or under a `repo` location recorded by any run. Comment lines are ignored; `abs-path-ok: <reason>` on the line exempts it |

## Claims (retired and superseded rows are skipped)

| Rule | FAIL when |
|---|---|
| C1 | A value claim's evidence is neither a tracked file nor a `{key}/...` path that meets C3 |
| C2 | Evidence is in `results/`, but its run has no record, did not exit 0, or lists a different checksum |
| C3 | Evidence is outside git, but has no `external_locations.tsv` row, or is 50 MB or smaller |
| C4 | The ledger's `evidence_sha256` is empty or differs from the file or its registered checksum |
| C5 | `check_claims.pl` fails when every outside path is made unreachable |

## Runs (every folder in `runs/`, and every run named by a claim, input or external row)

| Rule | FAIL when |
|---|---|
| R1 | The record is missing or incomplete, including an environment used by `cmd.sh` with no saved file |
| R2 | A `provenance.tsv` field is missing or empty, `run_id` or `module` disagrees with the folder, or `code_clean` is not `yes` |
| R3 | `repo_commit` is not in the history of the current commit |
| R4 | A record file differs from its line in `outputs.sha256` |
| R5 | A `$REPO/...` file named in `cmd.sh` does not exist at `repo_commit` |
| R6 | An input is not one of: a file in git at `repo_commit`; an output listed by a recorded run; a path covered by `external_locations.tsv` |
| R7 | A file in `results/<module>/<run_id>/` is not listed in that run's `outputs.sha256` |

## Data outside git

| Rule | FAIL when |
|---|---|
| D1 | A row has a duplicate path, unknown key or kind, no location, or an invalid size or checksum; or a folder row's checksum list is not tracked |
| D2 | Both `accession` and `regenerate_by` are empty |
| D3 | A `run_output` row's run has no record, or lists a different checksum |
| D4 | A `primary` row has no steps in `data_provenance.tsv`, its steps don't count up from 1, or a required cell is empty |

**WARN only:** a claim resting on evidence outside git; evidence in git with no run behind it; an input from a failed run; `unknown` origins; accession `not_deposited`; customization tags left; commits not pushed; repository over 1 GB.

## Fixing a failure

| Rule | Usual fix |
|---|---|
| G1 | Commit, or remove the file |
| G2 | Keep the large file outside git and register it with `tools/register_external.pl` |
| G3, G4 | Use a `{key}` from `config/paths.tsv` through `path_for`; put this machine's locations in `config/paths.local.tsv` |
| C1, C2, C3 | Promote the evidence with `tools/promote_run.sh` and cite its `results/...` path |
| C4 | `perl tools/check_claims.pl --update`, after confirming that a changed file is right |
| R1, R2, R4, R7 | Records are written by `tools/finish_run.sh`; restore the original from git or from the run directory |
| R3 | Restore the lost commits by merging the original branch with a merge commit |
| R5, R6 | Found before launch by `tools/start_run.sh`. Afterwards, rerun, or retire the claim |
| D1 to D4 | Correct the row; add missing steps to `data_provenance.tsv`, writing `unknown` where the origin is not known |

## What it cannot see

- An input that was used but not listed in `inputs.tsv`, or an outside table pasted into `config/` without a note of its origin.
- A run that was never finished.
- Whether a large file still exists, or has changed since it was registered. `tools/start_run.sh` compares sizes, not checksums.
- Host names, user names and paths in run records. Review these before making the repository public.
