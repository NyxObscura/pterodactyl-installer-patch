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

INSTALL_MARIADB="${INSTALL_MARIADB:-false}"

# firewall
CONFIGURE_FIREWALL="${CONFIGURE_FIREWALL:-false}"

# SSL (Let's Encrypt)
CONFIGURE_LETSENCRYPT="${CONFIGURE_LETSENCRYPT:-false}"
FQDN="${FQDN:-}"
EMAIL="${EMAIL:-}"

# Database host
CONFIGURE_DBHOST="${CONFIGURE_DBHOST:-false}"
CONFIGURE_DB_FIREWALL="${CONFIGURE_DB_FIREWALL:-false}"
MYSQL_DBHOST_HOST="${MYSQL_DBHOST_HOST:-127.0.0.1}"
MYSQL_DBHOST_USER="${MYSQL_DBHOST_USER:-pterodactyluser}"
MYSQL_DBHOST_PASSWORD="${MYSQL_DBHOST_PASSWORD:-}"

if [[ $CONFIGURE_DBHOST == true && -z "${MYSQL_DBHOST_PASSWORD}" ]]; then
  error "Mysql database host user password is required"
  exit 1
fi

# ----------- Installation functions ----------- #

enable_services() {
  [ "$INSTALL_MARIADB" == true ] && systemctl enable mariadb
  [ "$INSTALL_MARIADB" == true ] && systemctl start mariadb
  systemctl start docker
  systemctl enable docker
}

dep_install() {
  output "Installing dependencies for $OS $OS_VER..."

  if [ "$CONFIGURE_FIREWALL" == true ] && [ "${ALLOW_FIREWALL_CHANGES:-false}" == "true" ]; then
    install_firewall && firewall_ports
  fi

  case "$OS" in
  ubuntu | debian)
    install_packages "ca-certificates gnupg lsb-release"

    mkdir -p /etc/apt/keyrings
    curl -fsSL "https://download.docker.com/linux/$OS/gpg" | gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg

    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/$OS \
      $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list >/dev/null
    ;;

  rocky | almalinux)
    install_packages "dnf-plugins-core"
    # Podman and its standalone runc conflict with containerd.io's runtime.
    if rpm -q podman >/dev/null 2>&1 || rpm -q runc >/dev/null 2>&1; then
      if [ "${REMOVE_PODMAN:-false}" == "true" ]; then
        warning "Menghapus podman/runc karena REMOVE_PODMAN=true."
        dnf -y remove podman runc
      else
        error "Podman/runc terdeteksi dan akan bentrok dengan Docker."
        output "Patch ini TIDAK menghapus podman otomatis. Set REMOVE_PODMAN=true jika memang mau dihapus,"
        output "atau install Wings di host terpisah."
        return 1
      fi
    fi
    if [ "$OS_VER_MAJOR" == "10" ]; then
      dnf config-manager --add-repo=https://download.docker.com/linux/rhel/docker-ce.repo
    else
      dnf config-manager --add-repo=https://download.docker.com/linux/centos/docker-ce.repo
    fi

    [ "$CONFIGURE_LETSENCRYPT" == true ] && install_packages "epel-release"

    install_packages "device-mapper-persistent-data lvm2"
    if [ "$OS_VER_MAJOR" == "10" ] && ! modinfo xt_addrtype >/dev/null 2>&1; then
      # Docker's iptables backend needs the module for the running kernel.
      install_packages "kernel-modules-extra-$(uname -r)"
    fi
    ;;
  esac

  # Update the new repos
  update_repos

  # Install dependencies
  install_packages "docker-ce docker-ce-cli containerd.io"

  # Install mariadb if needed (harus diizinkan eksplisit)
  if [ "$INSTALL_MARIADB" == true ]; then
    if [ "${ALLOW_MARIADB_INSTALL:-false}" != "true" ]; then
      error "INSTALL_MARIADB=true tetapi ALLOW_MARIADB_INSTALL=false. Dibatalkan."
      return 1
    fi
    install_packages "mariadb-server"
  fi
  [ "$CONFIGURE_LETSENCRYPT" == true ] && install_packages "certbot"

  enable_services

  success "Dependencies installed!"
}

ptdl_dl() {
  echo "* Downloading Pterodactyl Wings.. "

  mkdir -p /etc/pterodactyl
  curl -fL -o /usr/local/bin/wings "$WINGS_DL_BASE_URL$ARCH"

  chmod u+x /usr/local/bin/wings

  success "Pterodactyl Wings downloaded successfully"
}

systemd_file() {
  output "Installing systemd service.."

  cp "$PATCH_ROOT/configs/wings.service" /etc/systemd/system/wings.service
  systemctl daemon-reload
  systemctl enable wings

  success "Installed systemd service!"
}

firewall_ports() {
  output "Opening port 22 (SSH), 8080 (Wings Port), 2022 (Wings SFTP Port)"

  [ "$CONFIGURE_LETSENCRYPT" == true ] && firewall_allow_ports "80 443"
  [ "$CONFIGURE_DB_FIREWALL" == true ] && firewall_allow_ports "3306"

  firewall_allow_ports "22"
  output "Allowed port 22"
  firewall_allow_ports "8080"
  output "Allowed port 8080"
  firewall_allow_ports "2022"
  output "Allowed port 2022"

  success "Firewall ports opened!"
}

letsencrypt() {
  FAILED=false

  output "Configuring LetsEncrypt.."

  if [ -f "/etc/letsencrypt/live/$FQDN/fullchain.pem" ] && [ -f "/etc/letsencrypt/live/$FQDN/privkey.pem" ]; then
    success "Using existing Let's Encrypt certificate."
    return 0
  fi

  # If user has nginx
  systemctl stop nginx || true

  # Obtain certificate
  certbot certonly --no-eff-email --email "$EMAIL" --standalone -d "$FQDN" || FAILED=true

  systemctl start nginx || true

  # Check if it succeded
  if [ ! -d "/etc/letsencrypt/live/$FQDN/" ] || [ "$FAILED" == true ]; then
    warning "The process of obtaining a Let's Encrypt certificate failed!"
  else
    success "The process of obtaining a Let's Encrypt certificate succeeded!"
  fi
}

configure_mysql() {
  output "Configuring MySQL.."

  valid_database_identifier "$MYSQL_DBHOST_USER"
  check_database_connection
  create_db_user "$MYSQL_DBHOST_USER" "$MYSQL_DBHOST_PASSWORD" "$MYSQL_DBHOST_HOST"
  grant_all_privileges "*" "$MYSQL_DBHOST_USER" "$MYSQL_DBHOST_HOST"

  if [ "$MYSQL_DBHOST_HOST" != "127.0.0.1" ]; then
    echo "* Changing MySQL bind address.."

    local db_service="mariadb"
    if ! command -v mariadbd >/dev/null 2>&1 && command -v mysqld >/dev/null 2>&1; then
      db_service="mysql"
    fi

    case "$OS" in
    debian | ubuntu)
      if [ -f /etc/mysql/mariadb.conf.d/50-server.cnf ]; then
        sed -i -E 's/^[#[:space:]]*bind-address[[:space:]]*=.*/bind-address=0.0.0.0/' /etc/mysql/mariadb.conf.d/50-server.cnf
      elif [ -f /etc/mysql/mysql.conf.d/mysqld.cnf ]; then
        sed -i -E 's/^[#[:space:]]*bind-address[[:space:]]*=.*/bind-address=0.0.0.0/' /etc/mysql/mysql.conf.d/mysqld.cnf
      fi
      ;;
    rocky | almalinux)
      if [ -f /etc/my.cnf.d/mariadb-server.cnf ]; then
        sed -i -E 's/^[#[:space:]]*bind-address[[:space:]]*=.*/bind-address=0.0.0.0/' /etc/my.cnf.d/mariadb-server.cnf
      elif [ -f /etc/my.cnf.d/mysql-server.cnf ]; then
        sed -i -E 's/^[#[:space:]]*bind-address[[:space:]]*=.*/bind-address=0.0.0.0/' /etc/my.cnf.d/mysql-server.cnf
      fi
      ;;
    esac

    systemctl restart "$db_service"
  fi

  success "MySQL configured!"
}

# --------------- Main functions --------------- #

perform_install() {
  get_latest_versions wings
  output "Installing pterodactyl wings.."
  dep_install
  ptdl_dl
  systemd_file
  [ "$CONFIGURE_DBHOST" == true ] && configure_mysql
  [ "$CONFIGURE_LETSENCRYPT" == true ] && letsencrypt

  return 0
}

# ---------------- Installation ---------------- #

perform_install
