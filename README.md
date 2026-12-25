Ansible iptables Role
=====================

An Ansible role that installs `ufw`, sets its rules and blocks all other incoming traffic.

Requirements
------------

- Ubuntu 24.04 or Debian 13. The role stops with an error on systems outside the Debian family.
- ansible-core 2.21 or later.
- The `community.general` collection. The `ansible` package includes it; with only ansible-core,
  run `ansible-galaxy collection install community.general`.

Role Variables
--------------

**Don't forget to allow SSH, or your first run will lock you out of your servers!** Allow it by
port:

```yaml
firewall_allowed_ports:
  - port: 22
    proto: tcp
```

or by service:

```yaml
firewall_allowed_services:
  - OpenSSH
```

Both variables are optional and can be used together.

### firewall_allowed_services

A list of `ufw` application profiles to allow. A profile must be on the server: `ufw app list` shows
them, and the `openssh-server` package brings `OpenSSH`.

### firewall_allowed_ports

A list of rules. Each rule has either a port or a service, not both:

| Key | Meaning |
|---|---|
| `port` or `to_port` | A port, or a range in quotes, such as `'8000:8010'` |
| `name` | A `ufw` application profile |
| `proto` | `tcp` or `udp`; leave it out for both. A range needs it |
| `rule` | `allow` (default), `deny`, `reject` or `limit` |

`name`, `proto` and `logging` exclude each other: use at most one of them in a rule. A key with an
empty value is refused; leave the key out instead.

These keys go to the
[`ufw` module](https://docs.ansible.com/ansible/latest/collections/community/general/ufw_module.html)
as they are: `delete`, `direction`, `from_ip`, `from_port`, `insert`, `log`, `logging`, `policy`,
`route`, `state` and `to_ip`. Avoid `state`, which acts before the remaining rules are in place, and
`policy`, which the role sets back to deny at the end.

The role ignores any other key, including the module's aliases such as `src`.

The first rule that matches wins. Services come first, then the rules in the order of the list.
`insert: 1` puts a new rule before the ones that are already there, and fails when there are none. It
does not move a rule that exists: remove that rule first, as described below.

```yaml
firewall_allowed_ports:
  - port: 443
    proto: tcp
  - name: OpenSSH
    from_ip: 10.0.0.0/8
    rule: limit
  - port: 25
    proto: tcp
    rule: deny
    direction: out
```

A rule that you take out of the list stays on the server. To remove it, keep it in the list with
`delete: true` for one run.

Example Playbook
----------------

```yaml
- hosts: servers
  become: true
  roles:
    - role: michaelrigart.iptables
      vars:
        firewall_allowed_services:
          - OpenSSH
        firewall_allowed_ports:
          - port: 443
            proto: tcp
```

Changes in behaviour
--------------------

Compared with the versions for Ansible 2.2:

- RedHat and Fedora are no longer supported. The role stops there with an error.
- `firewall_allowed_services` takes effect again. A playbook that still sets it now opens those
  services.
- `name`, `logging` and rules without `proto` work. They always failed before.
- An empty service, a rule with an empty value, or a rule with neither or both of a port and a
  service, stops the role before it changes anything. An empty `from_ip` used to open the port to
  everyone.
- A variable that refers to something undefined stops the role. It used to skip every rule then, and
  still turn the firewall on.
- When the deny policy cannot be set, a firewall that was off stays off, unless a rule uses `state`.
  It used to go on first.
- The role needs ansible-core 2.21 and the `community.general` collection.

License
-------

GPLv3

Author Information
------------------

Michaël Rigart <michael@netronix.be>
