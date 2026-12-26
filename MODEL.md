# One model for data and computing

A program names data and work, not the place of either. The system decides where data lie and
where work runs, across processor cache, GPU, disk, cluster and cloud. This changes time, cost
and risk, never the validity of the result. Everything it decides can be looked up and overruled.

The model is the common basis of fx, fo, dat and FortOS. [VISION.md](VISION.md) shows what it is used
for. State: design. Section 10 says what exists.

## 1. Machines are places and links

A *place* stores or computes. A *link* connects two places. A few measured numbers describe them:

| Place | Link |
|---|---|
| capacity | latency `L` |
| computing rate and form of parallelism | bandwidth `B` |
| content survives power-off, or not | both ends fail **together**, or independently |
| price | both ends are **trusted** equally, or not |
| groups that fail together | memory is kept coherent by the hardware, or not |

Orders of magnitude, to be measured on each machine:

| Link | `L` | `B` | Fail together | Same trust |
|---|---|---|---|---|
| core to RAM | 0.1 µs | 100 GB/s | yes | yes |
| processor to GPU | 1-10 µs | 50-500 GB/s | yes | yes |
| RAM to SSD | 0.1 ms | 5-10 GB/s | yes | yes |
| node to node, cluster network | 1-2 µs | 50 GB/s | no | yes |
| network in the building | 0.1 ms | 1-10 GB/s | no | mostly |
| RAM to hard disk | 10 ms | 0.2 GB/s | yes, but a USB disk can be unplugged | yes |
| internet, cloud | 10-100 ms | 0.1-1 GB/s | no | no |

In latency and bandwidth, the network is not a class of its own: a cluster network is faster than a
disk. Caching, reading ahead and choosing a good size of request are therefore the same on every link.
Three properties need rules of their own: **failing together** and
**trust** (sections 3 and 5) and **coherent memory** (section 7). They do not coincide with the border of a machine.

## 2. Four things

| Thing | Property | Example |
|---|---|---|
| **value** | never changes, named by its hash | file, array, program, record, saved image |
| **name** | points to a value, changes in one order | `paper-fig3`, a project folder, a branch on one git server |
| **task** | values in, values out | compile, test, run, query, convert |
| **service** | keeps a state that changes, answers operations | editor, database server, language model, device |

Every kind of storage and computing is a combination. The state of a folder is a value that lists
file names and hashes, and the folder is a name for the latest state. A
database is a log of values, indices made by tasks, and a service that orders the changes. A simulation is a task,
and its saved image a value.

## 3. Laws

1. **A value is the same everywhere.** Copies can be made without coordination, and every copy can be
   checked. A cache cannot be out of date. Only removing a copy that counts as kept is a change in the list of
   copies and follows law 3, so that two places never drop the last two copies at once.
2. **A task sees only its inputs.** It can therefore run at any permitted place, run again after a failure, and its
   result can be used again. If two runs differ in the last digits, the first recorded result counts.
3. **A name has one order of changes.** Who reads it asks for `current`, which can fail if the link is broken, or
   for `known`, which always answers and states its age.
4. **A service lives at one place at a time.** Others send operations. The place is a name and is valid for a limited time. A
   service that cannot renew it stops, and only then may another place continue from the saved image and the list of
   later operations.
5. **The place changes time, cost and risk, never the validity of the result.** Rounding may differ between processors
   and in parallel sums. The record names the kind of processor, and the project defines the tolerance.
6. **A broken link gives an answer within a time limit:** another copy, another place, the known state with its age, or an error.
   For an operation on a name or service, the answer can also be "outcome unknown". Each operation has a number, so that
   sending it again has no second effect.
7. **Nothing leaves the circle of trust without a right,** and nothing exceeds a budget. Encrypted copies may lie
   outside.

The laws 1 and 2 make caches and distribution safe on every link. What cannot be hidden from anyone, order and
failure, is limited to names and services.

## 4. Cost

Copying the size `S` over one link, and running a task with `W` operations that moves `Q` bytes between memory and
processor with rate `P`:

```text
t_copy = L + S / B
t_run  = t_start + max(W / P, Q / B_mem) + t_exchange between its parallel parts
```

The system estimates for each permitted place

```text
copy missing inputs + wait + run + copy results     (time, money, energy, risk)
```

and takes the best one for the class of priority. Recomputing a value is one more way to get it (section 6). The estimates come from
records of earlier runs. A bad estimate of the place costs time and cannot cause a wrong result.

Example: a task needs 100 GB and takes 60 min here and 10 min on a faster machine. The gain is 50 min.

| Link | Copying 100 GB | Decision |
|---|---|---|
| 10 GB/s | 10 s | move the data |
| 1 GB/s | 100 s | move the data |
| 0.1 GB/s | 17 min | move the data, if the machine is free |
| 0.02 GB/s | 83 min | compute here |

Two rules follow for every link:

- One request should be about ten times `L B`. Where a link serves several requests at once, smaller ones are sent in
  parallel. On a hard disk they are combined, because its head can be at one place only.
- A task should last much longer than starting it and moving its data. Smaller work is combined.

## 5. Failure and redundancy

Every place and every link fails at some time. The model treats this as a number, like latency. For each place it
knows the failure rate `f` and the *groups* that fail together: disk, machine, building, operator, software version.

Redundancy exists in three forms, and a value may use any mixture:

| Form | Extra storage | After a failure | Suited to |
|---|---|---|---|
| copy | 100 % per copy | read elsewhere at once | small, often used |
| parity, as in RAID: `k` parts and `m` more, any `k` are enough | `m / k`, for 8 + 3 parts 38 % | read `k` parts and calculate | large, rarely used. At most `m` parts per group: for the loss of a building, 8 + 3 parts need four buildings |
| recipe: the task that made it | nearly none | compute again. Equal bytes restore the value. Otherwise the result is a new value, recorded as equal within the tolerance | cheap to compute |

For `n` copies that fail independently and are replaced within the time `R`, the expected number of losses per year is about

```text
q = n f (f R)^(n-1)                         n copies
q = (k+m) C(k+m-1, m) f (f R)^m             k + m parts, C(a, b) = number of choices of b out of a
```

With `f` = 2 % per year and `R` = 1 day, this gives 2 % for one copy, 2 in a million for two and 2 in ten
billion for three. In reality fire, theft, a wrong command or a faulty program then dominate. The probability
of each group that contains all copies is therefore added to `q`. **A
second building or a copy that nobody can delete is therefore worth more than a third disk.** Requirements name the group:
"survives the loss of a building".

The same thought applies to everything, not only to disks:

| Failing part | Redundancy |
|---|---|
| value | copies, parity, recipe. The hash finds silent errors, repair starts by itself |
| link | second path, other copy |
| machine, during a task | start the task elsewhere (law 2). Slow ones are started twice if this pays |
| long coupled task | saved images at the interval `sqrt(2 C M)`, `C` time per image, `M` mean time between failures |
| name | list of changes at three places, two of which must agree |
| service | saved image and list of later operations at a second place. An operation is confirmed after the second place has it |
| wrong result by hardware | repeat a sample on another machine |
| update, configuration | the previous version remains and is started if the new one fails |
| mistake of a person or an agent | earlier states of all names |
| cipher | two methods, exchangeable suites |

Example: 1,000 nodes that each fail once in five years give `M` = 1.8 days. If an image costs one minute, the best interval
is 1.2 hours.

## 6. Keep, recompute, protect

Storing, computing, waiting and losing are costs in the same unit. For each value the system compares the forms
of keeping it by

```text
K = p r S T   +   n (a + w t)   +   q V
    storage       use               loss
```

| Symbol | Meaning |
|---|---|
| `S`, `T` | size, period considered |
| `p` | price of storage per size and time at this place |
| `r` | stored bytes per byte of content: 0 for recipe only, 1.38 for 8 + 3 parts, 2 for two copies |
| `n` | expected number of uses in the period |
| `a`, `t` | cost and duration of one use: fetching, or computing again |
| `w` | value of waiting time of a person, zero for background work |
| `q` | probability of losing it in the period: section 5 for copies and parts, for a recipe the probability that it no longer works |
| `V` | damage by the loss: for copies the cost of computing again, if a recipe exists. Otherwise, and for the recipe itself, a value set by a person |

Examples for one year, with assumed prices of 50 EUR per TB and year and 0.02 EUR per core hour:

| Value | Keep one copy | Recipe only | Decision |
|---|---|---|---|
| 2 TB, computed in 30 min on 64 cores, used 3 times | 100 EUR | 2 EUR and 1.5 h of waiting | recompute if an hour of waiting is worth less than 65 EUR, otherwise keep |
| 10 MB, computed in 100,000 core hours | less than 0.01 EUR | 2,000 EUR per use | keep, in several copies |

| Measurement of 1 TB that cannot be repeated, `V` = 100,000 EUR | Storage | Expected loss | Sum |
|---|---|---|---|
| one copy, `q` = 2.1 % | 50 EUR | 2,100 EUR | 2,150 EUR |
| two copies in one building, `q` = 0.11 % | 100 EUR | 110 EUR | 210 EUR |
| two copies in two buildings, `q` = 0.01 % | 100 EUR | 10 EUR | 110 EUR |
| a third copy that nobody can delete, `q` below 0.001 % | 150 EUR | less than 1 EUR | 150 EUR |

Assumed per year: failure of a disk 2 %, loss of a building 0.1 %, a wrong command or program that reaches all copies that
can be deleted 0.01 %. Such rare events are poorly known. The rule of a project, for example three copies of
measurements with one that cannot be deleted, is therefore a lower limit, and the calculation only chooses above it.

Large and quickly computed values thus become recipes by themselves, small and expensive ones are kept and copied. In
between, the place changes: SSD while in use, then disk with parity, then tape.

Two costs are easily overlooked:

- **A recipe ages.** Programs, licences and processors disappear. Its `q` rises unless it is repeated from
  time to time, which background work does. Inputs and program must be kept, and their storage counts too.
- **`V` is often unknown.** The system then asks once per project or takes a cautious value. Measurements and what
  people wrote are never dropped by calculation.

At first the system only proposes and shows the calculation. It acts alone when a project allows it, the recipe has
reproduced the value and nobody has marked it as permanent. `n` and `q` are estimated from the records and corrected.

## 7. Parallel work

What can be split over which link depends on how often the parts talk to each other:

| Form | Needs | Decided by |
|---|---|---|
| vector, threads on common data | coherent memory | program, compiler, OpenMP |
| GPU | high bandwidth, much equal work | program, compiler |
| coupled parts, as in MPI | latency of microseconds, places that start and fail together | program. The system reserves the places as a group |
| stages of a stream | bandwidth | system |
| independent tasks | any link | system |

The border is a task. Inside, the program controls exchange and place as today, over a network that connects only the parts
of this task, because a fluid simulation on
1,000 nodes cannot be spread by a general rule. Outside, the system does it. ffc can move the border
later, when `do concurrent` or coarrays tell it enough.

## 8. Requirements instead of places

Without any instruction everything works. Those who need more say what matters:

```text
ready within 1 h
survives the loss of a building
stays at TU Graz
costs at most 20 EUR
at faster-machine              a fixed place is always possible
```

On request, everything is visible: where copies lie, where a task runs and why, age, cost, remaining
budget. Before an action takes much longer or costs more than usual, the system says so. An AI agent uses the same
questions and answers as a person.

Cloud computing needs no additional concept. A rented machine is a place with a price and a long start, object storage a
place with large `L`, a cheap machine that can be withdrawn a place that fails often. Law 2 lets its
tasks run elsewhere.

## 9. A seamless change

Nobody has to give up how they work today. Existing forms are views of the same four things, and each
person changes at their own pace.

| Today | With fo and dat on Linux | In FortOS |
|---|---|---|
| folders and files | stay. A project folder can be recorded and restored. Later: a mounted folder shows data from any place and fetches on access | folders are a view of names, for people and old programs |
| searching by hand | ask: "input of figure 3", "runs with B > 2 T" | the usual way, folders remain |
| `sbatch`, copying to the cluster | same script with a list of inputs and outputs, dat copies them | the same task, place chosen by the system |
| database server | SQL on records and tables without a server. PostgreSQL stays possible | index and query are part of the store |
| git | stays, large data beside it | stays, stored as values |
| backup by script | rule per project | part of the store |
| cloud drive, S3 | further places | the same |
| SSH, terminal | stay | stay |
| AI agent with shell and MCP tools | typed operations of fo and dat through MCP, access limited to the project | every object describes its operations. MCP is a view of them |

Three rules keep this understandable:

- Familiar words in front: folder, file, project, run, copy. *Value* and *link* are terms for developers.
- Every view can be left again: data can be exported as ordinary files at any time.
- A program that reads complete files and writes its own outputs runs unchanged. If it changes a file in place, it works on a
  private copy that becomes a value when it is closed. Exceptions: a file that cannot be fetched is a read error, files not
  declared are missing, and a file through which running programs talk to each other must be declared as a stream.

Several machines writing to the same open file are not supported by the views. This stays a task
for cluster file systems and MPI-IO inside a task.

## 10. Division of work

One question decides where a function belongs: **must it hold even against a faulty or hostile program?** What decides,
copies, computes or displays can be a program. What nobody may bypass, and what must own memory or
devices, belongs to the operating system.

| Function | On Linux without changes to the system | Only an own kernel gives |
|---|---|---|
| store, names, copies, parity | yes, on the existing file system | the same memory for program, store and GPU without copying |
| choice of place, cost, queue of tasks | yes | nothing |
| build, test, run, query, index | yes | nothing |
| encryption of the store | yes, while the machine is trusted | keys that programs with full rights cannot read |
| confined programs | yes, for programs started by the tools | for every program without exception |
| budgets | mostly, with control groups | GPU memory and time, passing on parts of a budget |
| branch for an agent | files yes, running programs partly | everything at once within milliseconds |
| quiet cores | nearly, with settings by the administrator | guaranteed |
| audit from the first byte | no | yes |

Nearly everything of daily use is therefore possible on Linux and is built there. The products are few:

| Product | For |
|---|---|
| [fo](https://github.com/lazy-fortran/fo) | code: building and testing |
| dat | everything else that is run or kept: runs, data, places, rights |
| [Forty](https://github.com/lazy-fortran/forty) and [FortShell](https://github.com/lazy-fortran/fortshell) | talking to both and seeing results. All of it also works in a terminal and through MCP |
| [FortOS](https://github.com/lazy-fortran/fortos/blob/main/DESIGN.md) | the same as a complete system |

Below them lies [fx](https://github.com/lazy-fortran/fx), a library with this model and one resident process per user and
machine. It holds the store, the queue and the budgets, so that fo and dat do not compete. It is not a product with
commands of its own.

FortOS thus consists of a kernel and a base above it, and the base also runs on Linux:

```text
fo        dat        Forty, FortShell, other programs
-----------------------------------------------------
base: tasks, places, budgets                     fx
      store, names, tables                       now in fx, later its own library
-----------------------------------------------------
system module for Linux     system module for FortOS
Linux                       FortOS kernel
```

The system module, the [system interface](https://github.com/lazy-fortran/fortstd/blob/main/SYSTEM.md) of fortstd, is the only part that differs: files or disk blocks, starting and confining a program, memory, network, clock.
It has two implementations with the same tests. fo and dat do not know on which one they run, and are programs on the
base, not parts of the operating system. Base and kernel stay in separate repositories, because the base has users without
the kernel. The store with its tables is a program on both systems and never part of a kernel
([design](https://github.com/lazy-fortran/fortos/blob/main/design/STORE.md)). The interface between them has a version.

FortOS appears in three forms:

1. **Its base on Linux.** This is the part that everybody can use at once.
2. **As a virtual machine under Linux.** dat starts a run in it when a program is not trusted. The kernel is small, and the
   rest of the machine stays as it is. This is the first practical use of the kernel.
3. **On the machine itself**, with Linux as a guest for whatever is missing.

The kernel also runs as an ordinary Linux process. This serves its development and is not offered to users,
because it protects nothing that Linux does not protect already.

State: fx has values, tasks and results and is used by fo and dat, by fo also with a shared store in the network. fo has a resident process of its own, which
[moves to fx](https://github.com/lazy-fortran/fx/issues/113). Names, places, links and cost are open. The kernel of FortOS is a shell.

## 11. Origin and limits

- [Waldo and others (1994)](https://dl.acm.org/doi/pdf/10.5555/974938) argued against treating remote objects like
  local ones. Latency can perhaps be hidden, they say, the failure of one part cannot. Here
  values can lie anywhere, and failure is visible at names and services, where it matters.
- [Legion](https://theory.stanford.edu/~aiken/publications/papers/sc12.pdf) separates the meaning of a program from the
  placement of data and tasks. A bad placement is slow and not wrong. Law 5 extends this to storage,
  clusters and people.
- The combination is not proved by use. It is tested in this order: copying between two places with
  a broken link, loss of a place, choice between two machines, a GPU as a place, the cloud. After each step the estimated
  times are compared with measured ones.
- A task whose inputs cannot be declared, such as a program that uses an external network, is a service. It gets
  neither repetition nor stored results.
