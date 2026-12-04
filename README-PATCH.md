# Pterodactyl Installer — Gencipta Safe Edition (patched)

Fork ini adalah salinan [`pterodactyl-installer`](https://github.com/pterodactyl-installer/pterodactyl-installer)
v1.4.0 yang dipatch supaya **tidak mengganggu infrastruktur Gencipta API**.

Tujuan utamanya: memasang Pterodactyl Panel di server yang **sudah punya
MySQL/MariaDB, nginx, Redis, dan aplikasi lain**, tanpa:

- mengganti MySQL dengan MariaDB,
- menghapus database/user yang sudah ada,
- mengaktifkan UFW dan memblokir port aplikasi lain,
- menghapus default nginx site,
- menimpa Composer global,
- mengambil script dari internet saat instalasi berjalan.

> Ini bukan installer resmi Pterodactyl. Tetap **backup dan uji di clone/VM**
> sebelum menyentuh produksi.

---

## Perubahan utama

| Area | Upstream | Patch ini |
|---|---|---|
| Sumber script | `curl` dari GitHub raw saat runtime | 100% file lokal di repo ini |
| MySQL/MariaDB | `apt install mariadb-server` (bisa menghapus MySQL 8) | `DB_MODE=existing` → MariaDB **tidak** dipasang/disentuh |
| Guard apt | `apt-get -y install` | `apt-get -y --no-remove install` → abort kalau akan menghapus paket |
| Database | `CREATE DATABASE` / `CREATE USER` tanpa cek | cek dulu; **menolak** menimpa DB/user yang sudah ada |
| Grant | `WITH GRANT OPTION` | tanpa `WITH GRANT OPTION` |
| Firewall | prompt UFW, `ufw --force enable` | tidak menyentuh firewall (`ALLOW_FIREWALL_CHANGES=false`) |
| nginx | selalu `rm sites-enabled/default` | default dipertahankan (`REMOVE_NGINX_DEFAULT=false`) |
| Composer | timpa `/usr/local/bin/composer` | pakai yang ada, atau install ke `/usr/local/lib/pterodactyl-installer` |
| Redis | hardcode localhost:6379 | host/port/password + DB index terpisah (`3` & `4`) |
| DB host | hardcode `127.0.0.1` | bisa DB eksternal via `patch.conf` |
| Uninstall | auto-deteksi `panel`, bisa `DROP` | butuh nama DB eksplisit, cek tabel Pterodactyl, konfirmasi `DELETE` |
| Wings (RHEL) | `dnf -y remove podman runc` | tidak menghapus otomatis; abort dengan instruksi |
| Preflight | tidak ada | `./preflight.sh` + konfirmasi backup |

---

## Cara pakai (di server)

```bash
# 1. Clone repo ini
git clone https://github.com/NyxObscura/pterodactyl-installer-patch.git
cd pterodactyl-installer-patch

# 2. Siapkan konfigurasi lokal
cp patch.conf.example patch.conf
nano patch.conf          # sesuaikan DB target, Redis, dll.

# 3. Cek kondisi server (tidak mengubah apa pun)
sudo ./preflight.sh

# 4. Backup semua database + config
sudo ./scripts/backup-databases.sh

# 5. Install
sudo ./install.sh        # pilih menu 0 (panel)
```

Saat installer menanyakan konfirmasi, ketik `BACKUP-DONE`.

### Kalau DB panel mau dibuat dengan nama khusus

Di `patch.conf`:

```bash
: "${MYSQL_DB:=panel_gencipta}"
: "${MYSQL_USER:=ptero_gencipta}"
```

Atau isi lewat prompt installer. Default upstream (`panel` / `pterodactyl`)
tetap dipakai kalau tidak diubah.

### Kalau panel memakai DB server terpisah

```bash
: "${MYSQL_HOST:=10.0.0.12}"
: "${MYSQL_PORT:=3306}"
: "${MYSQL_ROOT_USER:=root}"
: "${MYSQL_ROOT_PASSWORD:=...}"
: "${ASK_DB_TARGET:=true}"
```

Pastikan user root di DB server boleh connect dari host panel, dan port 3306
dibuka **secara manual** (patch ini tidak mengubah firewall).

> Untuk password yang mengandung `$` atau karakter shell lain, gunakan kutip
> tunggal di `patch.conf`, mis. `: "${MYSQL_ROOT_PASSWORD:='p@ss$word'}"`.

---

## Konfigurasi penting (`patch.conf`)

| Variable | Default | Arti |
|---|---|---|
| `DB_MODE` | `existing` | `install-mariadb` hanya kalau benar-benar mau MariaDB |
| `MYSQL_HOST` / `MYSQL_PORT` | `127.0.0.1:3306` | target DB panel |
| `MYSQL_ROOT_PASSWORD` | kosong | kosong = auth_socket / `~/.my.cnf` |
| `PANEL_REDIS_DB` | `3` | cache panel |
| `PANEL_REDIS_SESSION_DB` | `4` | session panel |
| `ALLOW_FIREWALL_CHANGES` | `false` | biarkan `false` di server shared |
| `REMOVE_NGINX_DEFAULT` | `false` | biarkan `false` kalau API pakai default site |
| `APT_NO_REMOVE` | `true` | guardrail anti-hapus paket |
| `REQUIRE_BACKUP_CONFIRM` | `true` | minta `BACKUP-DONE` |
| `ASK_DB_TARGET` | `false` | prompt host/port DB |
| `REMOVE_PODMAN` | `false` | Wings RHEL: jangan hapus podman otomatis |
| `ALLOW_MARIADB_INSTALL` | `false` | Wings: jangan pasang MariaDB otomatis |

---

## Uninstall

```bash
sudo ./install.sh   # pilih menu 3
```

Perilaku patch:

- File panel/wings dihapus seperti upstream.
- **Database tidak dihapus otomatis.**
- Untuk menghapus DB, installer meminta nama DB secara eksplisit, memeriksa
  apakah schema benar-benar Pterodactyl (`users`, `servers`, `migrations`,
  `eggs`), lalu meminta konfirmasi `DELETE`.
- User DB hanya dihapus kalau kamu set `UNINSTALL_DB_USER` dan konfirmasi
  `DELETE`. User yang masih punya grant di database lain tidak dihapus.

Contoh:

```bash
sudo UNINSTALL_DATABASE=panel_gencipta UNINSTALL_DB_USER=ptero_gencipta ./install.sh
```

---

## Kalau installer berhenti di tengah jalan

Patch ini sengaja **fail-fast**, bukan menimpa.

- `Database 'panel' sudah ada` → ganti `MYSQL_DB` ke nama lain.
- `User database ... sudah ada` → ganti `MYSQL_USER`, atau ubah password manual.
- `apt-get ... --no-remove` abort → ada paket yang akan dihapus. Jangan paksa;
  cek `apt-get -s install <paket>` dulu.
- `Cannot connect ... as root` → perbaiki akses root DB / isi
  `MYSQL_ROOT_PASSWORD`.

---

## Struktur

```
install.sh                 # menu utama (lokal, tanpa curl)
preflight.sh               # cek kondisi server, tidak mengubah apa pun
patch.conf.example         # template konfigurasi
lib/lib.sh                 # fungsi + guardrail + preflight
installers/panel.sh        # panel (DB existing, tanpa MariaDB, nginx aman)
installers/wings.sh        # wings (tanpa hapus podman otomatis)
installers/uninstall.sh    # uninstall dengan guard DB
ui/*.sh                    # prompt interaktif
scripts/backup-databases.sh
configs/*                  # config lokal (nginx, systemd, timezone)
```

---

## Untuk next agent / maintainer

Baca [`AGENT_PROMPT.md`](AGENT_PROMPT.md) — itu handoff prompt lengkap berisi
misi, hard constraints, test matrix, dan acceptance criteria.

---

## Lisensi & atribusi

Kode asli: Copyright (C) 2018–2026 Vilhelm Prytz dan kontributor,
GPLv3. Modifikasi oleh NyxObscura. Lihat `LICENSE` dan `NOTICE`.

Karena ini karya turunan GPLv3, jika kamu mendistribusikan versi modifikasi
ini, tetap sertakan source code dan lisensi yang sama.
