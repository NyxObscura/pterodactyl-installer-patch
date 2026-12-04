#!/bin/bash

set -e -o pipefail

######################################################################################
# Preflight checks untuk patched Pterodactyl installer (Gencipta safe edition).
# Jalankan sebagai root:  sudo ./preflight.sh
######################################################################################

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export PATCH_ROOT="$SCRIPT_DIR"

# shellcheck source=lib/lib.sh
source "$PATCH_ROOT/lib/lib.sh"

# Preflight berdiri sendiri tidak perlu konfirmasi backup.
REQUIRE_BACKUP_CONFIRM=false

preflight_checks

echo ""
print_brake 70
output "Preflight selesai. Tidak ada perubahan sistem yang dilakukan."
output ""
output "Langkah berikutnya:"
output "  1. Backup database : sudo ./scripts/backup-databases.sh"
output "  2. Install panel   : sudo ./install.sh  (pilih menu 0)"
output ""
output "Konfigurasi aktif : $PATCH_ROOT/patch.conf"
print_brake 70
