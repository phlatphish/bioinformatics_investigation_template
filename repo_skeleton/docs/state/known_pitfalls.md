# Known pitfalls

Technical traps that have caused errors or lost time. Read before writing commands or quoting numbers. Each entry: the trap, how it shows up, and the fix.

## Identifiers and denominators

- **Always state the denominator and the stage** of any count.

## Tools and versions

## Servers and environments

- **Squash and rebase merges discard the commits that runs recorded.** Shows up as rule R3 in `tools/check_standalone.pl`. Fix: merge pull requests with a merge commit.
- **`{results}/...` is outside git; `results/...` is in it.** Promoted files of 50 MB or less are only in the second.
