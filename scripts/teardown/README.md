# scripts/teardown

Two teardown engines: one for Compose stacks, one for native
installs. Both print a full plan before touching anything,
require a typed confirmation for a real run, and log every
action under `/var/log/`. Read the target script's header
before a real run; the headers carry the full safety notes.

## stack_teardown-v1.0.sh

Generic teardown for every docker-compose stack in
`containers/` (and any other directory holding a compose
file). Services, named volumes, and bind mounts are read from
the stack's own rendered `docker compose config`, never from
a hand-maintained list, so the plan always matches what is
actually defined.

```bash
sudo ./stack_teardown-v1.0.sh <stack-name-or-dir> [--dry-run] [--purge] [--wipe-host-data]
```

- Default: `docker compose down` (containers and the project
  network). Named volumes survive.
- `--purge`: also removes the project's named volumes and
  the images it built locally. There is no undo.
- Host bind-mount paths are data on the host: the plan lists
  them as PRESERVED and a default run never deletes them.
  `--wipe-host-data` adds a separately confirmed final step
  (type `wipe`) that removes them after the teardown verifies
  clean.
- `--dry-run` prints the full plan and changes nothing. A
  real run requires typing the stack's name to confirm.
- The stack argument is a directory holding a compose file,
  or a name resolved against `$STACKS_ROOT` (default: the
  repo's `containers/` directory, relative to this script).
- Logs to `/var/log/stack-teardown-<stack>.log`. Exit codes:
  0 clean (including nothing-to-do), 1 aborted or a removal
  failed verification, 2 usage or environment error.

## native_stack_teardown-v1.0.sh

Manifest-driven teardown for natively installed stacks
(systemd units, files, service accounts). Everything
stack-specific lives in a small manifest file under
`manifests/`: the unit names, the paths to remove, the data
paths to preserve, the service account, and the redeploy
hint. Adding a stack means writing a manifest, not a new
script. (The two LLM stacks predate this engine and keep
their own dedicated scripts under `scripts/llm/`.)

```bash
sudo ./native_stack_teardown-v1.0.sh <manifest> [--dry-run] [--purge] [--wipe-data]
```

- `--dry-run` prints the complete plan with every path
  labeled REMOVE or PRESERVED, and changes nothing. A real
  run asks for the stack's confirmation word (shown in the
  plan) before anything is touched.
- PRESERVED paths hold the stack's data (repositories,
  models, databases) and survive a default run. `--purge`
  removes them, plus the service account. There is no undo.
- `--wipe-data` makes data removal a separate final step
  instead: after the teardown verifies clean, the script
  lists the data paths and accounts again and asks for
  `wipe` before deleting them.
- The manifest argument is a name from `manifests/` or a
  path to a manifest file. Shipped manifests:
  `manifests/gitea.manifest` and `manifests/nanopi_llm.manifest`.
- Logs to `/var/log/native-stack-teardown-<stack>.log`.
  Exit codes: 0 clean (including nothing-to-do), 1 aborted
  or verification found leftovers, 2 usage/environment
  error.
