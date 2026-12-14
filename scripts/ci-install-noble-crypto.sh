#!/usr/bin/env bash
set -euo pipefail

openssl_development="$(node -p 'const p=require("./packages/python-local-runtime/native/crypto-component/source.json").source_targets["x86_64-unknown-linux-gnu"].package; p.name+"="+p.version')"
openssl_runtime="$(node -p 'const p=require("./packages/python-local-runtime/native/crypto-component/source.json").source_targets["x86_64-unknown-linux-gnu"].license.package; p.name+"="+p.version')"

apt_options=(-c scripts/ci-ubuntu-apt.conf
  -o Acquire::Retries=1 -o Acquire::http::Timeout=15 -o Acquire::https::Timeout=15)
update_index() {
  # Two bounded index attempts leave time to install within the five-minute step.
  sudo timeout --kill-after=5s 90s apt-get "${apt_options[@]}" update --error-on=any
}

if ! update_index; then
  # Prefer the runner's existing Ubuntu fallback on retry. Its signed suites
  # and keyring continue to come from the runner's Ubuntu source definition.
  mirror_list=/etc/apt/apt-mirrors.txt
  if fallback="$(sudo grep -Em1 '^[[:space:]]*https://archive[.]ubuntu[.]com/ubuntu/?([[:space:]]|$)' "$mirror_list" 2>/dev/null)"; then
    printf '%s\n' "$fallback" | sudo tee "$mirror_list" >/dev/null
  fi
  printf '%s\n' 'Retrying the Noble APT index update.' >&2
  update_index
fi

sudo apt-get "${apt_options[@]}" install --yes "$openssl_development" "$openssl_runtime" "$@"
