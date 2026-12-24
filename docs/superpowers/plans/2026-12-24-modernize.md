# Modernize the iptables role: implementation plan

**Status:** Completed. Do not run this plan again. The reviews before the merge added a check for
empty values, set the policy before enabling, moved the expected result to `tests/expected.yml`, and
kept `with_items` instead of `loop`, which would have refused input that works today. They also made
an undefined variable stop the role, and both lists are read once. The spec's Design and `Decisions
made without you` hold the final version.

> **For agentic workers:** the tasks are small and build on each other, so the line's own session does
> them in order, one commit each (superpowers:executing-plans, with the `plan-run` rules).

**Goal:** the role is correct on Ubuntu 24.04 and Debian 13 with ansible-core 2.21, lints cleanly and
is tested on every PR.

**Architecture:** one task file checks its input, installs `ufw`, applies the rules and then enables
the firewall. Two test plays run it for real; the workflow runs them in containers of both systems.

**Tech stack:** ansible 14.2.0 (`community.general` 13.2.0), ansible-lint 26.11.1, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-24-modernize-design.md`

## Global constraints

- Only this repository, on `feat/modernize`. No dependency beyond the spec's mandate.
- Fully qualified module names, `true`/`false`, `ansible_facts['…']`, `loop`; every task named.
- `ansible-lint --strict` passes with no configuration file, skip list or `noqa`.
- No playbook output contains `[DEPRECATION WARNING]`.
- The test plays change the firewall of the host they run on: run them only in a throwaway container
  started with `--cap-add NET_ADMIN`, never on this machine.

## Review focus

1. Neither variable is set: the role runs, and rules already on the host stay. Second play of
   `tests/test.yml`.
2. A port range as a string with `insert`: applied first in the list. Rule in `tests/test.yml`.
3. `delete: true` for a rule that is not there: no error and no change. Rule in `tests/test.yml`.
4. `logging` in a rule without `proto`: applied, where it always failed before. Rule in
   `tests/test.yml`.
5. An empty string where a port belongs: refused, not "every port". Case in `tests/refusals.yml`.

## Files

| File | Change |
|---|---|
| `tasks/main.yml` | Rewritten: the seven steps of the spec |
| `tasks/debian.yml`, `tasks/redhat.yml`, `templates/iptables.j2`, `handlers/main.yml` | Deleted |
| `meta/main.yml` | Current schema, Ubuntu `noble` and Debian `trixie` |
| `tests/test.yml` | Rewritten: applies the role and compares the result |
| `tests/refusals.yml`, `tests/refused.yml` | New: what the role refuses; the second runs one case |
| `.github/workflows/ci.yml` | New |
| `README.md` | Usage, rule keys, behaviour changes |

`tests/inventory` stays as it is.

---

### Task 1: The role and its tests

**Depends on:** nothing

**Files:** every file above except the workflow and the README.

**Produces:** the task names below, which `tests/refusals.yml` compares, and the two plays
`tests/refusals.yml` and `tests/test.yml`, which the workflow runs with
`-i tests/inventory -c local`.

- [x] **Step 1: Write `tests/test.yml`.** Both plays run on `all` with `become: true` and use the
  role as `'{{ playbook_dir | dirname }}'`.
  - First play: `pre_tasks` installs `openssh-server` and `ufw` and, while the firewall is off, runs
    `ufw default allow incoming`, so that the role has a policy to correct; the second run skips
    this. Then the role with `firewall_allowed_services: [OpenSSH]` and these
    `firewall_allowed_ports`:

    ```yaml
    - {port: 80, proto: tcp}
    - {port: 53, logging: medium}
    - {to_port: 8080, proto: tcp, from_ip: 10.0.0.0/8, log: true}
    - {port: 25, proto: tcp, rule: deny, direction: out}
    - {name: OpenSSH, from_ip: 10.0.0.0/8, rule: limit}
    - {port: '8000:8010', proto: udp, insert: 1}
    - {port: 8443, proto: tcp, delete: true}
    ```

  - Second play: the role without variables, then `post_tasks` that assert:
    - `ufw show added`, without its heading line, equals:

      ```
      ufw allow 8000:8010/udp
      ufw allow OpenSSH
      ufw allow 80/tcp
      ufw allow 53
      ufw allow log from 10.0.0.0/8 to any port 8080 proto tcp
      ufw deny out 25/tcp
      ufw limit from 10.0.0.0/8 to any app OpenSSH
      ```

    - `ufw status verbose` has the lines `Status: active`, `Logging: on (medium)` and
      `Default: deny (incoming), allow (outgoing), deny (routed)`.

- [x] **Step 2: Write `tests/refusals.yml` and `tests/refused.yml`.** `refusals.yml` loops over the
  cases and includes `refused.yml` for each:

  | Input | Refused by the task |
  |---|---|
  | `os_family: RedHat` | Check that the system is supported |
  | services `['']` | Check that every service has a name |
  | rule `{proto: tcp}` | Check that every rule has either a port or a service |
  | rule `{port: 22, name: OpenSSH}` | Check that every rule has either a port or a service |
  | rule `{port: '', proto: tcp}` | Check that every rule has either a port or a service |
  | services `[Missing]` | Allow services before enabling firewall |
  | rule `{name: Missing}` | Set rules before enabling firewall |

  `refused.yml` includes the role in a block that ends in a `fail` task and compares
  `ansible_failed_task.name` with the expected task in its `rescue`. It then asserts that
  `/usr/sbin/ufw` exists only after the last two cases, so the first five are refused before the
  installation. Once `ufw` is there, `ufw status` must succeed and say `Status: inactive`. After the
  loop, `refusals.yml` asserts that `ufw show added` lists `(None)`. The play needs a clean host.

- [x] **Step 3: See both fail on the old role.** Run both plays in a clean `debian:13` container.
  Expected: both stop on the removed `include`.

- [x] **Step 4: Rewrite `tasks/main.yml`** with these tasks, in this order, and delete the four files:
  1. `Check that the system is supported`: `ansible_facts['os_family'] == 'Debian'`.
  2. `Check that every service has a name`: each item `is truthy`.
  3. `Check that every rule has either a port or a service`: exactly one of
     `item.port | default(item.to_port) | default('')` and `item.name | default('')` is truthy.
  4. `Ensure ufw is installed`: `state: present`, cache valid for 3600 seconds, as today.
  5. `Allow services before enabling firewall`: `rule: allow` with `name`.
  6. `Set rules before enabling firewall`: every key passed today. `proto` gets `default(omit)`, and
     `to_port` replaces `port`: `item.port | default(item.to_port) | default(omit)`.
  7. `Enable ufw and block everything else`: unchanged.

  Both loops use `default([])`. The two list checks and the system check have a `fail_msg` that says
  what to correct.

- [x] **Step 5: Update `meta/main.yml`** as the spec's Metadata paragraph says, with a description
  that names `ufw`, Debian and Ubuntu. Author, company, licence and tags stay.

- [x] **Step 6: See them pass.** In clean `ubuntu:24.04` and `debian:13` containers, with
  ansible 14.2.0 in a virtual environment: `tests/refusals.yml` once, `tests/test.yml` twice.
  Expected: `failed=0` each time, and `changed=0` in the last run.

- [x] **Step 7: Revert check.** In a throwaway copy, each change must make a play fail: drop task 1,
  2, 3, 4 or 5; move task 4 before task 1; move task 7 before task 5; move task 7 between 5 and 6;
  drop `insert` from task 6; drop `policy` from task 7.

- [x] **Step 8: Lint and check the syntax.** `ansible-lint --strict` reports 0 failures and 0
  warnings; `ansible-playbook -i tests/inventory --syntax-check tests/refusals.yml tests/test.yml`
  prints no warning.

- [x] **Step 9: Commit:** `Support current Ansible, Ubuntu and Debian`

### Task 2: The workflow

**Depends on:** Task 1 (runs its two plays)

**Files:** create `.github/workflows/ci.yml`

- [x] **Step 1: Write the workflow** `CI`: on `pull_request` and on `push` to `master`;
  `permissions: contents: read`; `bash` as the default shell, so that a failing playbook in a pipe
  fails its step. Both jobs run on `ubuntu-24.04`. Actions are pinned by commit:
  `actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1` (v7.0.1) and
  `actions/setup-python@6d4fd22b20465ccc0f7354476588e8df7c9ca0e0` (v7.1.0).
  - `lint`: Python 3.13, `pip install ansible==14.2.0 ansible-lint==26.11.1`, the syntax check of
    both plays, `ansible-lint --strict`.
  - `role`: matrix over `ubuntu:24.04` and `debian:13` with `fail-fast: false`, as the job container
    with `--cap-add NET_ADMIN`; ansible 14.2.0 in a virtual environment; then
    `tests/refusals.yml` once and `tests/test.yml` twice. The second run must match
    `changed=0 .*failed=0`.
  - Each step that runs a playbook keeps its output in a file and fails if that holds
    `[DEPRECATION WARNING]`.

- [x] **Step 2: Run the `role` job's own steps,** read from the workflow file, in clean containers of
  both images. Expected: every step exits 0.

- [x] **Step 3: Check the two guards.** With `[DEPRECATION WARNING]` in a log, and with a second run
  that reports `changed=1`, the step's script exits with an error.

- [x] **Step 4: Lint again and commit:** `Test the role on every pull request`

### Task 3: The README

**Depends on:** Task 1 (describes its behaviour)

**Files:** modify `README.md`

- [x] **Step 1: Rewrite the usage part.** Keep the title, licence and author. Cover, briefly:
  - Requirements: Ubuntu 24.04 or Debian 13, ansible-core 2.21, and `community.general`, which the
    `ansible` package includes and `ansible-galaxy collection install community.general` adds to a
    plain ansible-core.
  - The lockout warning, next to the examples that allow SSH by port and by service.
  - `firewall_allowed_services`: a list of `ufw` application profiles; the profile must be on the
    host.
  - `firewall_allowed_ports`: either `port` (or `to_port`) or `name`; without `proto` a rule covers
    TCP and UDP; `rule` defaults to `allow`; the other keys, listed, go to the `ufw` module as they
    are. Do not use `state` in a rule: it acts before the remaining rules are in place.
  - Rules that leave the variables stay on the host; remove one with `delete: true`.
  - `Changes in behaviour`: the five rows of the spec's table.

- [x] **Step 2: Check it against the role.** Every key the README lists is in `tasks/main.yml` and
  the reverse; both SSH examples, run as written on a clean container with `openssh-server`, end with
  SSH allowed and the firewall on.

- [x] **Step 3: Commit:** `Describe the current behaviour in the README`

## Finish

- The full suite on the final commit: lint, syntax check and the `role` steps on both images.
- The final whole-branch review, then a commit that sets the spec to `Implemented` and marks this plan
  as completed, then the independent pre-merge review, then the PR.
- On the PR's head, `gh pr checks` must show `lint` and both `role` jobs green. A failure is fixed on
  this branch and reviewed again before the PR is reported as ready. If `ufw` does not start there, or
  Actions is switched off, the spec's decisions 1 and 2 apply.
