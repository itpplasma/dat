# Design of dat

This document describes what dat builds first. [VISION.md](VISION.md) shows the
whole environment. [ROADMAP.md](ROADMAP.md) lists the steps, and
[README.md](README.md) the commands that exist today.

## Question

Where did this result come from, can it be repeated, and who may use it?

One command answers the first two and enforces the third:

```sh
dat run --in equilibrium.nc --out losses.nc -- ./simple.x config.in
```

dat records the program, the inputs, the command and the results. The program
can read only the declared inputs and the installed system software, and write
only the declared outputs. Files named in the command, here `simple.x` and
`config.in`, count as inputs. The access rules of the project decide whether the
person starting the run may use these inputs at all.

The restriction serves three purposes at once:

- **Provenance.** The content of an undeclared file cannot enter the result
  unnoticed. The program gets "permission denied".
- **Caching.** A stored result can be reused, because all files of the user that
  could influence it are known.
- **Security.** A program or AI agent cannot open files outside its task.

A *project* is one git repository with its data.

## Objects

| Object | Content | Name | Changes |
|---|---|---|---|
| file | bytes | SHA-256 of the bytes | never |
| directory | names, hashes, types and execute permission of its entries | SHA-256 of that list | never |
| run record | program, inputs, command, environment, results | SHA-256 of the record | never |
| label | readable name such as `paper-fig3` | chosen by a person | points to another object |

At first, files are stored whole. Pieces ([VISION.md](VISION.md), section 1) follow in
step 6 of the roadmap.

Run records are small text files kept in the project's git repository under
`.dat/runs/`. Data stay outside git.

```json
{
  "command": ["./simple.x", "config.in"],
  "code": {"commit": "...", "modified": false, "program": "sha256:..."},
  "inputs": {"config.in": "sha256:...", "equilibrium.nc": "sha256:..."},
  "environment": {
    "system": "...", "libraries": {"libnetcdff.so.7": "sha256:..."},
    "variables": {"OMP_NUM_THREADS": "16"},
    "ranks": 1, "cpu": "...", "gpu_driver": null
  },
  "outputs": {"losses.nc": "sha256:..."},
  "exit": 0,
  "seconds": 5120,
  "confined": true
}
```

The program sees only the environment variables listed in the record. A failed run
is recorded too. A run started outside dat can be added afterwards
and is marked `"confined": false`.

## Repetition

`dat repeat <run>` fetches the recorded inputs, runs the command again and
compares the results. Results of parallel and GPU programs often differ in the
last digits, so there are two levels:

- **identical**: the hashes agree
- **within tolerance**: a comparison program named in the project accepts the
  difference

The record states the level reached and the machine it was reached on.

## Caching

Each cache belongs to the program that knows when its content is valid.

| Layer | Content | Owner |
|---|---|---|
| CPU cache, GPU memory | arrays in the inner loop | the program and its compiler |
| RAM | recently read files | the operating system |
| RAM layer of the store | recent objects | fx, on behalf of fo or dat |
| build cache | compiled modules, test results | fo |
| object cache on SSD | copies of data objects | dat |
| scratch on ramdisk or SSD | files of a running job | dat, one directory per run |
| store on hard disk or S3 | kept objects | dat |
| archive on tape | packed objects | dat |

fo and dat use the same library [fx](https://github.com/lazy-fortran/fx) with
separate stores and rules. fo holds many small entries that change with every edit.
dat holds few large objects that stay valid for years. fx writes compiled results
to disk only when they are used a second time. dat writes results to disk at once,
because they may have cost days.

### Promises

| Kind | Promise | Deletion |
|---|---|---|
| kept object | stored on at least two disks or servers | by a person, after the storage period set by the project |
| cached copy | can be fetched again | automatic, after a check that the kept object exists |
| recomputable result | can be computed again from its record | by a person, dat only suggests |
| scratch | none | automatic, once the declared outputs are stored |

### Choice of the source

If an object exists in several places, dat reads it from the one with the
smallest expected time

```text
t = N L + S / B
```

with the number of files `N`, the latency per file `L`, the size `S` and the
bandwidth `B`. `dat probe` measures `L` and `B` for each place on each machine.
For many small files the term `N L` dominates, so they are packed into one file
before they go to tape or over a network.

### Reuse of results

A run has the key

```text
K = SHA-256(command, program, inputs, environment, output names)
```

`environment` is the complete entry of the record. It includes the processor and
the version of the installed system, so a result is reused only on equal machines. A
project can loosen this. If a successful confined run
with the same key exists, dat offers its results instead of computing them again.
Failed and unconfined runs and runs with network access are never reused.

### Keeping or recomputing

Keeping a result is cheaper than recomputing it if

```text
p S T < n c
```

with the storage price `p` per size and time, the size `S`, the storage time
`T`, the expected number of later uses `n` and the cost `c` of one run. dat knows
`S` and the run time. The project sets `p`, `T`, `n` and the price of compute
time. dat lists candidates only among runs that were repeated successfully.

## Live results

`dat watch` keeps results current in the background, as Gremlin in fo does for tests.
[VISION.md](VISION.md), sections 6 and 7, describes the behaviour. The settings are part of
the project:

```toml
[watch]
build  = "fo build"    # after a change of the source
before = "fo test"     # run results only for tested programs
auto   = "5 min"       # compute stale results alone up to this run time
idle   = true          # background work without a change

[budget.background]
cores  = 8
memory = "32 GB"
```

- A stale result with a longer expected run time is listed and waits for a person.
- The expected run time comes from earlier records of the same program.
- Background work runs in a control group with low weight and is paused for
  interactive work.
- fo and dat take their processors from one pool in fx, so that they never overload
  the machine together.
- `dat status` shows current, stale, running and waiting results, for people as text and
  for agents as JSON.

## Network

In the [model](MODEL.md), another machine is a further place. dat starts with explicit operations, each with a time
limit:

- fetch or store an object by its hash
- submit a job and ask for its state
- open a stream

Objects never change and their name proves their content. An interrupted transfer
is therefore repeated safely, and a copy from an untrusted server is checked on
arrival. A run gets its inputs completely before it starts, so a slow or broken link never hangs a running
program. A mounted folder that fetches on access comes later, for complete objects and with a time limit.

Transfers use rclone and ssh. Jobs go to Slurm.

## Access

### People

The policy is a text file in the project's git repository, so every change has an
author, a date and a review:

```toml
[data.measurements]
label = "confidential"
read  = ["group:plasma"]

[agent.default]
read    = ["project"]
write   = ["scratch", "branch"]
network = ["pypi.org"]
ask     = ["publish", "delete", "share-outside"]
```

In this example, only the group `plasma` may read the measurements. An AI agent
may read the project, write to scratch and to its own git branch, and reach one
site. It must ask a person before it publishes, deletes or passes on data.

Anything not allowed is denied. People and groups come from the existing login
system.

On a shared file system or S3 server, that system enforces who may read. dat sets
its permissions from the policy, and `dat check` reports differences.

### Programs

`dat run` confines a program with the Linux kernel functions Landlock (files) and
network namespaces (network). Landlock needs no administrator rights. Network
namespaces need a kernel setting that some clusters switch off.

- Network access is off by default. Local sockets such as that of `ssh-agent` are
  blocked as well, and dat closes all open files before the program starts.
- MPI between nodes needs the network of the cluster. Such a run must request it,
  and the record says so. dat starts on every rank, because the restriction covers
  only a process and its children.
- If the machine cannot enforce the restriction, a run with confidential data is
  refused. Any other run is recorded as `"confined": false`.

### AI agents

An agent is a program and gets the same confinement. In addition:

- The rules are enforced outside the model and read from the protected main
  branch. A changed policy in the agent's own branch has no effect, so text read
  by the agent cannot widen its access.
- Passwords and keys stay in a proxy outside the confinement. The agent asks the
  proxy for an operation and never sees the key.
- The proxy allows named sites only.
- A person approves only the few actions listed under `ask`. Frequent questions
  are approved without reading.

### Labels

Data are `public`, `internal` or `confidential`. A result gets the strictest label
of its inputs. Only a person can lower it, and the record names that person.

### Organisations

| Need | Solution |
|---|---|
| a person leaves | access ends with the central login |
| audit | the logs of the server that holds the data. Records of dat are not proof, because users write them |
| legal deletion | list of all copies of an object, so that each can be deleted. For archives on tape, one encryption key per project whose deletion makes the data unreadable. Records in git keep names and hashes only |
| separation of projects | no sharing of stored copies between projects, so a stored copy never reveals that another project has the same file |
| retention | period and storage quota per project in the policy |
| backup | scheduled test restores with a check of all hashes |

## Limits

- The Linux kernel and the administrators are trusted.
- Confinement does not hide the time, the processor or the existence and size of
  files from a program. A reused result is one valid result of these inputs, not proof that the program always
  gives the same numbers.
- dat orders its own background work on one machine. On clusters it uses Slurm.
- dat is not a file system, package manager, replacement for git or AI
  assistant. It uses the existing ones.

## Structure

dat is one command without a central server. `dat watch` and the proxy for agents run
only while they are used.

dat is written completely in Fortran. It builds on the library
[fx](https://github.com/lazy-fortran/fx), which has the store of files by hash, the cache of
results, the dependency graph and file watching. Functions of Linux are called through
`bind(c)`, the C interface of Fortran. fx itself contains some C for the operating system. dat starts rclone and curl as
separate programs, later also git, ssh and, on clusters, Slurm. Encryption uses an external
program, and eLabFTW is an optional export.

The storage `DAT_DATA` contains

```text
.dat/store/blobs/   files, named by their hash
.dat/store/trees/   directories: names, hashes and modes of their entries
.dat/runs/          one record per pushed run: metadata.json and the hash of its directory
```

`dat push` writes the record last, so a listed run is complete.

Tasks when all steps of the roadmap are done:

| Part | Task |
|---|---|
| objects | rules for the store of fx |
| runs | record, repeat, trace |
| confine | restrict files and network |
| watch | find stale results, order background work |
| places | caches, transfers, archive, Slurm |
| policy | people, programs, labels |
| export | eLabFTW, [RO-Crate](https://www.researchobject.org/ro-crate/) |

The record format is independent of the language and of the operating system. FortOS, the planned Fortran operating system of this organisation, can
later serve as a stricter place to run a job.
