# Modernize the iptables role for ansible-core 2.21

**Status:** Implemented
**Pull request:** from `feat/modernize` into `master`
**Sign-off:** Michael, 2026-12-24: "I follow your recommendations"
**Size:** about 200 lines of non-test code, added plus deleted: `tasks/` (about 90), the workflow
(about 60), `meta/` (about 20), and the removed RedHat template and handler (about 25). One
increment. The estimate comes from a prototype that ran on both systems.

## Summary

The role works again on Ubuntu 24.04 and Debian 13 with ansible 14.2 / ansible-core 2.21, lints
cleanly, and is tested by GitHub Actions on every PR.

- RedHat and Fedora support is removed; other systems get a clear error before anything changes.
- `firewall_allowed_services` works again, and a rule may use `name` or leave out `proto`.
- A rule must name either a port or a service, and an empty one is refused, so a mistake cannot open
  every port.
- CI also runs the role twice in containers of both systems and checks the resulting rules.

Existing playbooks for Debian and Ubuntu keep working. One that still sets
`firewall_allowed_services` will now open those services.

## Mandate

- **Goal.** Bring the role up to date with current Ansible, correct on Ubuntu 24.04 and Debian 13.
- **Done when.**
  1. On clean Ubuntu 24.04 and Debian 13 containers, the inputs under Tests are refused with the
     firewall still off; then `tests/test.yml` applies the role, finds exactly the expected `ufw`
     rules, and a second run reports `changed=0`.
  2. `ansible-playbook --syntax-check` and `ansible-lint --strict` pass, and no Ansible output
     contains `[DEPRECATION WARNING]`.
  3. A GitHub Actions workflow runs 1 and 2 on every PR and is green on this one.
  4. The README describes what the role does and names every change in behaviour.
- **May touch.** This repository only, on `feat/modernize`. Not `master`, Ansible Galaxy or the
  repository's settings.
- **Increments.** One.
- **Dependencies.**
  - The role: the `community.general` collection, already part of the `ansible` package; it holds the
    `ufw` module (https://galaxy.ansible.com/ui/repo/published/community/general/).
  - CI only: `ansible` 14.2.0 (https://pypi.org/project/ansible/), `ansible-lint` 26.11.1
    (https://pypi.org/project/ansible-lint/), `actions/checkout` v7.0.1 and `actions/setup-python`
    v7.1.0 (https://github.com/actions), pinned by commit, and the Docker Hub images `ubuntu:24.04`
    and `debian:13`. A later patch release of the same package is allowed if a pinned one fails.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. `ufw` does not start in GitHub's containers: give the test container more privileges, or start
     it from the runner. Both systems stay tested.
  2. GitHub Actions is switched off for this repository: park the settings step for you, and open
     the PR with the same checks run locally.
  3. A new lint or review finding inside this design: fix it here. One that needs a new feature:
     leave it out and name it in the PR.

## Current state

- `tasks/main.yml` uses `include`, which ansible-core has removed, so nothing parses.
- `apt` no longer accepts `state: installed`, so the first Debian task fails too.
- With those two repaired and the `ufw` module's new name, port rules work on both systems and are
  idempotent.
- `firewall_allowed_services` is in the README, but its task was removed in 2015. Following that
  example enables the firewall without an SSH rule and locks the user out.
- `port` and `proto` are required in every rule. The `ufw` module refuses `name` or `logging`
  together with `proto`, so rules with either always fail.
- The `ufw` module leaves out any empty value, which widens the rule. Tried on Debian 13: an empty
  service name opens every port, an empty `from_ip` opens the port to everyone, and an empty `to_ip`
  opens every port to anyone who sends from the named port.
- The rules are read with `with_items`, which also accepts a list inside the list or a single rule.
  `loop` does not, and `flatten` turns an empty string into an empty list.
- The rules are applied only `when: firewall_allowed_ports is defined`. That is also false when the
  list refers to something undefined: a list that adds `host_ports` to an SSH rule is skipped as a
  whole when `host_ports` is missing, and the firewall goes on without the SSH rule.
- The RedHat code never installs the package that provides the `iptables` service, ignores every
  rule key except `port` and `proto` (a `deny` or a source-limited rule becomes "allow everyone"),
  and leaves IPv6 unfiltered.

## Design

**Tasks.** `tasks/main.yml` holds everything, in this order:

1. Stop unless `ansible_facts['os_family']` is `Debian`.
2. Stop if an item in `firewall_allowed_services` is empty or null.
3. Stop if an item in `firewall_allowed_ports` is not a rule, or has an empty or null value under
   any key: an empty string, list or mapping. `false` is a value, so `delete: false` is accepted.
4. Stop unless every rule has either a port (`port` or `to_port`) or a service (`name`), not both.
   When both are given, `ufw` silently ignores the port.
5. Install `ufw` (`state: present`).
6. Allow each service in `firewall_allowed_services`.
7. Apply each rule in `firewall_allowed_ports`.
8. Set the default policy for incoming traffic to deny.
9. Enable `ufw`.

Steps 1 to 4 run before any change, and the rules and the policy come before the firewall is
enabled, so a failure in steps 1 to 8 does not enable a firewall that lacks its rules or accepts
everything. The one exception exists today and stays: a rule may carry the module's `state` key,
and `state: enabled` or `state: reset` acts at that item. The README advises against it. Both lists
go through `with_items`, as the rules do today, so every form of the rules that works today still
works, and an empty string or null in place of a list is refused instead of counting as "no rules".
An empty list still means no rules.

Both variables stay optional. After step 1 the role reads them once, with the `vars` lookup and
`default=[]`: a variable that is not set is an empty list, and one that refers to something
undefined stops the role. Every later step uses that copy, so a value that changes between two
reads, such as a DNS lookup, cannot pass the checks and then be empty in the rule.

**Rule keys.** All keys the role passes today are still passed. Changes:

- `port` and `proto` become optional. Without `proto`, `ufw` applies the rule to TCP and UDP.
- `port` and `to_port` are one module option. The role passes it once, `port` first, which is what
  wins today; passing both raises a warning.

**Removed files.** `tasks/debian.yml` (merged into `main.yml`), `tasks/redhat.yml`,
`templates/iptables.j2` and `handlers/main.yml` (used only by the RedHat code).

**Metadata.** Platforms Ubuntu `noble` and Debian `trixie`, `galaxy_tags` instead of `categories`,
`min_ansible_version: "2.21"`, the only version tested. `role_name: iptables` and
`namespace: michaelrigart`, the name the README uses: without them `ansible-lint` rejects the
repository's own name in a git checkout.

**Tests.** Both plays find the role through their own location, so they work in any checkout.

- `tests/refusals.yml` runs the role with each of these: an unsupported system; an empty string
  instead of either list; either list from an undefined variable; an empty and a null service; a
  null rule; a rule with neither a port nor a service, and one with both; a rule with an empty
  port, one with an empty list and one with an empty string as `from_ip`, and one with a null
  `to_ip`; a service without a profile; a rule whose `name` has no profile; and a `ufw` that cannot
  set the policy (`tests/broken-policy/ufw`). All but the last three must be refused by an
  assertion, or by the error about the undefined variable, while `ufw` is not installed yet; the
  last three by the `ufw` module. After each one the firewall must be off, and at the end it must
  hold no rules. The last three fail in steps 6, 7 and 8, so this also fails if the role enables
  the firewall before any of them is done.
- `tests/test.yml` installs `openssh-server` for the `OpenSSH` profile and applies the role with
  one rule of each kind, one of them in a list inside the list, one with `delete: false`, and one
  whose address can be read only once; the service can be read only once too. It compares `ufw show
  added` and the default policy with the expected text (`tests/expected.yml`), applies the role
  again without variables, and compares once more. On the first run it turns the firewall off in
  between, so the role without variables has to turn it on again.

**CI.** `.github/workflows/ci.yml` runs on pull requests and on pushes to `master`, with read-only
permissions:

- `lint`: syntax check and `ansible-lint --strict`.
- `role`, once per system: a job container with `NET_ADMIN`, in which Ansible runs
  `tests/refusals.yml` once and `tests/test.yml` twice; the last run must report `changed=0`.

Each step that runs a playbook fails on `[DEPRECATION WARNING]`. Ansible's Python dependencies print
a deprecation notice of their own under some versions; it is not about the role and does not count.

**README.** Supported systems, the required collection, both variables with the working examples, the
rule keys, the SSH warning, and a list of the behaviour changes below.

## Behaviour changes

| Change | Why |
|---|---|
| RedHat and Fedora are no longer supported; the role stops with an error | The code cannot work on current releases and is unsafe where it does |
| `firewall_allowed_services` takes effect again | The README promises it; without it you are locked out |
| `name`, `logging` and rules without `proto` work | They always failed |
| An empty service, a rule with an empty value, or a rule with neither or both of a port and a service, stops the role before any change | The rule would be wider than written, or ignore the port |
| When the deny policy cannot be set, a firewall that was off stays off, unless a rule uses `state` | It went on first and accepted everything |
| A variable that refers to something undefined stops the role | The role skipped every rule and still turned the firewall on |
| Needs ansible-core 2.21 and `community.general` | The only version tested; the `ufw` module moved |

A playbook that still sets `firewall_allowed_services` will now open those services, as the README
says. A service whose profile is not on the host stops the role before the firewall is enabled.

## Rejected alternatives

- **Repair the RedHat code:** a different package per release, disabling firewalld, IPv6 rules and
  translating every rule key, for systems outside the goal.
- **Remove `firewall_allowed_services` from the README:** old playbooks that set it stay locked out.
- **Manage nftables directly:** replaces the role instead of updating it, and breaks every rule key.
- **Molecule:** another dependency for what one test play and two runs already cover.

## Out of scope

- `--check` on a host without `ufw` still fails, as today, because the module needs the program.
- Rules removed from the variables stay on the host, as today; use `delete: true`.
- Running the role with neither variable set still enables the firewall and blocks everything
  incoming, as today; the README warns about it.

## Risks

| Risk | Caught by |
|---|---|
| A rule key changes meaning | The expected-rules comparison in `tests/test.yml`, on both systems, for every key except `policy` and `state` |
| SSH lockout | The `OpenSSH` rule in the same comparison; `tests/refusals.yml` for the order |
| GitHub's kernel differs from the local one | The `role` job on the PR itself |

## Decisions made without you

1. **Refuse a rule with any empty value, not only an empty port or service.** The final review
   showed that `from_ip: ''`, for example from an unset variable, opens a port to everyone, today
   as well as in the design you signed. Options: leave it as today; refuse only empty addresses;
   refuse every empty value. Taken: the last, because the module drops every empty value, so one
   rule covers them all, and it stops before any change. Cost: a playbook that relies on an empty
   value now fails with a message that says to leave the key out. To reverse: remove the task
   `Check that no rule has an empty value` and its cases for an empty or null address, and give the
   task `Check that every rule has either a port or a service` its condition (`that`) from commit
   3e00027, where an empty `port`, `to_port` or `name` counts as missing; keep its `with_items`.
   Keep the cases for an empty port and a null rule, and add one for an empty `name`.
2. **Set the deny policy in a step of its own, before enabling the firewall.** The review before
   the merge showed that the module enables `ufw` first when one task sets both, as today and as in
   the design you signed: if the policy then fails, the firewall is on and accepts everything.
   Options: leave it as today; two tasks. Taken: two tasks, because the end state is the same and a
   firewall that was off now stays off when the policy fails, unless a rule uses `state`. To
   reverse: move `policy: deny` back into the task `Enable ufw` and remove `Block everything else`
   and the test case with `tests/broken-policy/ufw`.
3. **Stop on an undefined variable instead of skipping the rules.** The final review showed that a
   list built with an undefined variable, or a typo in its name, silently leaves out every rule and
   still enables the firewall, today as well as in the design you signed. That locks you out of a
   new server. Options: leave it as designed, with `default([])`, which has the same effect as
   today's `is defined`; set the defaults in `defaults/main.yml`; read both variables with the
   `vars` lookup. Taken: the last. Ansible then reports the undefined variable itself, before any
   change. A defaults file does that too, but it also makes both variables count as defined in the
   rest of the play, so a task there that only sets them when they are not defined would be
   skipped. Cost: a playbook that relies on an undefined variable now fails; it can use
   `default([])` on that variable. To reverse: use `firewall_allowed_services | default([])` and
   `firewall_allowed_ports | default([])` in the task `Read the services and the rules once`, and
   remove the two test cases with `undefined`.
