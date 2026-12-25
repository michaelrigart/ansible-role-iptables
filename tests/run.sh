#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [ $# -ne 1 ]; then
  echo 'usage: tests/run.sh <image>' >&2
  exit 1
fi

ansible-lint --strict --offline --config-file /dev/null
docker run --rm --name "iptables-role-$$" --cap-add NET_ADMIN -v "$PWD:/role:ro" "$1" /role/tests/cases.sh
