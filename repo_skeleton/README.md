# __NAME__

TODO(customize): two or three sentences for a newcomer: the question, the organism or system, and the intended outcome.

Start with [`00_start_here.md`](00_start_here.md). It gives the reading order and shows where everything is.

## What this repository holds

The question, decisions, status and session records (`docs/`), the code (`scripts/`), a record of every finished run (`runs/`), and the evidence file behind each reported value (`results/`, indexed by `docs/state/claims_ledger.tsv`).

Raw data, databases and files over 50 MB are not here. `docs/reference/external_locations.tsv` gives the size, checksum and location of each, and its accession or how to regenerate it. `docs/reference/data_provenance.tsv` records how the primary data were made.

## Use a clone

```bash
git clone <url> __NAME__/repo      # a full clone, not --depth 1
cd __NAME__/repo
perl tools/check_claims.pl         # every value against its evidence
perl tools/check_standalone.pl     # anything this clone cannot account for
```

Neither check needs the large data. To run analyses, put the data beside `repo/` as described in `docs/reference/layout.md`, or give their locations in `config/paths.local.tsv` (`config/readme.md`). The tools need Bash, GNU coreutils, git and Perl; R scripts need R.

## Licence and citation

TODO(customize): the licence, with a LICENSE file, or "All rights reserved" until one is chosen.

To cite this work, see [`CITATION.cff`](CITATION.cff).
