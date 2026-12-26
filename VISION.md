# Vision: a working environment for research

You change a line of code. Affected parts are compiled, affected tests run, affected
results are computed again, cheap ones first, while you continue. Every figure knows its
code and data. Nothing is computed twice, nothing valuable is lost, and data are already
where they are needed next. A person, a terminal and an AI agent see the same state and
follow the same rules.

Several projects build this together. *fo* compiles and tests Fortran code. *dat* runs the
finished programs, records where results come from and manages the data. *FortOS* is an
operating system in development whose every part can be checked, starting from its first
machine code, and which follows the same ideas from the kernel up. Section 12 lists all owners.

This document is the destination. [DESIGN.md](DESIGN.md) describes what dat builds first
and [ROADMAP.md](ROADMAP.md) the order.

## 1. One store, many views

Everything of value is an object named by the hash of its content: a data file, a compiled
program, a run record, a saved memory image.

```text
file          list of pieces and a name
directory     names and hashes
block range   pieces addressed by position
object        a piece addressed by its hash
```

These are four views of one set of pieces, not four storage systems on top of each other. Tables with SQL, key and value, arrays
and search by words and meaning are further views of the same pieces
([one store, many views](https://github.com/lazy-fortran/fortos/blob/main/design/STORE.md#one-store-many-views)).
Three identities stay apart:

| Identity | Example | Property |
|---|---|---|
| hash | `sha256:9f2c...` | permanent, proves the content |
| name | `paper-fig3` | for people, can point to something else tomorrow |
| handle | an open file | access of one process, ends with it |

It follows directly that

- equal content is stored once within a store,
- a copy can be checked anywhere, also if it comes from an untrusted server,
- two writers of objects never conflict, because nothing is changed in place. Only names
  need an order of changes,
- a name can be moved back to an earlier state.

Large files are cut into pieces at positions that depend on the content. Inserting a few
bytes then changes one piece and not all that follow. The name of a file stays the hash of all
its bytes. The pieces are a matter of storage.

## 2. The layers

Fast memory is small and slow memory is large. The size `S* = L B`, latency times
bandwidth, separates two regimes. Reading `S*` at once spends half the time on latency. Reading
much less wastes the bandwidth, and reading ten times more reaches 90 % of it. Typical orders of magnitude, to be measured on each
machine:

| Layer | Latency `L` | Bandwidth `B` | `S*` | Role |
|---|---|---|---|---|
| processor cache | 1-10 ns | 1 TB/s | 1-10 kB | inner loop |
| GPU memory | 0.3 µs | 2 TB/s | 600 kB | parallel arrays |
| RAM, ramdisk | 0.1 µs | 100 GB/s | 10 kB | everything starts here |
| SSD | 0.1 ms | 5 GB/s | 500 kB | working set, cache |
| network in the building | 0.1 ms | 1-10 GB/s | 0.1-1 MB | cluster |
| hard disk | 10 ms | 200 MB/s | 2 MB | kept objects |
| object storage over the internet | 50 ms | 100 MB/s | 5 MB | partners, second site |
| tape | 1 min | 400 MB/s | 24 GB | archive |

The table explains most design rules: arrays are contiguous, small files are packed, large
files are read in pieces of several megabytes, and tape gets only packs of many gigabytes.

Movement between the layers:

```text
          compute
             |
   RAM  <----+---->  GPU memory
    |  \
    |   write in the background
    v
   SSD  ----->  hard disk / S3  ----->  tape
    ^                |
    +---- fetch before it is needed
```

- **RAM first.** What is in RAM is read from there. New data stay there as long as they fit.
- **Down by value.** Results of runs go to disk at once and count as finished only then.
  Compiled code goes to disk when it is used a second time. Scratch data stay in RAM.
- **Further down** in the background: second copy, hard disk, tape.
- **Up** in advance, because the dependency graph shows what the next run will read.
- **Compute goes to the data** if moving the data takes longer.
- **Caches are expendable.** Every cached copy can be erased at any time, because a kept object
  or a recipe exists.

The network is one more link between layers and not a border. Programs do not name the place of their data.
Place, age and cost can be looked up at any time, and a broken link gives an answer within a time limit instead of
a program that hangs. [MODEL.md](MODEL.md) describes the common model for storage, computing, failures and
cost.

## 3. Four structures, four savings

| Structure | Finds | Saves by | Used for |
|---|---|---|---|
| array | position | computing many elements at once | simulation, data |
| hash table | equality | storing equal content once | store, caches |
| tree | order, range | reading a summary instead of all | directories, indices of HDF5 and Zarr |
| graph | relations | not repeating known work | builds, runs, origin of results |

One rule: hash tables, trees and graphs locate the data once, outside the loop. The loop
sees a plain array.

## 4. A result is bytes or a recipe

The run record is a recipe: program, inputs, environment, command. From it the result can be
produced again, for many parallel programs only up to the last digits. Within this limit, a
stored result is a cache of its recipe, and storage and computing time can be exchanged:

```text
keep        if  p S T < n c
recompute   otherwise
```

(price of storage `p`, size `S`, time `T`, expected uses `n`, cost of one run `c`)

[MODEL.md](MODEL.md#6-keep-recompute-protect) extends this by waiting, copies and the damage of a loss.

- small and expensive to compute: keep on a fast layer
- large and cheap to compute: keep the recipe
- between: keep on a slow layer

The recipe, the inputs and the code are always kept. At first a person decides and dat only
suggests. Later a project can allow dat to drop a result by itself, if

- its recipe has reproduced it, identically or within the tolerance of the project,
- nobody has marked it as permanent.

## 5. One action for compiling, testing and running

```text
action = program + inputs + environment + command  ->  outputs
```

Compiling a file, running a test and running a simulation are the same operation. Its key is
the hash of the left side, and equal keys give a stored result. This is safe only if the left side
is complete. dat therefore *confines* a run: the program can read only what was declared.

| | compile, test (fo) | run (dat) |
|---|---|---|
| duration | milliseconds to minutes | seconds to weeks |
| outputs | many, small | few, large |
| lifetime | weeks, limited by size | years |
| after loss | computed again without notice | may cost a week, so written to disk at once |

The library [fx](https://github.com/lazy-fortran/fx) holds what both need: store, RAM layer
above the disk, cache of action results, dependency graph, file watching, safe removal.
fo and dat add only their own rules.

## 6. Live results

Gremlin, the resident process of fo, watches the source, builds and runs affected tests after
every edit. `dat watch` does the same for results.

1. **The graph needs no workflow language.** If a run reads a file that another run wrote,
   the records already connect them. The project names the command that builds its programs.
   After an edit dat calls it, and a program with a new hash makes its results stale.
2. **Affected only.** After a change, everything that depends on it is marked *stale*.
   Everything else stays valid.
3. **Early stop.** If a repeated run gives the same result as before, later runs stay valid.
   Same means equal bytes. For files with time stamps or rounding differences, the project can
   name a comparison program.
4. **Consistent state.** Each round works on a frozen copy of the inputs. Edits made meanwhile
   start the next round.
5. **Tests first.** A changed program runs only after its tests have passed, if the project
   says so.
6. **The last good result stays visible**, marked as current or stale, never replaced by a
   half-finished one.

### Work without a trigger

Idle machines do useful work, in this order:

1. compute stale results that are cheap
2. fetch data that the next runs will read
3. write new results to their second place
4. repeat a few old runs and report those that no longer reproduce
5. read stored objects and compare their hashes
6. pack, move to slower layers, free the cache
7. restore a sample from the archive

Each list is finite. When all is done, the machine is quiet until something changes.

## 7. Priorities and scheduling

| Class | Example | Guarantee |
|---|---|---|
| interactive | a person waits | goes first, others give way |
| normal | submitted run, agent | fair share between projects and users |
| background | section 6 | uses only what is left |

Within a class, the order follows from

- dependencies: inputs before results
- a deadline or a priority set by a person
- benefit per cost: short runs that make many results current come first
- place: runs whose inputs are already in the cache come first
- waiting time, which raises the priority so that nothing waits forever

Quality of service covers every shared resource, not only processors:

| Resource | Means on Linux |
|---|---|
| processor | weights and pausing of control groups |
| RAM | limit per run, no start without enough free memory |
| disk | weights per class |
| network | bandwidth limit for background transfers |
| GPU | one owner at a time |
| money and energy | budget per project |

Background work pauses when a person needs the machine. A pause frees processors, but neither
RAM nor GPU memory. Background work therefore gets only a part of both, so that interactive
work finds room. An agent has a budget and cannot raise its own priority.

There are three levels, each with one owner:

| Level | Scheduler |
|---|---|
| inside a program | OpenMP, MPI, GPU runtime |
| on one machine | one pool in fx, shared by fo and dat |
| on a cluster | Slurm. dat submits and follows jobs and does not replace it |

## 8. Parallelism

| Structure | Form | In Fortran |
|---|---|---|
| array | same operation on all parts | `do concurrent`, OpenMP, coarrays, MPI, GPU |
| tree, graph | independent tasks | one task per branch |
| hash table | writers without conflict | equal content gives the same object |
| runs | independent runs of a scan | one job each |

A scan over 1000 parameters is 1000 actions. An interrupted scan continues where it stopped,
because finished actions have stored results.

## 9. Copies and backup

A directory is named by the hash of its entries, so the hash of the top directory stands for
everything below. Two stores compare it first and descend only where it differs. The receiving
side fetches. The source has no write access to it, so a broken or attacked source cannot
delete older copies.

The rule is 3-2-1-1-0: three copies, two kinds of media, one elsewhere, one that cannot be
changed, zero errors in test restores.

Source code stays in git, large files outside. git-LFS and existing HDF5, NetCDF and Zarr
files are read as they are. dat adds no new file format and no new file system.

## 10. Saved state

A running program can be kept in the same store. Only changed memory is copied and then written
to disk in the background. After a power failure, work continues at the last image that reached
the disk.

| | Run record | Saved state |
|---|---|---|
| answers | how was this computed? | where was it interrupted? |
| lifetime | permanent | until the next image |

On Linux, CRIU can do this for programs on one machine. GPU memory, connections to other
machines and files changed since then need separate treatment. dat can use CRIU for long runs.
In FortOS it becomes a property of the whole system: memory is the fastest layer of the store,
and a power failure loses the time since the last image.

## 11. The same ideas for AI agents

The text an agent can hold at once is a small, fast memory layer with the same rules:

| Data | Agent |
|---|---|
| read the index, then one piece | read a summary, then one section |
| store equal content once | state each fact in one place |
| keep the recipe, drop the bytes | keep the link to the source, drop the text |
| fetch in advance | prepare what the next step needs |

A summary may replace its source only if a link leads back to it. The agent works in the same
store, with the same records and under the same policy as a person, usually with fewer rights.
There is no second memory and no second system of rights. It finds passages with their source and age through the
[search](https://github.com/lazy-fortran/fortos/blob/main/design/STORE.md#search) of the store.

## 12. Owners

| Part | Section | Project |
|---|---|---|
| compile, test, Gremlin | 5, 6 | [fo](https://github.com/lazy-fortran/fo) |
| [model](MODEL.md) of places and links, store, RAM layer, action cache, graph, watching, [pool of one machine](https://github.com/lazy-fortran/fx/issues/113), [large objects](https://github.com/lazy-fortran/fx/issues/114) | 1, 2, 5, 7 | [fx](https://github.com/lazy-fortran/fx) |
| runs, live results, data layers, copies, access, saved state on Linux | 2, 4-7, 9, 10 | dat |
| parallel language features, the compiler for Linux and FortOS | 8 | [ffc](https://github.com/lazy-fortran/ffc) |
| [what a person sees](https://github.com/lazy-fortran/fortshell/issues/9) | 6 | [FortShell](https://github.com/lazy-fortran/fortshell) |
| [voice](https://github.com/lazy-fortran/forthost/issues/5), agents in applications | 11 | [forthost](https://github.com/lazy-fortran/forthost) |
| assistant | 11 | [Forty](https://github.com/lazy-fortran/forty) |
| [operating system](https://github.com/lazy-fortran/fortos/blob/main/DESIGN.md): rights, budgets, branches, saved state of the whole system, GPU, Linux programs | 7, 10, 11 | FortOS |

State in December 2026:

| Part | State |
|---|---|
| store | in use by fo and dat |
| RAM layer above disk, action cache, graph, watching | in use by fo |
| complete runs stored by hash, listed and restored | in use by dat |
| Gremlin for tests | in use |
| pool of one machine | in fo for Gremlin only, to be shared through fx |
| shared store for compiled code over the network | in use by fo |
| recorded and confined runs, live results | designed |
| pieces of large files, data layers beyond the local disk, copies, tape | planned |
| saved state | planned |

## 13. Limits set on purpose

- **No hidden cost or failure.** The place is chosen by the system, but time, cost, age and failure can always be seen
  ([MODEL.md](MODEL.md)).
- **No automatic deletion of what cannot be proved to be reproducible.**
- **No replacement for git, Slurm, HDF5 or the file system on Linux.** Only FortOS keeps the store directly
  on the disk.
- **No required central server.** One user on one laptop gets the full benefit.
- **Each part is useful alone.** The vision may take years, and each step has to pay for itself.
