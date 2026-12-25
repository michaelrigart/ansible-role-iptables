#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEBIAN_FRONTEND=noninteractive ANSIBLE_DEPRECATION_WARNINGS=true
log=/tmp/ansible.log

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

play() {
  /tmp/venv/bin/ansible-playbook -i tests/inventory -c local "$1" 2>&1 | tee -a "$log"
}

apt-get -qq update
apt-get -qq install -y --no-install-recommends python3-venv >/dev/null
python3 -m venv /tmp/venv
/tmp/venv/bin/pip -q install -c tests/requirements.txt ansible

play tests/refusals.yml || fail "the role did not refuse bad input as expected"
play tests/test.yml || fail "the role did not give the expected firewall"
play tests/test.yml | tee /tmp/second.log || fail "the second run failed"
grep -q 'changed=0 .*failed=0' /tmp/second.log || fail "the second run changed something"

if grep -qF '[DEPRECATION WARNING]' "$log"; then
  fail "Ansible printed a deprecation warning"
fi
echo PASS
