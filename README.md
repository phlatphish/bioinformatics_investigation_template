# Bioinformatics investigation template

A directory layout plus a git-tracked investigation record for any computational biology investigation that runs over weeks or months: RNA-seq, GWAS, metagenomics, comparative genomics, phylogenomics. Generalized from the Penicillago nodositata genome project record (October 2026), with everything specific to that project removed.

A clone of a project's repository is meant to be enough to understand it, check its claims and continue it. Only large data stay outside git, each file with a recorded size, checksum and origin.

It records decisions, claims and provenance. It does not run analyses; use it alongside Snakemake or Nextflow if you use one.

## Quick start

```bash
./new_investigation.sh --root /home/projects/redgillite cjb_rnaseq_heat
cd /home/projects/redgillite/cjb_rnaseq_heat/repo
grep -rn 'TODO(customize)' . --exclude-dir=.git   # nine fill-ins; see 'Customize a new project'
tools/new_module.sh m01_qc                       # contract.md + handoff.md
run=$(tools/new_run.sh m01_qc fastqc_all)        # makes the run directory
$EDITOR "$run/cmd.sh" "$run/inputs.tsv"          # the commands, and every input
tools/start_run.sh "$run"                        # needs committed code; logs everything
tools/finish_run.sh "$run" summary.tsv           # checksums; record and evidence into git
perl tools/check_claims.pl --update              # after adding ledger rows
git add -A && git commit -m "m01: fastqc run"
perl tools/check_standalone.pl                   # would a clone be enough?
```

Test the template on any machine first (under a minute; leaves nothing behind):

```bash
bash tests/test_template.sh      # setup, run tools, path readers
bash tests/test_standalone.sh    # a clone passes; each rule fails when broken
```

## Starting a new project

The template clone is only the tool that makes new projects. Each project gets its own git repository: `new_investigation.sh` runs `git init` inside the new `repo/` folder, so the project's history is separate from the template's. All that's left is to give it a GitHub remote.

### Once per machine

Clone the template somewhere outside your project folders and leave it there:

```bash
mkdir -p ~/tools && cd ~/tools
git clone git@github.com:<github_user>/bioinformatics_investigation_template.git
```

Set a git identity, or the first commit is skipped (the files are left staged):

```bash
git config --global user.name  "<github_user>"
git config --global user.email "<id>+<github_user>@users.noreply.github.com"
```

### For each new project

```bash
# 1. create the investigation (the first commit happens here)
~/tools/bioinformatics_investigation_template/new_investigation.sh \
    --root /home/projects/<group> <project_name>

# 2. give it its own private GitHub repository and push
cd /home/projects/<group>/<project_name>/repo
gh repo create <project_name> --private --source . --remote origin --push
```

Without `gh`, create an empty private repository called `<project_name>` on github.com (no README, licence or .gitignore), then:

```bash
git remote add origin git@github.com:<github_user>/<project_name>.git
git push -u origin main
```

From then on, the session protocol's `git pull`, `git commit` and `git push` work against that project's repository.

### Customize a new project

A new project has nine fill-ins, each tagged `TODO(customize):`. The setup script lists them when it finishes; to see what is left at any time:

```bash
grep -rn 'TODO(customize)' . --exclude-dir=.git
```

| File | What to fill in |
|---|---|
| `README.md`, top | Two or three sentences for a newcomer |
| `README.md`, "Licence and citation" | The licence, with a `LICENSE` file |
| `CITATION.cff` | Authors, and a DOI when there is one |
| `00_start_here.md`, line 3 | One sentence on the investigation and its intended outcome |
| `00_start_here.md`, "Operating model" | Who runs analyses, who approves, what an assistant may do |
| `00_start_here.md`, "Working conventions" | Language conventions |
| `docs/reference/analysis_guardrails.md`, section 8 | Traps specific to this field and question, replacing the examples |
| `docs/state/current_status.md` | The first module's row, e.g. `m01_qc` |
| `docs/state/open_questions.md` | The first open question, or delete the Q-001 entry |

Remove each tag as you fill it in, then commit. Everything else starts out valid and grows as the work proceeds (glossary, known pitfalls, decision log, dead ends, session index). `<...>` elsewhere is path or command syntax, such as `work/<module>/<run_id>/`, not a fill-in.

### Points to know

- **Only `repo/` goes to GitHub.** `data/`, `work/`, `results/` and `scratch/` sit beside it, outside git, so large data is never pushed. Back them up by the server's own means. Run records and evidence up to 50 MB per file are copied into `repo/`.
- **Merge pull requests with a merge commit.** Squash and rebase merges discard the commits that runs recorded, and the standalone check then fails.
- **Run records name hosts, users and paths.** Review them before making a project public.
- **Projects are copies, not links.** Later improvements to the template don't reach existing projects. Pull the template (`git -C ~/tools/bioinformatics_investigation_template pull`) before creating a new project. To bring an updated tool into an existing project, copy the file across, commit it, and record the change in that project's decision log.
- **`config/paths.tsv` is relative to the repository**, so a clone works anywhere. Put one machine's exceptions in `config/paths.local.tsv`, which git ignores (see `repo_skeleton/config/readme.md`).
- **Don't use GitHub's "template repository" button.** It copies the files without the setup script's name substitution or data folders.

## What gets created

```
<root>/
├── shared/{databases,references,envs}/   created only if missing
└── <name>/
    ├── readme.md
    ├── repo/          git: README.md, 00_start_here.md, docs/, config/, scripts/, tools/, workflow/, envs/, tests/,
    │                  runs/ (record of every finished run), results/ (evidence)
    ├── data/raw/      md5sums.txt
    ├── data/external/
    ├── work/          runs: <module>/<YYYYMMDD_description>/
    ├── results/       promoted files over 50 MB: <module>/<run_id>/
    └── scratch/
```

The rules are in `repo_skeleton/docs/reference/layout.md`, adopted as D-002 in each new investigation.

## The record (repo/docs/)

| File | Purpose |
|---|---|
| `00_start_here.md` | Entry point; reading order for every session |
| `reference/analysis_guardrails.md` | General rules (sections 1-7) plus field-specific rules (section 8, to fill in) |
| `reference/session_protocol.md` | How sessions open, work and close |
| `reference/layout.md` | Directory layout and data rules |
| `reference/contract_template.md`, `handoff_template.md` | One pair per module |
| `reference/external_locations.tsv` | Every file kept outside git: size, checksum, location, accession or how to regenerate |
| `reference/data_provenance.tsv` | How each primary file was made, one row per step from the sample |
| `reference/standalone_rules.md` | What a clone must account for, and how to fix a failure |
| `reference/glossary.md`, `session_index.md` | Lookups |
| `state/current_status.md` | Living status |
| `state/decision_log.md` | Append-only decisions (D-001 and D-002 pre-filled) |
| `state/dead_ends.md`, `open_questions.md`, `known_pitfalls.md` | Retired approaches, open questions, traps |
| `state/claims_ledger.tsv` | One row per reportable claim (`claims_ledger_readme.md`) |

## Tools (repo/tools/)

| Tool | Does |
|---|---|
| `check_claims.pl` | Checks every ledger row against its evidence file; `--update` records passes |
| `test_check_claims.t` | 39 unit tests for the checker (`prove tools/test_check_claims.t`) |
| `make_data_inventory.pl` | Inventory of repository files with checksums; `--scan <key>` adds data tiers |
| `new_module.sh` | Contract and handoff from the templates |
| `new_run.sh` | Run directory with `cmd.sh` and `inputs.tsv` to fill in |
| `start_run.sh` | Launches a run once: checks code and inputs, records commit and environment, logs all output |
| `finish_run.sh` | Checksums, write-protection, record into `runs/`, promotion of listed files |
| `promote_run.sh` | Adds evidence files from a finished run; never replaces one |
| `register_external.pl` | Adds a file or folder outside git to `external_locations.tsv`, with size and checksum |
| `check_standalone.pl` | Lists anything a clone could not account for |
| `scripts/lib/Paths.pm`, `paths.R` | Find data by key from Perl or R (`tools/paths_lookup.sh` from the shell) |

Perl and shell use core modules, GNU coreutils and git only; R uses base R only.

## Light use

For a short investigation (a few weeks, one or two modules), keep these and leave the rest as stubs: `00_start_here.md`, the guardrails, `decision_log.md`, `dead_ends.md`, one contract and handoff per module, and ledger rows only for numbers that will be published. The layout and run tools are worth keeping at any size.

## Changes from the Penicillago record

- The record lives in `repo/docs/` inside the analysis repository, so one git history holds code and record. Tools live in `tools/` rather than `reference/`.
- Any module number `mNN`, not m01-m11.
- `gp02_only` became `external_only`. Such a row is checked wherever its file is reachable and reported as NOTE elsewhere; `--update` keeps the status.
- Ledger evidence paths can use `{key}/...` from `config/paths.tsv`, so large outputs outside git are checked on the server.
- Saving uses git (`git commit`, `git push`), not `pplx project files submit`; there is no Brain step.
- The guardrails keep sections 1-7 nearly unchanged, add a general rule against circular selection, and move field-specific traps to section 8.

## Known limits

- Locators read text files only (`tsv:`, `tsvcount:`, `grep:`, `line:`). Values in HDF5, AnnData or databases need an exported text table, or a new locator type.
- The approval steps assume one investigator. A team should name the approver in each decision.
- The standalone check trusts `inputs.tsv`: it can't see an input that was used but not listed. It checks that large files are described, not that they still exist. More in `repo_skeleton/docs/reference/standalone_rules.md`.

## Changing the template

The contract and design for self-contained projects are in `development/`. Existing projects are not updated automatically. The run tools, path readers, `external_locations.tsv` columns and standalone check depend on each other, so bring them into an older project together, not singly.
