#!/bin/bash

set -e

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
#   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the                    #
#   GNU General Public License for more details.                                     #
#                                                                                    #
#   You should have received a copy of the GNU General Public License                #
#   along with this program.  If not, see <https://www.gnu.org/licenses/>.           #
#                                                                                    #
# https://github.com/pterodactyl-installer/pterodactyl-installer/blob/master/LICENSE #
#                                                                                    #
# This script is not associated with the official Pterodactyl Project.               #
# https://github.com/pterodactyl-installer/pterodactyl-installer                     #
#                                                                                    #
######################################################################################

# Check if script is loaded, load if not or fail otherwise.
fn_exists() { declare -F "$1" >/dev/null; }
if ! fn_exists lib_loaded; then
  _script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
  # shellcheck source=../lib/lib.sh
  source "$_script_dir/../lib/lib.sh"
  unset _script_dir
  ! fn_exists lib_loaded && echo "* ERROR: Could not load lib script" && exit 1
fi

# ------------------ Variables ----------------- #

RM_PANEL="${RM_PANEL:-true}"
RM_WINGS="${RM_WINGS:-true}"

# ---------- Uninstallation functions ---------- #

disable_service() {
  if systemctl cat "$1" >/dev/null 2>&1; then
    systemctl disable --now "$1"
  fi
}

rm_panel_files() {
  output "Removing panel files..."
  rm -rf /var/www/pterodactyl
  rm -f /var/log/nginx/pterodactyl.app-access.log* /var/log/nginx/pterodactyl.app-error.log*
  case "$OS" in
  ubuntu | debian)
    [ ! -L /etc/nginx/sites-enabled/pterodactyl.conf ] || unlink /etc/nginx/sites-enabled/pterodactyl.conf
    rm -f /etc/nginx/sites-available/pterodactyl.conf
    [ -L /etc/nginx/sites-enabled/default ] || [ ! -f /etc/nginx/sites-available/default ] || ln -s /etc/nginx/sites-available/default /etc/nginx/sites-enabled/default
    ;;
  rocky | almalinux)
    rm -f /etc/nginx/conf.d/pterodactyl.conf
    ;;
  esac
  systemctl reload nginx 2>/dev/null || systemctl restart nginx
  success "Removed panel files."
}

rm_docker_containers() {
  output "Removing Wings docker containers..."

  local container
  local containers
  type -P docker >/dev/null 2>&1 || return 0
  containers=$(docker ps -aq --filter label=Service=Pterodactyl)
  for container in $containers; do
    docker rm -fv "$container"
  done

  success "Removed Wings docker containers. Shared images and named volumes are retained."
}

rm_wings_files() {
  output "Removing wings files..."

  [ -f /etc/systemd/system/wings.service ] && rm -rf /etc/systemd/system/wings.service

  [ -d /etc/pterodactyl ] && rm -rf /etc/pterodactyl
  [ -f /usr/local/bin/wings ] && rm -rf /usr/local/bin/wings
  [ -d /var/lib/pterodactyl ] && rm -rf /var/lib/pterodactyl
  rm -rf /var/log/pterodactyl /run/wings /tmp/pterodactyl
  rm -f /etc/logrotate.d/wings
  systemctl daemon-reload
  success "Removed wings files."
}

rm_services() {
  output "Removing services..."
  disable_service pteroq
  rm -rf /etc/systemd/system/pteroq.service
  disable_service "$CACHE_SERVICE"
  case "$OS" in
  rocky | almalinux)
    disable_service php-fpm
    rm -rf /etc/php-fpm.d/www-pterodactyl.conf
    ;;
  esac
  systemctl daemon-reload
  success "Removed services."
}

rm_cron() {
  output "Removing cron jobs..."
  { crontab -l 2>/dev/null || true; } | {
    grep -vF "/var/www/pterodactyl/artisan schedule:run" || [ "$?" == 1 ]
  } | crontab -
  success "Removed cron jobs."
}

rm_database() {
  output "Removing database..."
  if ! check_database_connection; then
    warning "Skipping database removal."
    return 0
  fi

  local valid_db
  valid_db=$(mariadb_root -N -B -e "SELECT schema_name FROM information_schema.schemata WHERE schema_name NOT IN ('information_schema','performance_schema','mysql','sys');")

  if [[ -z "$valid_db" ]]; then
    warning "No valid databases found."
    return 0
  fi

  # Tidak ada default "panel". Database harus dipilih eksplisit.
  local DATABASE="${UNINSTALL_DATABASE:-}"

  if [[ -z "$DATABASE" ]]; then
    warning "Database TIDAK dihapus otomatis."
    output "Database yang ada:"
    while IFS= read -r db; do
      [ -n "$db" ] && output "  - $db"
    done <<<"$valid_db"
    echo -n "* Ketik nama database Pterodactyl yang mau dihapus (kosongkan untuk skip): "
    read -r DATABASE
  fi

  if [[ -z "$DATABASE" ]]; then
    output "No database selected, skipping removal."
  else
    if ! grep -qxF "$DATABASE" <<<"$valid_db"; then
      error "Database '$DATABASE' tidak ditemukan. Tidak ada yang dihapus."
      return 1
    fi

    if ! db_is_pterodactyl "$DATABASE"; then
      error "Database '$DATABASE' tidak terlihat seperti database Pterodactyl."
      output "Tabel users/servers/migrations/eggs yang ditemukan kurang dari 3."
      output "Penghapusan DIBATALKAN. Set FORCE_DROP_DATABASE=true hanya jika kamu benar-benar yakin."
      [ "${FORCE_DROP_DATABASE:-false}" == "true" ] || return 1
    fi

    echo -n "* Ketik DELETE untuk benar-benar menghapus database '$DATABASE': "
    read -r confirm_drop
    if [[ "$confirm_drop" != "DELETE" ]]; then
      output "Penghapusan database dibatalkan."
      return 0
    fi

    mariadb_root -e "DROP DATABASE \`${DATABASE//\`/\`\`}\`;" 2>/dev/null || warning "Failed to drop database $DATABASE."
    output "Database $DATABASE dihapus."
  fi

  # User hanya dihapus kalau diminta eksplisit lewat UNINSTALL_DB_USER.
  local DB_USER="${UNINSTALL_DB_USER:-}"
  if [[ -z "$DB_USER" ]]; then
    output "Database user TIDAK dihapus otomatis."
    return 0
  fi

  local valid_users
  valid_users=$(mariadb_root -N -B -e "SELECT user FROM mysql.user WHERE host='127.0.0.1' AND user != 'root';")
  if ! grep -qxF "$DB_USER" <<<"$valid_users"; then
    warning "User '$DB_USER'@'127.0.0.1' tidak ditemukan. Skip."
    return 0
  fi

  local other_grants
  other_grants=$(mariadb_root -N -B -e "SELECT COUNT(*) FROM mysql.db WHERE User='${DB_USER//\'/\'\'}' AND Host='127.0.0.1' AND Db NOT IN ('${DATABASE//\'/\'\'}');")
  if [[ "${other_grants:-0}" -gt 0 && "${FORCE_DROP_DATABASE_USER:-false}" != "true" ]]; then
    warning "User '$DB_USER' masih punya grant di database lain. Tidak dihapus."
    return 0
  fi

  echo -n "* Ketik DELETE untuk menghapus user '$DB_USER'@'127.0.0.1': "
  read -r confirm_user
  if [[ "$confirm_user" == "DELETE" ]]; then
    mariadb_root -e "DROP USER '$DB_USER'@'127.0.0.1';" 2>/dev/null || warning "Failed to drop user $DB_USER."
    mariadb_root -e "FLUSH PRIVILEGES;" 2>/dev/null
    output "User $DB_USER dihapus."
  else
    output "Penghapusan user dibatalkan."
  fi
}

rm_certificates() {
  local certificate
  local confirm
  for certificate in $certificates; do
    [ -d "/etc/letsencrypt/live/$certificate" ] || continue
    if grep -rFq "/etc/letsencrypt/live/$certificate/" /etc/nginx /etc/pterodactyl 2>/dev/null; then
      output "Keeping shared certificate $certificate."
      continue
    fi
    echo -n "* Remove Let's Encrypt certificate $certificate? (y/N): "
    read -r confirm
    is_yes "$confirm" && certbot delete --non-interactive --cert-name "$certificate"
  done
  return 0
}


# --------------- Main functions --------------- #

perform_uninstall() {
  certificates=$({
    if [ "$RM_PANEL" == true ]; then
      grep -hEo '/etc/letsencrypt/live/[^/[:space:]]+/' /etc/nginx/sites-available/pterodactyl.conf /etc/nginx/conf.d/pterodactyl.conf 2>/dev/null || true
    fi
    if [ "$RM_WINGS" == true ]; then
      grep -Eo '/etc/letsencrypt/live/[^/[:space:]]+/' /etc/pterodactyl/config.yml 2>/dev/null || true
    fi
  } | cut -d/ -f5 | sort -u)
  [ "$RM_PANEL" == true ] && rm_services
  [ "$RM_PANEL" == true ] && rm_panel_files
  [ "$RM_PANEL" == true ] && rm_cron
  [ "$RM_PANEL" == true ] && rm_database
  [ "$RM_WINGS" == true ] && disable_service wings
  [ "$RM_WINGS" == true ] && rm_docker_containers
  [ "$RM_WINGS" == true ] && rm_wings_files
  rm_certificates

  return 0
}

# ------------------ Uninstall ----------------- #

perform_uninstall
