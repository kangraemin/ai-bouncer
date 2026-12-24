# ai-bouncer

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**English** | [한국어](README.ko.md)

ai-bouncer keeps [Claude Code](https://docs.anthropic.com/en/docs/claude-code), Anthropic's AI coding tool, from calling a coding task finished before it has gone through every step you set, such as plan, implement, verify and commit.

You define the steps in a YAML file in your repo. When Claude tries to end its turn, a hook (a script Claude Code runs automatically at that moment) checks the current step. If the check fails, Claude gets the output and keeps working. If it passes, Claude gets the instructions for the next step.

## Example

```yaml
workflows:
  simple:
    label: Implement, then test
    stages: [implement, verify]

stages:
  implement:
    prompt: Implement what was asked.
  verify:
    items:
      test:
        prompt: "Run the tests with `bouncer record test npm test`."
        run: bouncer passed test
```

- `prompt` is what Claude is told to do in that step.
- `run` is what must exit 0 before the step counts as done.

Here Claude runs the tests itself, and the hook only checks that the recorded result is recent and passed. The default diff-review check stays available next to `test`, because items are merged by name. This is a translated version of [`examples/01-minimal.yaml`](examples/01-minimal.yaml). There are four more examples for [Next.js](examples/02-web-nextjs.yaml), [React Native](examples/03-app-react-native.yaml), [Python](examples/04-backend-python.yaml) and [monorepos](examples/05-monorepo.yaml).

## Install

You need `git`, `jq` and `python3`, and `~/.local/bin` must be in your `PATH`.

```bash
curl -fsSL https://raw.githubusercontent.com/kangraemin/ai-bouncer/main/get.sh | bash
```

Run it inside a repo to turn ai-bouncer on there too. It asks you to choose one of three, in the terminal or, if it can't ask there, in your next Claude Code session:

1. Set it up in conversation. Claude looks for the repo's test, lint and build commands and asks how you want to work.
2. Use the defaults.
3. Leave this repo off.

Then open a new Claude Code session and ask for a change as usual. Claude starts the task with the `/dev-bounce` skill and asks which mode and which checks you want.

```bash
# update the engine and every repo that uses it (your settings are kept)
curl -fsSL https://raw.githubusercontent.com/kangraemin/ai-bouncer/main/get.sh | bash -s update

# turn it off in this repo (workflow.yaml stays)
curl -fsSL https://raw.githubusercontent.com/kangraemin/ai-bouncer/main/get.sh | bash -s uninstall

# remove the global engine, hooks, skill and the bouncer command
curl -fsSL https://raw.githubusercontent.com/kangraemin/ai-bouncer/main/get.sh | bash -s uninstall --global
```

## How it works

```mermaid
flowchart TD
  A["/dev-bounce: pick mode and checks"] --> B["Claude works on the current step"]
  B --> C["Claude tries to stop"]
  C --> D{"Do the step's run commands pass?"}
  D -- no --> E["Blocked, with the last lines of output"] --> B
  D -- "yes, steps left" --> F["Blocked, with the next step's instructions"] --> B
  D -- "yes, last step" --> G["Task closed, Claude may stop"]
```

The engine is installed once in `~/.claude/ai-bouncer` and registered as four Claude Code hooks. In a repo without a `workflow.yaml` the hooks enforce nothing.

## Interesting parts

**An old test result does not count.** `bouncer record test npm test` runs the command and saves its output and exit code. `bouncer passed test` then fails if the result is missing, did not exit 0, was made before this task started, or is older than any file changed since. So "the tests passed earlier" is not enough after another edit. The code is in [`engine/bouncer.sh`](engine/bouncer.sh).

**Checks run outside the hook.** Hooks have a time limit, and a hook cannot judge which end-to-end tests a change affects. So Claude runs the checks during the step, and the hook only reads the result. The commands under `run` share a budget of 1,700 seconds.

**It knows when to let go.** A hook that always blocks can trap the model in a loop. If Claude is stopped twice for the same reason and used no tool in between, the hook lets it stop. After 10 blocks in a row it tells Claude to ask you what to do. See [`hooks/stop.sh`](hooks/stop.sh).

**Claude can't edit its own gate with the file tools.** During a task, edits to the task state, the workflow config and `.claude/settings.json` are refused. The check follows symlinks and ignores letter case, because macOS opens `.AI-BOUNCER/` and `.ai-bouncer/` as the same folder. If the config or state can't be read, the hook blocks instead of letting everything through. See [`engine/lib/guard.py`](engine/lib/guard.py) and [`hooks/pre-tool.sh`](hooks/pre-tool.sh).

**Upcoming steps stay hidden.** When a task starts, Claude sees only the first step, so it doesn't begin later work early.

**A task survives a resumed or compacted session.** When Claude Code restarts a session or shortens a long conversation, the [session-start hook](hooks/session-start.sh) gives Claude the current step's instructions again.

**Typos in the config are errors.** `bouncer check` rejects unknown and duplicate keys instead of ignoring them. The compiler has its own small YAML parser for machines without PyYAML. See [`engine/compile.py`](engine/compile.py).

## Configuration

Settings live in `.claude/ai-bouncer/workflow.yaml`, which you commit. They are layered over [the defaults](config/default.yaml): `workflows` replaces the default list of modes, and `stages` overrides by name.

| Default mode | Steps |
|---|---|
| `plan` | plan → implement → verify → finalize |
| `simple` | implement → verify → finalize |

By default, `verify` offers two checks to choose from (run the tests, review the diff), and `finalize` tells Claude to commit and push.

`choosable` decides who picks. At the top level of the file it covers the mode (`ask` or `auto`, default `ask`). Inside a step it covers that step's checks:

| Value | Meaning |
|---|---|
| `ask` | Claude asks you |
| `auto` | Claude picks |
| `all` | Every item is included (default for a step) |

A step with nothing picked is skipped. The full format is in [docs/SCHEMA.md](docs/SCHEMA.md) (Korean).

| Variable | Default | Meaning |
|---|---|---|
| `BOUNCER_MAX_CONTINUE` | 10 | Blocks in a row before handing over to you |
| `BOUNCER_RUN_BUDGET` | 1700 | Total seconds for a step's `run` commands |

## Commands

| Command | Purpose |
|---|---|
| `bouncer scan` | Current task, modes and choices |
| `bouncer start <mode> <slug> [--pick stage=id,…]` | Start a task |
| `bouncer cancel` | Cancel the task |
| `bouncer check` | Validate `workflow.yaml` |
| `bouncer record <name> <command>` | Run a check and save the result |
| `bouncer passed <name>` | Fail unless that result is recent and passed |
| `bouncer init [--defaults\|--decline]` | Turn a repo on, write the defaults, or decline |
| `bouncer setup` | Guide for setting up the repo in conversation |

## Limits

- **The default checks are only instructions.** The defaults can't know your test command, so `verify` has no `run` until you add one.
- **Shell commands are not inspected.** A model that deliberately writes state or result files from the shell is not stopped. This guards against skipped steps and stale results, not against sabotage.
- **It starts with `/dev-bounce`.** Nothing is enforced until a task has been started.
- **It needs `jq` at run time.** Without it the hooks exit without doing anything.
- **Messages, default prompts and docs are in Korean.**

## Layout

```
engine/     bouncer CLI, YAML compiler, setup, path guard
hooks/      session-start, pre-tool, stop, session-end
config/     default workflow and prompts
skills/     the /dev-bounce skill
examples/   sample workflow.yaml files
tests/      shell tests
```

Run the tests with `bash tests/run-all.sh`. They use a temporary home folder.

## License

[MIT](LICENSE)
