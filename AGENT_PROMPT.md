# Handoff Prompt — Pterodactyl Installer "Gencipta Safe Edition"

Kamu adalah senior Linux/shell engineer yang melanjutkan pekerjaan pada repo ini.
Tugasmu: membuat installer Pterodactyl ini **berjalan normal dan mulus seperti
installer biasa**, tetapi **tidak boleh mengganggu Gencipta API ecosystem** yang
sudah ada di server yang sama.

Jangan menganggap patch yang sudah ada otomatis benar. Audit ulang, uji, perbaiki,
dan buktikan dengan test matrix. Jangan hanya menambah komentar.

---

## 1. Repo & baseline

- Repo kerja: `https://github.com/NyxObscura/pterodactyl-installer-patch`
- Branch: `main`
- Baseline upstream: `pterodactyl-installer` **v1.4.0** (commit `19e7e12`)
- Lisensi: GPLv3. Wajib pertahankan header, `LICENSE`, dan `NOTICE`.
- Baca dulu: `README-PATCH.md`, `NOTICE`, `patch.conf.example`, `AGENT_PROMPT.md` (file ini).

Langkah pertama:

```bash
git clone https://github.com/NyxObscura/pterodactyl-installer-patch.git
cd pterodactyl-installer-patch

git remote add upstream https://github.com/pterodactyl-installer/pterodactyl-installer.git
git fetch upstream --tags
git diff --stat upstream/v1.4.0..HEAD
git log --oneline -10
```

Pahami setiap perubahan sebelum mengubah apa pun.

---

## 2. Kondisi patch saat ini (sudah ada)

Patch yang sudah diterapkan:

- `install.sh`: semua script dijalankan dari file lokal; tidak ada
  `curl ... | bash` untuk script installer saat runtime.
- `lib/lib.sh`:
  - `DB_MODE=existing` (default) → MariaDB **tidak** dipasang/disentuh.
  - `apt-get -y --no-remove` → apt abort kalau akan menghapus paket lain.
  - `create_db` / `create_db_user` menolak menimpa DB/user yang sudah ada.
  - grant tanpa `WITH GRANT OPTION`.
  - firewall tidak disentuh (`ALLOW_FIREWALL_CHANGES=false`).
  - preflight checks (`preflight_checks`).
  - dukungan `MYSQL_HOST`, `MYSQL_PORT`, `MYSQL_SOCKET`.
- `installers/panel.sh`:
  - MariaDB hanya diinstall kalau `DB_MODE=install-mariadb`.
  - default nginx site dipertahankan.
  - Composer tidak ditimpa.
  - Redis host/port/password + DB index terpisah (`REDIS_DATABASE`,
    `REDIS_DATABASE_SESSIONS`).
  - nginx `reload` bila memungkinkan.
- `installers/wings.sh`:
  - tidak `dnf remove podman runc` otomatis.
  - MariaDB hanya kalau `ALLOW_MARIADB_INSTALL=true`.
- `installers/uninstall.sh`:
  - DB/user tidak dihapus otomatis; butuh nama eksplisit, verifikasi tabel
    Pterodactyl, konfirmasi `DELETE`, dan cek grant user di DB lain.
- Tambahan: `preflight.sh`, `scripts/backup-databases.sh`,
  `patch.conf.example`, `README-PATCH.md`, `NOTICE`.

---

## 3. Misi

Buat installer ini memenuhi dua hal sekaligus:

1. **Normal install**: user menjalankan `sudo ./install.sh`, menjawab prompt
   seperti installer Pterodactyl biasa, lalu panel benar-benar terpasang dan
   bisa diakses. Hasil akhir sama dengan install normal: `/var/www/pterodactyl`,
   nginx vhost, PHP-FPM, cron, `pteroq`, migrasi DB, admin user, SSL opsional.
2. **Zero impact ke Gencipta ecosystem**: API, database, Redis, nginx vhost,
   port, firewall, cron, systemd service, PHP CLI default, dan Composer milik
   Gencipta **tidak berubah** — kecuali penambahan resource baru milik panel.

"Tidak berubah" harus dibuktikan, bukan diasumsikan.

---

## 4. Hard constraints (jangan dilanggar)

- **Jangan** menghapus/mengganti MySQL server yang sudah ada.
- **Jangan** menjalankan `apt-get install mariadb-server` pada `DB_MODE=existing`.
- **Jangan** menghapus `--no-remove`.
- **Jangan** menghapus/menimpa database atau user yang sudah ada.
- **Jangan** memberi `WITH GRANT OPTION`.
- **Jangan** mengaktifkan UFW/firewalld.
- **Jangan** menghapus `/etc/nginx/sites-enabled/default` atau vhost lain.
- **Jangan** menimpa `/usr/local/bin/composer` atau binary global lain.
- **Jangan** mengubah `update-alternatives` untuk `php`, `mysql`, atau `node`.
- **Jangan** memasang NodeSource/Node.js untuk jalur Panel v1.
- **Jangan** mengembalikan pola `source /tmp/lib.sh` atau
  `source <(curl ...)` untuk script installer.
- **Jangan** force-push, menghapus branch, atau commit kredensial.
- **Jangan** menjalankan installer/Uji destruktif di server produksi.
  Gunakan VM/container disposable + snapshot.

Yang **boleh** (dan memang perlu) dilakukan installer:

- Menambah paket baru (PHP 8.3, nginx bila belum ada, Redis bila belum ada).
- Menambah vhost nginx baru dengan `server_name` FQDN panel.
- Menambah database + user baru khusus panel.
- Menambah baris cron root untuk `artisan schedule:run`.
- Menambah service `pteroq`.
- Reload nginx (bukan restart total bila memungkinkan).

Semua penambahan harus tidak mengubah konfigurasi/data yang sudah ada.

---

## 5. Definisi "install normal"

Pastikan alur berikut berjalan tanpa error dan tanpa intervensi manual yang aneh:

1. `sudo ./preflight.sh` → laporan kondisi server, tidak mengubah apa pun.
2. `sudo ./scripts/backup-databases.sh` → dump semua DB + config.
3. `sudo ./install.sh` → menu, pilih panel.
4. Prompt normal: versi panel, nama DB, user DB, password, timezone, email,
   akun admin, FQDN, SSL, telemetry, konfirmasi.
5. Instalasi selesai; `https://FQDN` menampilkan panel; admin bisa login.
6. `systemctl status pteroq` dan PHP-FPM sehat; `nginx -t` lolos.
7. Wings (di host terpisah) juga bisa install normal.

Kalau salah satu langkah butuh patch manual tambahan, itu bug yang harus
diperbaiki di repo, bukan di dokumentasi saja.

---

## 6. Tugas (prioritas)

### A. Audit alur install & perbaiki regresi

- Bandingkan `lib/lib.sh`, `installers/panel.sh`, `ui/panel.sh` dengan upstream
  v1.4.0. Cari perubahan yang membuat alur tidak normal.
- Perhatikan hal-hal ini:
  - `ui/panel.sh` sebelumnya me-reset `MYSQL_DB`/`MYSQL_USER`/`MYSQL_PASSWORD`;
    pastikan nilai dari `patch.conf` tetap dihormati.
  - `install_packages` memakai `eval` + brace expansion; pastikan daftar paket
    benar-benar terpasang.
  - `preflight_checks` memakai `read` hanya kalau TTY; jangan sampai
    menggantung pada eksekusi non-interaktif.
  - `PATCH_ROOT` harus benar saat script dijalankan dari direktori mana pun.
  - `INSTALL_SETTINGS` (panel → wings) harus tetap valid.
- Pastikan `bash -n` dan `shellcheck -S warning` bersih untuk semua file.

### B. Pastikan pengalaman install tetap "normal"

- Jangan mengubah urutan/isi prompt tanpa alasan kuat.
- Jangan menambah pertanyaan yang membingungkan. Preflight dan konfirmasi
  backup boleh ada, tapi harus jelas dan bisa dilewati (`SKIP`/env).
- Panel v1 adalah jalur utama. Jangan merusak dukungan v2, tapi jangan
  mengaktifkan NodeSource untuk v1.
- Pastikan `DB_MODE=existing` benar-benar memakai MySQL/MariaDB yang ada
  (termasuk auth_socket root dan MySQL 8).
- Pastikan `artisan p:environment:database` memakai `MYSQL_HOST`/`MYSQL_PORT`
  yang benar.
- Pastikan `REDIS_DATABASE` dan `REDIS_DATABASE_SESSIONS` benar-benar tertulis
  di `.env` dan tidak bertabrakan dengan Redis aplikasi lain.

### C. Tambah mode dry-run + test harness

Tambahkan mekanisme yang memungkinkan verifikasi tanpa merusak server:

- `DRY_RUN=true` yang:
  - menampilkan rencana `apt-get -s install ...`,
  - menampilkan SQL yang akan dijalankan (`CREATE DATABASE`, `CREATE USER`,
    `GRANT`) tanpa mengeksekusi,
  - menampilkan file nginx/service yang akan ditulis,
  - tidak mengubah sistem.
- Test script (mis. `tests/run-tests.sh`) yang minimal mengecek:
  - `bash -n` semua script,
  - `shellcheck`,
  - resolusi `PATCH_ROOT`,
  - preflight gagal dengan pesan jelas saat DB tidak bisa diakses,
  - `patch.conf` tidak ikut ter-commit / tidak berisi kredensial,
  - tidak ada referensi `curl ... | bash` untuk script installer.

Kalau memungkinkan, tambahkan uji integrasi di VM/container disposable
(Ubuntu 24.04 + MySQL 8 + nginx + dummy app) dan dokumentasikan hasilnya.

### D. Isolasi shared services (ini bagian paling penting)

Tambahkan/rapikan preflight dan logic agar:

- **Web server**: kalau port 80/443 dipegang Apache atau web server lain,
  jangan asal pasang nginx dan rebut port. Abort dengan instruksi (atau
  sediakan opsi reverse proxy/port alternatif yang eksplisit).
- **PHP CLI**: catat `update-alternatives --query php` sebelum instalasi.
  Pastikan instalasi PHP 8.3 tidak mengubah default `php` yang dipakai API.
  Kalau berubah, restore.
- **MySQL/MariaDB**: pastikan `DB_MODE=existing` tidak memicu instalasi
  `mariadb-server`, tidak mengubah `bind-address`, tidak restart service DB,
  dan tidak menyentuh database lain.
- **Redis**: kalau Redis sudah ada, jangan install ulang/restart. Pakai DB
  index terpisah. Kalau belum ada, install baru dan pastikan tidak bentrok.
- **nginx**: hanya tambah vhost `pterodactyl.conf`; jangan hapus default,
  jangan ubah vhost lain, dan gunakan `reload` dengan fallback restart.
- **Composer**: pakai yang ada; kalau install, ke path terpisah.
- **Cron**: pertahankan isi crontab yang sudah ada; jangan duplikasi.
- **Firewall**: tidak boleh ada perubahan sama sekali secara default.

### E. Wings

- Pastikan install Wings di host terpisah tetap normal.
- Jangan hapus podman/runc otomatis; kalau bentrok, abort dengan instruksi.
- Jangan pasang MariaDB otomatis di host Wings.
- Pastikan `configure_mysql` memilih service/config yang benar
  (`mysql` vs `mariadb`).
- Pastikan Docker/port 8080/2022 tidak bentrok dengan layanan Gencipta.

### F. Uninstall

- Jangan pernah `DROP DATABASE`/`DROP USER` tanpa nama eksplisit.
- Verifikasi schema benar-benar Pterodactyl sebelum drop.
- Jangan hapus user yang masih punya grant di DB lain.
- Jangan hapus sertifikat/vhost yang masih dipakai aplikasi lain.
- Pastikan uninstall panel tidak menghapus Wings atau container Docker bersama.

### G. Dokumentasi

- Update `README-PATCH.md` dengan alur normal, config, dan troubleshooting.
- Dokumentasikan perbedaan perilaku vs upstream.
- Tambahkan contoh `patch.conf` untuk skenario:
  - panel + MySQL 8 lokal + Gencipta API di host yang sama,
  - panel + DB eksternal,
  - Wings di host terpisah.
- Jangan menaruh password asli di repo.

---

## 7. Test matrix & acceptance criteria

Uji di VM/container disposable. Jangan klaim lulus tanpa bukti.

| Skenario | Yang harus dibuktikan |
|---|---|
| Ubuntu 24.04 + MySQL 8 + nginx + dummy app DB + UFW inactive | `mysql-server` tetap terpasang & jalan; `mariadb-server` tidak terpasang; DB dummy utuh; UFW tetap inactive; default nginx site tetap ada; vhost dummy tetap valid; Composer lama utuh; `php` alternative tidak berubah; panel baru jalan |
| Re-run installer dengan DB/user panel yang sudah ada | Gagal dengan pesan jelas; tidak ada data yang ditimpa |
| DB_MODE=existing tetapi DB tidak bisa diakses | Preflight/install berhenti sebelum mengubah paket |
| Port 80/443 dipakai Apache | Installer abort dengan instruksi, tidak merebut port |
| Redis sudah ada | Redis tidak diinstall ulang/restart; panel memakai DB index terpisah |
| Uninstall panel | File panel terhapus; DB/user tidak terhapus tanpa konfirmasi; vhost lain aman |
| Wings di host terpisah | Wings terpasang; tidak ada MariaDB/podman removal otomatis |
| `DRY_RUN=true` | Tidak ada perubahan sistem; rencana tampil jelas |

Verifikasi tambahan:

- `nginx -t` sukses sebelum dan sesudah install.
- `curl` ke aplikasi dummy Gencipta tetap 200 setelah install.
- `mysql -e "SHOW DATABASES"` sebelum/sesudah: hanya bertambah DB panel.
- `iptables-save`/`ufw status` sebelum/sesudah: tidak berubah.
- `update-alternatives --query php` sebelum/sesudah: tidak berubah.
- `dpkg -l | grep -E 'mysql|mariadb'` sebelum/sesudah: MySQL tidak hilang.

---

## 8. Cara testing yang aman

- Gunakan VM/container disposable, snapshot sebelum install.
- Jangan pernah uji di server produksi Gencipta.
- Untuk simulasi paket: `apt-get -s --no-remove install <paket>`.
- Untuk simulasi SQL: jalankan `DRY_RUN=true` atau log query tanpa eksekusi.
- Kalau tidak punya VM, minimal lakukan static analysis + unit test fungsi
  tanpa menyentuh sistem, dan **nyatakan keterbatasannya** di laporan.
- Jangan menghapus snapshot/VM sebelum laporan selesai.

---

## 9. Yang dilarang

- Mengubah data/kredensial Gencipta.
- Menjalankan `DROP`, `TRUNCATE`, `DELETE`, `rm -rf`, `apt purge`, atau
  `dnf remove` terhadap resource yang tidak jelas milik panel.
- Menonaktifkan guardrail (`--no-remove`, cek DB existing, konfirmasi uninstall)
  hanya supaya install "cepat selesai".
- Mengambil ulang script dari upstream saat runtime.
- Menyembunyikan error dengan `|| true` pada operasi destruktif.
- Commit `patch.conf` berisi password.

---

## 10. Deliverables & git workflow

- Commit kecil dan jelas. Jangan satu commit raksasa.
- Branch: `main`. Jangan force-push.
- Sebelum push: `bash -n`, `shellcheck -S warning`, dan test harness lulus.
- Update `CHANGELOG.md` atau tambahkan `CHANGELOG-PATCH.md`.
- File yang diharapkan setelah selesai:
  - installer yang bisa dijalankan normal,
  - `DRY_RUN` / test harness,
  - dokumentasi update,
  - laporan test matrix.

---

## 11. Format laporan akhir

Tulis laporan dengan struktur:

1. **Ringkasan** — apa yang diubah dan kenapa.
2. **Bukti zero-impact** — tabel before/after (paket DB, DB list, UFW,
   nginx default, PHP alternative, Composer, response API dummy).
3. **Hasil install normal** — langkah, screenshot/log ringkas, status service.
4. **Test matrix** — skenario, hasil, bukti.
5. **Risiko tersisa** — hal yang belum bisa dijamin.
6. **Cara rollback** — langkah restore dari snapshot/backup.

Jangan menulis "sudah aman" tanpa bukti before/after.

---

## 12. Start here

```bash
git clone https://github.com/NyxObscura/pterodactyl-installer-patch.git
cd pterodactyl-installer-patch
git remote add upstream https://github.com/pterodactyl-installer/pterodactyl-installer.git
git fetch upstream --tags

cp patch.conf.example patch.conf
# edit patch.conf sesuai server

bash -n install.sh preflight.sh lib/lib.sh installers/panel.sh
shellcheck -S warning install.sh preflight.sh lib/lib.sh installers/panel.sh

sudo ./preflight.sh
```

Setelah paham kondisi repo, baru mulai perubahan. Jangan lompat ke instalasi
penuh sebelum preflight, backup, dan dry-run beres.
