# Roadmap of dat

Each step is useful by itself. [DESIGN.md](DESIGN.md) explains the terms.

## 1. Safe storage

- [ ] store results by hash, so that two runs with equal file names are both kept
- [ ] make `dat push` and `dat pull` fail if any file was not copied
- [ ] start a new notebook entry for each new run in the same directory
- [ ] make eLabFTW optional at installation

Done when two runs that both write `out.nc` can be restored completely.

## 2. Recorded runs

- [ ] `dat run` with declared inputs and outputs
- [ ] run records in `.dat/runs/`, also for failed runs
- [ ] file restriction with Landlock, network off
- [ ] `dat trace <file>`: the run, code and inputs behind a file
- [ ] `dat repeat <run>`: compare identical or within a tolerance

Done when a test program cannot read an undeclared file by any path, including links,
open file descriptors and child processes.

## Trial

One real run of the orbit code [SIMPLE](https://github.com/itpplasma/SIMPLE) must
show:

1. One command records everything needed.
2. A second machine reproduces the result within a stated tolerance.
3. An AI agent can change and repeat the run, and cannot read another project or
   a password.

The third point uses an early version of the agent rules from step 4. The later
steps begin only if all three hold and dat takes less work than copying files and
writing notes by hand.

## 3. Places and caches

- [ ] named places: scratch, cache, store, archive ([#1](https://github.com/lazy-fortran/dat/issues/1))
- [ ] `dat probe`: measured latency and bandwidth, choice of the fastest source
- [ ] automatic removal of cached copies that have a verified kept copy
- [ ] ramdisk as scratch
- [ ] Slurm jobs, with the restriction on every MPI rank
- [ ] packing of small files for tape and network
- [ ] reuse of results from confined runs

Done when a full cache can be deleted at any time without losing a result.

## 4. People and agents

- [ ] policy file, groups from the existing login, `dat check`
- [ ] labels that results inherit
- [ ] agent sessions with a proxy for passwords and named sites

Done when automated attack tests cannot read an undeclared file, reach another
site or obtain a key.

## 5. Exchange and long-term operation

- [ ] RO-Crate export for publications
- [ ] list of results that are cheaper to recompute than to keep
- [ ] storage periods, quotas, encrypted archives, list of all copies, test restores

## Later decisions

- Fortran core with the store of fo, after the trial has settled the record format
- Logos as a place to run a job, once it can start a program built by its own
  compiler
