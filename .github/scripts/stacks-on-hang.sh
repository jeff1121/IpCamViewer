#!/usr/bin/env bash
# Run a Linux integration test command; if it is still running after the
# given number of seconds, print every native thread's stack of the app under
# test (to find what blocks it) and stop it, so the step fails quickly.
#
#   stacks-on-hang.sh 300 flutter test -d linux integration_test/x_test.dart
#
# Needs gdb. Attaching uses sudo because Ubuntu restricts ptrace to parents.
set -uo pipefail
limit=$1
shift
"$@" &
test_pid=$!
for _ in $(seq "$limit"); do
  kill -0 "$test_pid" 2>/dev/null || break
  sleep 1
done
if kill -0 "$test_pid" 2>/dev/null; then
  echo "::error::Still running after ${limit}s; native stacks of the app follow."
  for app in $(pgrep -f 'build/linux/.*/bundle/ip_cam_viewer' || true); do
    sudo gdb -batch -p "$app" -ex 'info threads' -ex 'thread apply all bt' 2>&1 |
      grep -v -E '^\[New LWP|^warning: (Could not|Unable)' || true
    kill -9 "$app" 2>/dev/null || true
  done
  sleep 10
  kill "$test_pid" 2>/dev/null || true
  wait "$test_pid" 2>/dev/null
  exit 1
fi
wait "$test_pid"
