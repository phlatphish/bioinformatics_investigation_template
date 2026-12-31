# Self-contained projects: design note (phase T1)

Status: APPROVED 2026-12-30 by the repository owner, with the recommended option for all four decisions.
Contract: `development/standalone_contract.md`. Template read at 898c995.

## Principle

The standalone check reads only the repository, even when the large data are reachable. It therefore gives the same answer in the working copy and in a clone, and data that happen to sit nearby cannot hide a gap.

## Folders

```
<name>/
├── repo/                              git
│   ├── README.md, CITATION.cff        new
│   ├── .gitattributes                 new: runs/** and results/** stored byte for byte
│   ├── config/paths.tsv               tracked; paths relative to repo/
│   ├── config/paths.local.tsv         new; ignored by git; this machine's overrides
│   ├── docs/reference/data_provenance.tsv     new
│   ├── docs/reference/external_locations.tsv  two new columns
│   ├── docs/reference/checksums/      new: checksum lists for multi-file datasets
│   ├── runs/<module>/<run_id>/        new: record of every finished run
│   └── results/<module>/<run_id>/     evidence files, up to 50 MB each
├── work/<module>/<run_id>/            the run itself, outside git, as now
└── results/<module>/<run_id>/         promoted files over 50 MB only
```

`results/...` always means the folder in the repository, and `{results}/...` the one outside it. 50 MB means 50,000,000 bytes.

## Life of a run

| Step | What it does |
|---|---|
| `new_run.sh` | Makes the run folder with `cmd.sh` and an empty `inputs.tsv` |
| `start_run.sh <run_dir>` (new) | Refuses if code or config is uncommitted, or if an input is undeclared or unregistered. Records the commit, host, environment and checksum of `cmd.sh`. Runs `cmd.sh`, showing and logging all output, then records its exit status |
| `finish_run.sh <run_dir> [file ...]` | Refuses if `cmd.sh` changed since launch. Checksums and write-protects the run, copies its record to `runs/`, then promotes any listed files |
| `promote_run.sh <run_dir> file ...` | Promotes more files from a finished run. Adds files, never replaces one |

- **Why a launcher.** Today the commit is recorded when the folder is made, not when the code runs, and `git_status.txt` names changed files without their contents. The launcher also takes logging out of `cmd.sh`, where a bare `wait` can hang on the script's own `tee`.
- **One launch per run.** A failed run is finished as failed, and a new run can use its outputs as declared inputs. A run killed before its exit status was written needs `finish_run.sh --interrupted`, and counts as failed.
- **Promotion.** A file up to 50 MB goes to `results/` in the repository. For a larger one, the tool stops before changing anything. Rerun with `--external <file>` to keep it outside and add its row to `external_locations.tsv`, or cite a smaller summary table instead.
- **Permissions.** Copies are made file by file and get the permissions of any new file in that folder (umask or default ACL), which fixes the subfolder and owner-only faults. Repository copies are not write-protected, because that would obstruct git; checksums protect them.
- **Committing.** The tools never commit. They print the paths to add.

## File formats

All tables are tab-separated with one header line. `{key}` is a key in `config/paths.tsv`.

**`runs/<module>/<run_id>/`**

| File | Content |
|---|---|
| `cmd.sh` | Exact commands. Reaches repository files as `$REPO/...`; `start_run.sh` sets `REPO` |
| `provenance.tsv` | `field`, `value`: run_id, module, created, started, ended, finished, host, user, repo, repo_commit, code_clean, cmd_sha256, conda_env, exit_status |
| `inputs.tsv` | `path`, `role`. One row per input, or the single path `none` |
| `env.yml` | Active conda environment at launch. Others used by `cmd.sh` are named with `--env <name>` and saved as `env_<name>.yml` |
| `tool_versions.tsv` | `tool`, `version`. Required when there is no `env.yml` |
| `run.log` | Full log. If over 50 MB, treated like any other large file |
| `outputs.sha256` | Checksum of every file in the run, including those above |

**`external_locations.tsv`**: the present eight columns, then `accession` and `regenerate_by`.

- `path` is written `{key}/...`; `location` is a host or URL.
- `kind` is `primary`, `database` or `run_output`.
- `regenerate_by` is a run record (`runs/<module>/<run_id>`) or a command.
- A path ending in `/` covers a whole folder. Its `sha256` is that of a checksum list kept in `docs/reference/checksums/`.
- `register_external.pl` (new) computes size and checksum and adds the row, so none are typed by hand.

**`data_provenance.tsv`**: one row per step, from sample to primary file.

`file`, `step`, `step_type`, `input`, `command`, `tool_version`, `source`, `accession`, `performed_on`, `identity_check`, `notes`

- `file` matches a `path` in `external_locations.tsv`; `step` counts from 1.
- `step_type` is `sample`, `library`, `sequencing`, `assembly`, `annotation`, `download` or `other`.
- No cell except `notes` may be empty. Write `unknown` or `not_applicable`.
- It replaces `data/external/manifest.tsv`, which sits outside git.

**Paths.** `paths.local.tsv` overrides `paths.tsv` key by key. `INVESTIGATION_PATHS` still replaces both. The Perl, R and shell readers find the table from the repository's location, not the current folder.

**Fill-ins.** Four new `TODO(customize)` tags, making nine: README description, README licence, `CITATION.cff`, and the operating model in `00_start_here.md`.

## Rules of `tools/check_standalone.pl`

Each finding is one line: level, rule, item, message. FAIL gives exit 1. WARN is listed but doesn't fail. Exit 2 means the check could not run, for example in a shallow clone. "Tracked" means in git and present on disk.

**Repository**

| Rule | FAIL when |
|---|---|
| G1 | There are uncommitted or untracked files. The other rules still run |
| G2 | A tracked file is over 50 MB, a Git LFS pointer, a submodule, or a link leading outside the repository |
| G3 | `paths.tsv` holds an absolute path, or `paths.local.tsv` is tracked |
| G4 | `cmd.sh` or a file in `scripts/` or `workflow/` contains a machine path: one under a usual data root (`/home`, `/data`, `/mnt` and similar) or under a `repo` location recorded by any run. Comment lines are ignored; `abs-path-ok: <reason>` on the line exempts it |

**Claims** (retired and superseded rows are skipped)

| Rule | FAIL when |
|---|---|
| C1 | A value claim's evidence is neither a tracked file nor a `{key}/...` path that meets C3 |
| C2 | Evidence is in `results/`, but its run has no record, did not exit 0, or lists a different checksum |
| C3 | Evidence is outside git, but has no `external_locations.tsv` row, or is 50 MB or smaller |
| C4 | The ledger's `evidence_sha256` is empty or differs from the file or its registered checksum |
| C5 | `check_claims.pl` fails when every outside path is made unreachable |

**Runs** (every folder in `runs/`, and every run named by a claim, input or external row)

| Rule | FAIL when |
|---|---|
| R1 | The record is missing or incomplete, including an environment used by `cmd.sh` with no saved file |
| R2 | A `provenance.tsv` field is missing or empty, `run_id` or `module` disagrees with the folder, or `code_clean` is not `yes` |
| R3 | `repo_commit` is not in the history of the current commit |
| R4 | A record file differs from its line in `outputs.sha256` |
| R5 | A `$REPO/...` file named in `cmd.sh` does not exist at `repo_commit` |
| R6 | An input is not one of: a file in git at `repo_commit`; an output listed by a recorded run; a path covered by `external_locations.tsv` |
| R7 | A file in `results/<module>/<run_id>/` is not listed in that run's `outputs.sha256` |

**Data outside git**

| Rule | FAIL when |
|---|---|
| D1 | A row has a duplicate path, unknown key or kind, no location, or an invalid size or checksum; or a folder row's checksum list is not tracked |
| D2 | Both `accession` and `regenerate_by` are empty |
| D3 | A `run_output` row's run has no record, or lists a different checksum |
| D4 | A `primary` row has no steps in `data_provenance.tsv`, its steps don't count up from 1, or a required cell is empty |

**WARN only:** a claim resting on evidence outside git; evidence in git with no run behind it; an input from a failed run; `unknown` origins; accession `not_deposited`; `TODO(customize)` tags left; commits not pushed; repository over 1 GB.

**Closing a session:** `check_claims.pl`, inventory, commit, `check_standalone.pl`, push. Fix and commit any FAIL before pushing.

## Known limits

- The check trusts `inputs.tsv`. It cannot see an input that was used but never declared, or an outside table pasted into `config/` without a note of its origin.
- It cannot see a run that was never finished.
- It checks that large files are described, not that they still exist. `start_run.sh` compares an input's size with the register, but does not recompute checksums of large data.
- R3 needs pull requests merged with a merge commit. Squash or rebase merging discards the commits that runs recorded.
- Run records contain host names, user names and paths. Review them before making a project public.

## Additions to the contract

The design needs these, and the contract does not name them:

1. Two small tools, `start_run.sh` and `register_external.pl`. Both use Bash or core Perl.
2. Two columns in `external_locations.tsv`. The ledger's columns do not change.
3. Removal of `data/external/manifest.tsv` from new projects.

## Decisions needed

| # | Question | Recommended | Alternative |
|---|---|---|---|
| 1 | May a run start with uncommitted code? | No. Every result then points to an exact commit | Yes, saving a patch with the run. Less interruption, but the code is harder to recover |
| 2 | Where do promoted files up to 50 MB go? | Only into the repository, so there is one kept copy | Also into the outside `results/`, as now. Familiar, but the two copies can diverge |
| 3 | Does a claim whose evidence is over 50 MB pass? | Yes, with a warning, if the file is registered | No. Every claim is then checkable from a clone, but each needs a small summary table |
| 4 | Are the three additions above accepted? | Yes | Name any to drop; the rules that depend on it would be redrafted |

## Settled while building (T2)

- **Refusals happen before launch where possible.** `start_run.sh` applies the input, script, environment and machine-path rules (R1, R5, R6, G4), so most failures show before any computing.
- **Files listed with `--external` must be over 50 MB.** Smaller ones are refused, which keeps rule C3 consistent.
- **Outside copies carry no `provenance.tsv` beside them.** The record is in `runs/`, and the row in `external_locations.tsv` names it.
- **A fault in the earlier `finish_run.sh` is fixed.** It listed its own temporary file, `outputs.sha256.tmp`, in `outputs.sha256`. A full `sha256sum -c` on such a run reports that one file missing; the other checksums are sound.
- **A shared helper, `tools/size_limit.sh`,** holds the 50 MB limit for the two shell tools.
- **Older projects** need the tools brought in together, because they depend on each other.

## Next

T3: a throwaway project on the user's own server, with one small run, then the standalone check in a clone.
