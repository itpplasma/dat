# dat

dat records where a computed result came from, repeats it, and controls who
and what may read it. It runs on Linux next to git, Slurm and the file systems
already in use.

## Status

| Command | State |
|---|---|
| `dat pull`, `dat commit`, `dat push` | available, described below |
| `dat run`, `dat repeat`, `dat trace`, `dat watch` and access policies | planned |

[VISION.md](VISION.md) shows the destination, [DESIGN.md](DESIGN.md) what is built first,
[ROADMAP.md](ROADMAP.md) the order.

**`dat push` can skip results.** It copies every run into the same `DAT_DATA`
directory and never overwrites. If a file name already exists there, the new
file is not stored, although dat reports the run as finished. `dat pull` skips
existing files in the same way. Until step 1 of the roadmap is done, use a new
`DAT_DATA` directory and a new working directory per run, and push once.

## Install

Requires Python 3 and [rclone](https://rclone.org/). The installation also fetches
the eLabFTW client.

```sh
git clone https://github.com/lazy-fortran/dat
pip install ./dat
```

## Use

```sh
export DAT_DATA=/data/project/run-042     # long-term storage of this run
dat pull inputs                           # copy DAT_DATA/inputs to this directory
./my_program &                            # start the run
dat commit -m "Scan of the coil current"
wait                                      # until the program has finished
dat push                                  # copy results to DAT_DATA
```

- `dat pull <path>` copies the content of `DAT_DATA/<path>` into the current
  directory.
- `dat commit -m <message>` writes title, status `running` and start time to
  `metadata.json`.
- `dat push` copies the current directory to `DAT_DATA`, then sets the status to
  `finished`.

## Configuration

| Variable | Meaning |
|---|---|
| `DAT_DATA` | long-term storage, a path or an rclone remote such as `nextcloud:data`. Default `/proj/plasma` |
| `ELAB_URL`, `ELAB_KEY` | address and key of an [eLabFTW](https://www.elabftw.net/) laboratory notebook. If both are set, `dat commit` also creates an experiment there |

## Related projects

[fo](https://github.com/lazy-fortran/fo) builds and tests Fortran code. dat runs
the finished program and records its inputs and results. Neither needs the other.

MIT license, see [LICENSE](LICENSE).
