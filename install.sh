#!/bin/bash

set -e -o pipefail

######################################################################################
#                                                                                    #
# Project 'pterodactyl-installer'                                                    #
#                                                                                    #
# Copyright (C) 2018 - 2026, Vilhelm Prytz, <vilhelm@prytznet.se>                    #
#                                                                                    #
#   This program is free software: you can redistribute it and/or modify             #
#   it under the terms of the GNU General Public License as published by             #
#   the Free Software Foundation, either version 3 of the License, or                #
#   (at your option) any later version.                                              #
#                                                                                    #
#   This program is distributed in the hope that it will be useful,                  #
#   but WITHOUT ANY WARRANTY; without even the implied warranty of                   #
#   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the                   #
#   GNU General Public License for more details.                                     #
#                                                                                    #
# https://github.com/pterodactyl-installer/pterodactyl-installer/blob/master/LICENSE #
#                                                                                    #
# This script is not associated with the official Pterodactyl Project.               #
# https://github.com/pterodactyl-installer/pterodactyl-installer                     #
#                                                                                    #
######################################################################################
#
# PATCHED COPY - Gencipta safe edition
# - Tidak mengambil script dari internet saat runtime.
# - Tidak mengganti MySQL dengan MariaDB secara diam-diam.
# - Tidak menyentuh firewall / default nginx site secara default.
# - Menolak menimpa database/user yang sudah ada.
#
######################################################################################

export SCRIPT_RELEASE="v1.4.0-patch-gencipta"
export GITHUB_SOURCE="v1.4.0"
export GITHUB_BASE_URL="https://raw.githubusercontent.com/pterodactyl-installer/pterodactyl-installer"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export PATCH_ROOT="$SCRIPT_DIR"

LOG_PATH="/var/log/pterodactyl-installer.log"

if [ ! -f "$PATCH_ROOT/lib/lib.sh" ]; then
  echo "* ERROR: lib/lib.sh tidak ditemukan di $PATCH_ROOT"
  echo "* Jalankan install.sh dari dalam folder repo hasil clone."
  exit 1
fi

# shellcheck source=lib/lib.sh
source "$PATCH_ROOT/lib/lib.sh"

execute() {
  if [[ -n ${2:-} ]]; then
    INSTALL_SETTINGS=$(mktemp)
    export INSTALL_SETTINGS
    trap 'rm -f "$INSTALL_SETTINGS"' EXIT
  fi
  echo -e "\n\n* pterodactyl-installer $(date) \n\n" >>"$LOG_PATH"

  # Patched: semua script lokal, tidak ada update_lib_source / curl.
  run_ui "${1//_canary/}" |& tee -a "$LOG_PATH"

  if [[ -n ${2:-} ]]; then
    echo -e -n "* Installation of $1 completed. Do you want to proceed to $2 installation? (y/N): "
    read -r CONFIRM
    if is_yes "$CONFIRM"; then
      execute "$2"
    else
      error "Installation of $2 aborted."
      exit 1
    fi
  fi
}

welcome ""

print_brake 70
output "PATCHED INSTALLER - Gencipta safe edition"
output "DB_MODE=$DB_MODE  |  DB target=${MYSQL_HOST}:${MYSQL_PORT}"
output "Firewall changes: $ALLOW_FIREWALL_CHANGES  |  Remove nginx default: $REMOVE_NGINX_DEFAULT"
output ""
output "Semua kode dijalankan dari folder ini. Tidak ada script yang di-download saat install."
output "Baca README-PATCH.md dan jalankan ./preflight.sh sebelum instalasi."
print_brake 70

done=false
while [ "$done" == false ]; do
  options=(
    "Install the panel (pakai MySQL/MariaDB yang sudah ada)"
    "Install Wings"
    "Install panel + Wings di mesin yang sama (tidak disarankan)"
    "Uninstall panel or wings"
    "Jalankan preflight checks saja"
  )

  actions=(
    "panel"
    "wings"
    "panel;wings"
    "uninstall"
    "preflight"
  )

  output "What would you like to do?"

  for i in "${!options[@]}"; do
    output "[$i] ${options[$i]}"
  done

  echo -n "* Input 0-$((${#actions[@]} - 1)): "
  read -r action

  [ -z "$action" ] && error "Input is required" && continue

  if [[ ! "$action" =~ ^[0-9]$ ]] || ((action >= ${#actions[@]})); then
    error "Invalid option"
    continue
  fi

  if [ "${actions[$action]}" == "preflight" ]; then
    bash "$PATCH_ROOT/preflight.sh"
    echo ""
    continue
  fi

  if [ "${actions[$action]}" == "panel;wings" ]; then
    warning "Panel dan Wings di satu mesin akan memasang Docker dan membuka port 8080/2022."
    warning "Untuk server Gencipta API, sangat disarankan Panel saja atau host terpisah."
    echo -e -n "* Lanjut install panel + Wings di mesin ini? (y/N): "
    read -r CONFIRM_BOTH
    is_yes "$CONFIRM_BOTH" || continue
  fi

  done=true
  IFS=";" read -r i1 i2 <<<"${actions[$action]}"
  execute "$i1" "$i2"
done
