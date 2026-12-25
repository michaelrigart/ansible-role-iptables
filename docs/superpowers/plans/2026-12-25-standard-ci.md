# Standard CI for the iptables role

> **For agentic workers:** the line's own session does these tasks in order (superpowers:executing-plans);
> they are small and build on each other. Steps use checkboxes for tracking.

**Goal:** the iptables role runs the standard CI, keeps every check it has today, and is ready to publish
from a tag.

**Architecture:** `ci.yml` calls only `tests/lint.sh` and `tests/run.sh <image>`. `run.sh` starts the
container on the host with the right to change its firewall, and `cases.sh` runs the playbooks inside it.

**Tech stack:** GitHub Actions, bash, Docker, ansible 14.7.0 (ansible-core 2.21.7, `community.general`
13.5.2), ansible-lint 26.11.1.

**Spec:** [One standard CI and Galaxy release for the 26 roles][spec] in
`michaelrigart/ansible-role-aliases`, signed at `609a894`; this is iptables in step 6

**Status:** Implemented by the pull request from `feat/standard-ci`; Task 4 runs on that pull request

[spec]: https://github.com/michaelrigart/ansible-role-aliases/blob/609a894b6ab9e0be755699931f11b58093425dab/docs/superpowers/specs/2026-12-25-standard-ci-design.md

## What is special here

- The test steps live in the workflow today. The container option `--cap-add NET_ADMIN` moves to
  `tests/run.sh` and the three playbook runs to `tests/cases.sh`.
- The role uses `community.general.ufw`, so `tests/requirements.txt` also pins `ansible==14.7.0`.
- `tests/expected.yml` and `tests/refused.yml` are task files. They move to `tests/tasks/`, because
  `tests/lint.sh` treats every YAML file directly in `tests/` as a playbook.
- `meta/main.yml` already has `namespace: michaelrigart`.
- The shared `.ansible-lint` sets the profile `production`, which leaves out five rules that run today:
  `args`, `complexity`, `event-query`, `loop-var-prefix` and `run-once`. The shared file cannot differ
  here, so `tests/run.sh` also runs today's lint command, which has no profile.

## Global constraints

- `.github/workflows/ci.yml`, `tests/lint.sh` and `.ansible-lint` equal those on `feat/standard-ci` of
  aliases, or on its `main` once that is merged, byte for byte and with the same file mode.
- Pins, exactly: `ansible==14.7.0`, `ansible-core==2.21.7`, `ansible-lint==26.11.1`,
  `cryptography==50.0.2`. No other dependency.
- `tasks` does not change. A fault in the role itself is parked with its cause, not fixed here.
- The playbooks change the firewall of the host they run on, so they run only through `tests/run.sh`.
- By Michael's decision of 2026-12-25, the container tests run on GitHub and not on his machine. Local
  checks need no container: lint, shell syntax, metadata, and `cases.sh` with stand-ins.
- No comments beyond the version behind each pinned action. Nothing here pushes a tag.

## Review focus

1. A check that fails inside the container: `run.sh` exits non-zero on the host (Task 2).
2. The second run changes something although it succeeds: `cases.sh` fails (Task 2).
3. A deprecation warning in any of the three playbook runs, while they succeed: `cases.sh` fails (Task 2).
4. The moved task files still find the role and `broken-policy/` (Tasks 1 and 2).

## Task 1: The lint contract

**Depends on:** nothing

**Files:** create `tests/lint.sh`, `.ansible-lint`, `tests/requirements.txt`; move `tests/expected.yml` and
`tests/refused.yml` to `tests/tasks/`; modify `tests/test.yml`, `tests/refusals.yml`

**Interfaces:** produces `tests/lint.sh`, without arguments, exit 0 only when every playbook in `tests/`
parses, `ansible-lint` passes and neither prints a deprecation warning.

- [x] **Step 1:** Copy `tests/lint.sh` and `.ansible-lint` and write `tests/requirements.txt`. With the task
  files still in `tests/`, `tests/lint.sh` fails on them.
- [x] **Step 2:** Move both files with `git mv`, unchanged, and include them as `tasks/expected.yml` and
  `tasks/refused.yml`.
- [x] **Step 3:** `tests/lint.sh` exits 0 with `Profile 'production' was required, and it passed`. Today's
  command, `ansible-lint --strict` without a configuration file, passes too.
- [x] **Step 4:** Commit: `Lint every test playbook with the shared settings`

## Task 2: One entry point for the tests

**Depends on:** Task 1 (`tests/requirements.txt` and the moved files)

**Files:** create `tests/run.sh`, `tests/cases.sh`

**Interfaces:** produces `tests/run.sh <image>`, run on the host, exit 0 only when every check passes in a
fresh container of that image. Without an image it prints `usage: tests/run.sh <image>` and fails.

- [x] **Step 1:** Write `tests/run.sh`: first `ansible-lint --strict --offline --config-file /dev/null`, then
  `docker run --rm --cap-add NET_ADMIN`, the role mounted read-only at `/role`, running
  `/role/tests/cases.sh`. With a wrong value for a module argument in `tasks/main.yml`, `tests/lint.sh`
  passes and `run.sh` fails before it starts the container.
- [x] **Step 2:** Write `tests/cases.sh`. It installs `ansible` in a virtual environment, constrained by
  `tests/requirements.txt`, and then, with `-i tests/inventory -c local`:
  - runs `tests/refusals.yml` first, while `ufw` is not installed yet;
  - runs `tests/test.yml`;
  - runs `tests/test.yml` again and requires `changed=0 .*failed=0`;
  - fails when any of the three printed `[DEPRECATION WARNING]`, and prints `PASS` at the end.
- [x] **Step 3:** Run `cases.sh` without a container: the installation lines removed, and a stand-in for
  `ansible-playbook` that checks its arguments. It ends with `PASS`, and with the matching `FAIL` line and
  exit 1 when any of the three runs fails, when the second `test.yml` run reports a change, and when any
  of the three prints `[DEPRECATION WARNING]`.
- [x] **Step 4:** Run `run.sh` without an argument: usage, non-zero.
- [x] **Step 5:** Commit: `Start the role's tests from the host`

## Task 3: The workflow and the README

**Depends on:** Tasks 1 and 2 (the workflow calls both scripts)

**Files:** replace `.github/workflows/ci.yml`; modify `README.md`

- [x] **Step 1:** Copy `ci.yml`. The three copied files have the same git object id and mode as in aliases.
- [x] **Step 2:** Use `michaelrigart.iptables` in the README's example. `MichaelRigart.` appears nowhere in
  `README.md`, `meta` or `tests`.
- [x] **Step 3:** Galaxy's importer 0.4.45, in scratch, loads the role: name `iptables`, namespace
  `michaelrigart`, no error.
- [x] **Step 4:** `tests/lint.sh` passes with the new workflow.
- [x] **Step 5:** Commit, one each: `Run the standard CI and publish from a version tag` and
  `Use the michaelrigart namespace in the example`
- [x] **Step 6:** Right before the pre-merge review, compare the three files with aliases again. If they
  changed there, copy them, repeat Step 4 and commit them.

## Task 4: On GitHub

**Depends on:** Tasks 1 to 3, the final review and Codex's approval

- [ ] **Step 1:** Push the branch and open the PR on hold until aliases `v1.0.0` is published, with the table
  below and a link to the spec. `lint`, both `role` jobs and `ci` are green; `publish` is skipped. This is
  the test of the role on both systems.
- [ ] **Step 2:** Push one commit with a wrong rule in `tests/tasks/expected.yml`. Both `role` jobs and `ci`
  must turn red, with `FAIL: the role did not give the expected firewall`. Then put the branch back on the
  reviewed head with `--force-with-lease`, and wait for green.

## Old and new

| Today | Where it runs now |
|---|---|
| Syntax check of `refusals.yml` and `test.yml` | `tests/lint.sh`, every playbook in `tests/` |
| `ansible-lint --strict`, without a profile | `tests/run.sh`; `tests/lint.sh` adds the profile `production` |
| No deprecation warning in the syntax check | `tests/lint.sh`, and in `ansible-lint` too |
| Containers of `ubuntu:24.04` and `debian:13` with `NET_ADMIN` | the same, started by `tests/run.sh` |
| Refuse bad input: `tests/refusals.yml` | `tests/cases.sh` |
| Apply the role: `tests/test.yml` | `tests/cases.sh` |
| Apply it again: `changed=0`, `failed=0` | `tests/cases.sh` |
| No deprecation warning in these three runs | `tests/cases.sh` |
| `ansible` 14.2.0 | `ansible` 14.7.0 with `ansible-core` 2.21.7, from `tests/requirements.txt` |
| On pull requests and pushes to `main` | the same, and on version tags |
