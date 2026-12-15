#!/bin/bash
# vim: noexpandtab

set -ue

SVC_NAME="droplet-agent"
KEYRING_PKG="${SVC_NAME}-keyring"

REPO_HOST=""
PKG_PATTERN=""
ARCH="x86_64"
LATEST_VER="-"
LOCAL_VER=""
LATEST_KEYRING_VER=""
LOCAL_KEYRING_VER=""
KEYRING_PKG_PATTERN=""

main() {
  check_arch
  if command -v apt-get >/dev/null 2>&1; then
    platform="deb"
    do_update=update_deb
  elif command -v yum >/dev/null 2>&1; then
    platform="rpm"
    do_update=update_rpm
  else
    not_supported
  fi
  prepare "${platform}"
  find_latest_pkg "${platform}"
  if [ "${LOCAL_VER}" = "${LATEST_VER}" ] && [ "${LOCAL_KEYRING_VER}" = "${LATEST_KEYRING_VER}" ]; then
    log "No need to update"
    exit 0
  fi
  ${do_update}
}

timestamp() {
  date -u +"%Y-%m-%dT%H:%M:%S.%3NZ"
}

log() {
  echo "[$(timestamp)] $*"
}

deb822() {
  apt_dir="/etc/apt/"
  deb_src="sources.list.d/${SVC_NAME}.sources"
  thing=${1:-}
  if [ -f "${apt_dir}${deb_src}" ]; then
    case "${thing}" in
      url) repo_url=$(grep -Piom1 '^URIs:\s*\K\S+' <"${apt_dir}${deb_src}") ;;
    esac
  else
    deb_src="${deb_src%.*}.list"
    case "${thing}" in
      url) repo_url=$(cut -f 3 -d' ' <"${apt_dir}${deb_src}") ;;
    esac
  fi
  case "${thing}" in
    src) echo "$deb_src" ;;
    url) echo "${repo_url%/}" ;;
    *) false ;;
  esac
}

update_deb() {
  log "Updating ${SVC_NAME} deb package"
  export DEBIAN_FRONTEND="noninteractive"
  apt-get -qq update -o Dir::Etc::SourceParts=/dev/null -o APT::Get::List-Cleanup=no -o Dir::Etc::SourceList="$(deb822 src)"
  apt-get -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" -qq install -y --only-upgrade ${SVC_NAME} ${KEYRING_PKG}
}

update_rpm() {
  log "Updating ${SVC_NAME} rpm package"
  yum -q -y --disablerepo="*" --enablerepo="${SVC_NAME}" makecache
  yum -q -y update ${SVC_NAME}
}

check_arch() {
  log "Checking architecture support..."
  if [ "$(uname -m)" != "$ARCH" ]; then
    not_supported
  fi
}

prepare() {
  log "Preparing to check for update"
  platform=${1:-}
  [ -z "${platform}" ] && abort "Destination repository is required. Usage: prepare <platform>"
  case "${platform}" in
  rpm)
    LOCAL_VER=$(rpm -q ${SVC_NAME} --qf '%{VERSION}')
    url=$(grep baseurl <"/etc/yum.repos.d/${SVC_NAME}.repo" | cut -f 2 -d=)
    url=$(echo "${url}/${SVC_NAME}." | sed -e "s|\$basearch|${ARCH}|g")
    ;;
  deb)
    LOCAL_VER=$(dpkg -s ${SVC_NAME} | grep Version | cut -f 2 -d: | tr -d '[:space:]')
    LOCAL_KEYRING_VER=$(dpkg -s ${KEYRING_PKG} | grep Version | cut -f 2 -d: | tr -d '[:space:]')
    url=$(deb822 url)
    KEYRING_PKG_PATTERN=$(echo "${url}/pool/main/main/d/${KEYRING_PKG}/${KEYRING_PKG}_" | grep "/" | cut -d"/" -f4-)
    url="${url}/pool/main/main/d/${SVC_NAME}/${SVC_NAME}_"
    ;;
  esac
  REPO_HOST=$(echo "${url}" | grep "/" | cut -d"/" -f1-3)
  PKG_PATTERN=$(echo "${url}" | grep "/" | cut -d"/" -f4-)
  log "Package Host: ${REPO_HOST}"
  log "Package Path: ${PKG_PATTERN}"
  if [ -n "${KEYRING_PKG_PATTERN}" ]; then
    log "Keyring Path: ${KEYRING_PKG_PATTERN}"
    log "Local Keyring:${LOCAL_KEYRING_VER}"
  fi
  log "Local Version:${LOCAL_VER}"
}

find_latest_pkg() {
  platform=${1:-}
  [ -z "${platform}" ] && abort "Destination repository is required. Usage: find_latest_pkg <platform>"

  log "Checking Latest Version..."
  case "${platform}" in
  rpm)
    repo_tree=$(curl -sSL "${REPO_HOST}")
    ;;
  deb)
    repo_tree=$(wget -qO- "${REPO_HOST}")
    if [ -n "${KEYRING_PKG_PATTERN}" ]; then
      keyring_pkgs=$(echo "${repo_tree}" | grep -oP '(?<=Key>'"${KEYRING_PKG_PATTERN}"')[^<]+' | tr ' ' '\n')
      sorted_pkgs=$(echo "${keyring_pkgs}" | sort -V)
      LATEST_KEYRING_VER=$(echo "${sorted_pkgs}" | tail -1 | grep -oP '\d+\.\d+\.\d+')
      log "Latest keyring package:${LATEST_KEYRING_VER}"
    fi
    ;;
  esac
  files=$(echo "${repo_tree}" | grep -oP '(?<=Key>'"${PKG_PATTERN}"')[^<]+' | tr ' ' '\n')
  sorted_files=$(echo "${files}" | sort -V)
  LATEST_VER=$(echo "${sorted_files}" | tail -1 | grep -oP '\d+\.\d+\.\d+')
  log "Latest agent package:${LATEST_VER}"
}

not_supported() {
  log "This script does not support the OS/Distribution on this machine."
  log "If you feel that this is an error contact support@digitalocean.com"
  exit 2
}

# abort with an error message
abort() {
  log "ERROR: $*" > /dev/stderr
  exit 1
}

main
