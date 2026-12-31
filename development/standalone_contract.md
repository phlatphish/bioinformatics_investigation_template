# Self-contained projects: template revision (contract)

Status: APPROVED 2026-12-30 by the repository owner. T1 approved 2026-12-30 (`standalone_design.md`); T2 built, awaiting review.
Repository: `phlatphish/bioinformatics_investigation_template`, currently at e4e1fed. It is public, so this contract contains no results or private details from any project.

## Question

Can the template be changed so that a clone of any future project's repository is enough to understand it, check its claims and continue it?

## What "fully specified in its git repo" means here

A clone contains:

1. the question, rules, decisions, status and session records;
2. the evidence file behind every reportable claim;
3. the exact commands, tool versions, environment and log for every finished run;
4. the origin of every primary input, including steps done before the project began;
5. for each file too large for git: its checksum, size, location and accession, or how to regenerate it;
6. code that runs from any location once the large data are in place.

Raw data, databases and large intermediates stay outside git.

## Why it is needed

The template already keeps the record in git and names the repository as authoritative. These gaps remain:

| Gap in the template at e4e1fed | Consequence |
|---|---|
| `finish_run.sh` copies chosen outputs to a `results/` folder outside git. No tool copies them into the repository | In the one project created from the template so far, no ledger claim has its evidence in the repository |
| `cmd.sh`, `env.yml` and `run.log` stay in `work/`, which the layout rules describe as regenerable and not backed up. Only `provenance.tsv` is copied out | The exact command for a result can be lost |
| No place to record how primary data were made (sample, library, sequencing, assembly) | A project can begin with an assembly whose assembler is unrecorded |
| `config/paths.tsv` is tracked and holds one machine's absolute paths | A clone elsewhere needs a replacement file before the tools work |
| No check that a clone is sufficient by itself | Gaps go unnoticed until someone looks |
| `finish_run.sh` fails when promoting files in subfolders, and leaves promoted folders readable only by their owner | Already diagnosed in that later project, with a replacement, `promote_run.sh` |
| New projects have no `README.md`, licence prompt or citation file | A newcomer has no introduction, and the terms of reuse are unknown |

## Proposed changes

| # | Change |
|---|---|
| 1 | Finishing a run always copies its command, provenance, environment, log and output checksums into the repository, at `runs/<module>/<run_id>/` |
| 2 | Files cited by the ledger are copied into `results/<module>/<run_id>/` in the repository. Files over the size limit stay outside and get a row in `external_locations.tsv` |
| 3 | New `docs/reference/data_provenance.tsv`: one row per step from sample to primary file, with command, version, source and accession. "Unknown" is allowed but must be written |
| 4 | Default paths are worked out from the repository's own location. Machine-specific paths go in an untracked local file |
| 5 | New `tools/check_standalone.pl`: lists every claim, run, input or script that a clone could not account for, and fails if there are any. Added to the session closing steps |
| 6 | `promote_run.sh` and the corrected `finish_run.sh` brought in from the later project |
| 7 | New project `README.md`, and fill-ins for the operating model (who runs analyses, who approves), licence and citation |
| 8 | Layout rules, session protocol, ledger notes, template README and tests updated to match |

## Size limit

Proposed: 50 MB per file, below GitHub's [50 MiB warning level](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-large-files-on-github). The tool stops and asks for a decision when a file is larger. It also reports total repository size, because GitHub recommends staying under 1 GB.

## Phases

Each phase ends with a report and an approval gate.

| Phase | Work | Done when |
|---|---|---|
| T1. Design | File formats, folder names and the exact rules of the standalone check | User approves a short design note |
| T2. Build | Changes 1 to 8, on a branch | The checks below pass; user reviews the pull request |
| T3. Trial | User creates a throwaway project on gp02 and finishes one small run | A clone of it in another folder passes the standalone check |
| T4. Lessons | Compare with the gap list written at the close of the Penicillago standalone-repository module (m12) | Each gap is prevented by the template, or listed as a known limit |

## Checks that define success

Run on small invented files, never on project data:

1. A new project with one finished run and one claim is cloned to a different path, without its data folders. The standalone check passes there.
2. The same clone with its evidence file removed fails, naming the claim.
3. The existing template tests still pass, updated where a rule has deliberately changed.

## Tools

Bash, core Perl and base R, as now. No new dependency.

## Stopping condition

Complete when T4 is accepted. Work stops for a decision if a change needs a new dependency or would alter the ledger's columns.

## Out of scope

- Updating existing projects. The template makes copies, so none change automatically.
- Hosting large data, a workflow manager, or automatic publication.
- Choosing the template's own licence. It has none, so this needs a decision, but not before T2.

## Decisions approved with this contract

| # | Decision | Approved |
|---|---|---|
| A | What goes into git | Run records and cited evidence, up to 50 MB per file |
| B | Timing | Start now in its own session; T4 waits for m12 to close |
