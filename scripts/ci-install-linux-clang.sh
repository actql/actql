#!/usr/bin/env bash
set -euo pipefail
# Report only closed preparation stages, preserving the original failing status.
clang_preparation_stage=require-ubuntu-sources
clang_preparation_failed() {
  local primary_status="$1"
  printf 'ActQL Linux compiler preparation failed: stage=%s status=%s\n' \
    "$clang_preparation_stage" "$primary_status" >&2 || :
  exit "$primary_status"
}
trap 'clang_preparation_failed "$?"' ERR
clang_preparation_stage=select-clang-profile
if [ "$#" -ne 0 ]; then
  test "$#" -eq 2
  test "$1" = --archive-cache
fi
clang_preparation_stage=require-ubuntu-sources
# This compiler comes from Ubuntu. An unrelated image repository must not
# participate in its acquisition; retain the image's signed Ubuntu suites.
ubuntu_sources=/etc/apt/sources.list.d/ubuntu.sources
test -s "$ubuntu_sources"
# Preserve the signed Ubuntu suites while selecting their canonical mirror.
if [ -f /etc/apt/apt-mirrors.txt ]; then
  clang_preparation_stage=select-ubuntu-mirror
  printf '%s\n' 'https://archive.ubuntu.com/ubuntu/' | sudo tee /etc/apt/apt-mirrors.txt > /dev/null
fi
apt_options=(-o Acquire::Retries=2 -o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30
  -o "Dir::Etc::sourcelist=$ubuntu_sources" -o Dir::Etc::sourceparts=-)
clang_preparation_stage=update-ubuntu-index
sudo apt-get "${apt_options[@]}" update --error-on=any
clang_preparation_stage=install-clang
if [ "$#" -eq 0 ]; then
  sudo apt-get "${apt_options[@]}" install --yes clang-19
else
  clang_preparation_stage=check-pinned-archives
  source /etc/os-release
  test "$VERSION_CODENAME" = noble
  test "$(dpkg --print-architecture)" = amd64
  mkdir -p -- "$2"
  cache_dir=$(realpath -- "$2")
  lock_file="$(dirname -- "${BASH_SOURCE[0]}")/ci-linux-clang-19.lock"
  archives=() checksums=() pinned=() missing=()
  clang_version=''
  while read -r package version checksum; do
    [[ -z "$package" || "$package" = \#* ]] && continue
    [[ "$package" =~ ^[a-z0-9][a-z0-9+-]*$ && "$version" =~ ^[0-9]+:[a-zA-Z0-9.+~_-]+$ && "$checksum" =~ ^[a-f0-9]{64}$ ]]
    if [ "$package" = clang-19 ]; then clang_version="$version"; fi
    archive="$cache_dir/${package}_${version/:/%3a}_amd64.deb"
    archives+=("$archive")
    checksums+=("$checksum  $archive")
    pinned+=("$package=$version")
    if [ ! -f "$archive" ] || [ -L "$archive" ] ||
      ! printf '%s  %s\n' "$checksum" "$archive" | sha256sum --check --strict --status; then
      rm -f -- "$archive"
      missing+=("$package=$version")
    fi
  done < "$lock_file"
  test -n "$clang_version"
  printf 'Ubuntu clang archives: %d verified from cache, %d to fetch\n' \
    "$(( ${#archives[@]} - ${#missing[@]} ))" "${#missing[@]}"
  if [ "${#missing[@]}" -ne 0 ]; then
    clang_preparation_stage=fetch-pinned-archives
    (cd "$cache_dir" && apt-get "${apt_options[@]}" download "${missing[@]}")
  fi
  clang_preparation_stage=verify-pinned-archives
  printf '%s\n' "${checksums[@]}" | sha256sum --check --strict --status
  clang_preparation_stage=install-pinned-clang
  # APT can select an archive above an explicit local file of the same version.
  # Seed its own install cache with the verified packages instead. Keep any
  # other dependencies that it downloads out of the shared cache.
  install_cache=$(mktemp -d "$cache_dir/install.XXXXXXXX")
  trap 'sudo rm -rf -- "$install_cache" || :' EXIT
  chmod 755 "$install_cache"
  cp -- "${archives[@]}" "$install_cache/"
  sudo apt-get "${apt_options[@]}" -o "Dir::Cache::archives=$install_cache" install --yes "${pinned[@]}"
fi
clang_preparation_stage=verify-selected-clang
test -x /usr/bin/clang-19
if [ "$#" -ne 0 ]; then
  test "$(dpkg-query -W -f='${Version}' clang-19)" = "$clang_version"
fi
