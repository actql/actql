#!/usr/bin/env bash
set -euo pipefail

test "$#" -eq 1
test "$(uname -s):$(uname -m)" = Linux:x86_64
root="$1"
mkdir -m 700 "$root"

# SHA-256 values from the signed Ubuntu noble-security amd64 package index.
archive='https://archive.ubuntu.com/ubuntu/pool/main/g/gnupg2'
snapshot='https://snapshot.ubuntu.com/ubuntu/20261101T000000Z/pool/main/g/gnupg2'
version='2.4.4-2ubuntu17.6'
curl_options=(--fail --location --silent --show-error --retry 2 --connect-timeout 20 --max-time 60)
for package in gpg gpgv; do
  filename="${package}_${version}_amd64.deb"
  if ! curl "${curl_options[@]}" "$archive/$filename" --output "$root/$package.deb"; then
    curl "${curl_options[@]}" "$snapshot/$filename" --output "$root/$package.deb"
  fi
done
printf '%s  %s\n' \
  '34a775d73a2fe9b6e9205668e39954fe0c1e5c046b1a30c307c7d1e6e22cd1a7' "$root/gpg.deb" \
  'c8810069e98cd343c4c5c64b3ef5a0bb1f526419cff3266cd99ed4c87ad99868' "$root/gpgv.deb" | sha256sum --check --strict
for package in gpg gpgv; do
  dpkg-deb --extract "$root/$package.deb" "$root"
done
