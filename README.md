# dat

dat records where a computed result came from, repeats it, and controls who
and what may read it. It runs on Linux next to git, Slurm and the file systems
already in use.

## Status

| Command | State |
|---|---|
| `dat commit`, `dat push`, `dat list`, `dat pull` | available, described below |
| `dat run`, `dat repeat`, `dat trace`, `dat watch` and access policies | planned |

[VISION.md](VISION.md) shows the destination, [MODEL.md](MODEL.md) the common model for data and computing, [DESIGN.md](DESIGN.md) what is built first,
[ROADMAP.md](ROADMAP.md) the order.

## Install

dat is written in Fortran and runs on Linux. It needs gfortran, a C compiler for its
libraries, [fpm](https://fpm.fortran-lang.org/) and [rclone](https://rclone.org/).

```sh
git clone https://github.com/lazy-fortran/dat
cd dat
fpm install --profile release       # ~/.local/bin/dat, a directory that must be in PATH
```

## Use

```sh
export DAT_DATA=/data/project       # long-term storage, shared by all runs
dat pull inputs                     # copy DAT_DATA/inputs to this directory
dat commit -m "Scan of the coil current"
./my_program
dat push                            # Stored run 20261224-180000-0f9a1c with 12 files
```

Later, in any directory:

```sh
dat list                            # 20261224-180000-0f9a1c  Scan of the coil current
dat pull 20261224-180000-0f9a1c     # restore it as a new directory of that name
```

- `dat commit -m <message>` describes the run in `metadata.json`: title, status `running`
  and start time. The first line of the message is the title, further lines are the text
  `message`. Programs may add their own fields to `metadata.json`. Those below
  `metadata.extra_fields` also go to the notebook eLabFTW.
- `dat push` stores all files of the current directory as one run and sets its status to
  `finished`. If any file cannot be stored, it reports an error and the run stays
  `running`. Pushing again stores a new run only if a file has changed. Without
  `dat commit`, a new directory gives a run named `Untitled`, a later push keeps the
  previous title.
- `dat pull <run>` restores a run completely and checks every file. It never writes into
  an existing directory.
- `dat pull <path>` copies the directory `DAT_DATA/<path>` into the current directory. A
  file that is already there with different content is an error and stays unchanged.

Every run is kept, also if several runs write files of the same name. A new `dat commit`
after `dat push` starts the next run in the same directory.

## Stored files

dat stores files under the hash of their content, so equal files take space only once.
They are therefore not readable under their names in `DAT_DATA`: use `dat pull <run>`.

- A link to a file is stored as the file itself. A link to a directory is an error.
- Directories named `.dat` are not stored.
- Of the permissions, only "executable" is kept. File times are not kept.
- An rclone remote needs free space for one run in `~/.cache/dat` (or
  `$XDG_CACHE_HOME/dat`) during a transfer. Copies of the run records stay there.
- For a group, make `DAT_DATA` writable for the group with `chmod g+ws` and set
  `umask 002`. Read permission is enough for `dat list` and `dat pull`.

## Configuration

| Variable | Meaning |
|---|---|
| `DAT_DATA` | long-term storage, an existing directory or an rclone remote such as `nextcloud:data`. Default `/proj/plasma` |
| `ELAB_URL`, `ELAB_KEY` | optional: address and key of an [eLabFTW](https://www.elabftw.net/) laboratory notebook. If both are set, each run gets an experiment there. Needs curl |

## Related projects

[fo](https://github.com/lazy-fortran/fo) builds and tests Fortran code. dat runs
the finished program and records its inputs and results. Neither needs the other.

MIT license, see [LICENSE](LICENSE).
