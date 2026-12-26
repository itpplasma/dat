# Roadmap of dat

Each step is useful by itself. [DESIGN.md](DESIGN.md) explains the terms and
[VISION.md](VISION.md) the destination.

## 1. Safe storage (done)

- [x] store results by hash in the store of [fx](https://github.com/lazy-fortran/fx), so that
      two runs with equal file names are both kept
- [x] make `dat push` and `dat pull` fail if any file was not copied
- [x] start a new entry in the laboratory notebook eLabFTW for each new run
- [x] make eLabFTW optional
- [x] write dat completely in Fortran

Two runs that both write `out.nc` can be restored completely.

## 2. Recorded runs

- [ ] `dat run` with declared inputs and outputs
- [ ] run records in `.dat/runs/`, also for failed runs
- [ ] file restriction and network off through the [system interface](https://github.com/lazy-fortran/fortstd/blob/main/SYSTEM.md), first with Landlock on
      Linux. On macOS dat records the run and reports that files are not restricted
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

The third point uses an early version of the agent rules from step 5. The later
steps begin only if all three hold and dat takes less work than copying files and
writing notes by hand.

## 3. Live results

- [ ] graph of runs from their records, current and stale results, `dat status`
- [ ] reuse of results from confined runs, early stop at equal output
- [ ] `dat watch`: compute stale results in the background, with time limit and budget
- [ ] classes interactive, normal, background, with a pool shared with fo
      ([fx](https://github.com/lazy-fortran/fx))
- [ ] background work without a trigger: check hashes, repeat old runs

Done when an edit makes exactly the affected results stale, and background work does not
measurably slow interactive work.

## 4. Places and caches

- [ ] named places: scratch, cache, store, archive ([#1](https://github.com/lazy-fortran/dat/issues/1))
- [ ] automatic removal of cached copies that have a verified kept copy
- [ ] ramdisk as scratch
- [ ] Slurm jobs, with the restriction on every MPI rank
- [ ] packing of small files for tape and network
- [ ] fetch in advance for the next runs
- [ ] description of places and links with measured latency, bandwidth, price and failure rate (`dat probe`), in fx
- [ ] choice of source and place by [cost](MODEL.md#4-cost), with `dat where` for the reason
- [ ] proposal to keep, recompute or copy by the [cost of storage, use and loss](MODEL.md#6-keep-recompute-protect)

Done when a full cache can be deleted at any time without losing a result, a run continues with another copy after its
source is switched off, and estimated times agree with measured ones within a factor of two.

## 5. People and agents

- [ ] policy file, groups from the existing login, `dat check`
- [ ] labels that results inherit
- [ ] agent sessions with a proxy for passwords and named sites

Done when automated attack tests cannot read an undeclared file, reach another
site or obtain a key.

## 6. Exchange and long-term operation

- [ ] pieces of large files, comparison and copy of stores by hash
- [ ] second site and archive following the rule 3-2-1-1-0
- [ ] RO-Crate export for publications
- [ ] list of results that are cheaper to recompute than to keep
- [ ] storage periods, quotas, encrypted archives, list of all copies, test restores

## Later decisions

- dropping reproducible results without asking
- saved state of running programs with CRIU
- FortOS as a place to run a job, once it can start a program built by its own
  compiler
