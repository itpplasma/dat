# Design of dat

This document describes the target. [ROADMAP.md](ROADMAP.md) lists the steps, and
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
- **Caching.** A stored result can be reused, because all file contents that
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

Files are stored whole. Splitting them into blocks is added only if measurements
on real data show a worthwhile saving.

Run records are small text files kept in the project's git repository under
`.dat/runs/`. Data stay outside git.

```json
{
  "command": ["./simple.x", "config.in"],
  "code": {"commit": "...", "modified": false, "program": "sha256:..."},
  "inputs": {"config.in": "sha256:...", "equilibrium.nc": "sha256:..."},
  "environment": {
    "libraries": {"libnetcdff.so.7": "sha256:..."},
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
| build cache | compiled modules, test results | fo |
| object cache on SSD | copies of data objects | dat |
| scratch on ramdisk or SSD | files of a running job | dat, one directory per run |
| store on hard disk or S3 | kept objects | dat |
| archive on tape | packed objects | dat |

The build cache stays in fo. It holds many small entries that are valid for one
compiler and change with every edit, while dat holds few large objects that
stay valid for years. Both name content by SHA-256, so a common library remains
possible.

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

`environment` is the complete entry of the record. If a successful confined run
with the same key exists, dat offers its results instead of computing them again.
Failed and unconfined runs are never reused.

### Keeping or recomputing

Keeping a result is cheaper than recomputing it if

```text
p S T < n c
```

with the storage price `p` per size and time, the size `S`, the storage time
`T`, the expected number of later uses `n` and the cost `c` of one run. dat knows
`S` and the run time. The project sets `p`, `T`, `n` and the price of compute
time. dat lists candidates only among runs that were repeated successfully.

## Network

Access to another machine is always a visible operation with a time limit:

- fetch or store an object by its hash
- submit a job and ask for its state
- open a stream

Objects never change and their name proves their content. An interrupted transfer
is therefore repeated safely, and a copy from an untrusted server is checked on
arrival. Remote data are never presented as local files, because a program could
then not tell a memory access from a slow or failed transfer.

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
- dat is not a scheduler, file system, package manager, replacement for git or AI
  assistant. It uses the existing ones.

## Structure

dat is one command without a central server. The proxy for agents runs only during
their session. dat is written in Python with the standard library and calls git,
rclone and ssh, on clusters also Slurm. Encryption uses an external program, and
eLabFTW is an optional export.

| Module | Task |
|---|---|
| objects | hash, store, verify |
| runs | record, repeat, trace |
| confine | restrict files and network |
| places | caches, transfers, archive, Slurm |
| policy | people, programs, labels |
| export | eLabFTW, [RO-Crate](https://www.researchobject.org/ro-crate/) |

A Fortran core that shares the store of fo is considered once the record format
has proved itself. The format is independent of the language and of the operating
system. Logos, the planned Fortran operating system of this organisation, can
later serve as a stricter place to run a job.
