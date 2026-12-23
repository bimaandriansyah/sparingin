# SparingIn di VPS (SSH) — https://sparingin.seovdetech.com

Login SSH ada di `deploy/vps/host.env` (tidak ikut Git; isi `VPS=user@server`), di bawah ditulis `USER@SERVER` · app: `/home/docker/sparingin` · dipakai bersama situs lain.
Panduan hosting lama (cPanel/FTP) ada di `DEPLOY.md`.

## Deploy harian

```bash
bash deploy/vps/deploy.sh
```

Test → build → upload yang berubah → migrate → perbarui cache. `.env` dan `storage/` di server tidak disentuh.
`--dry-run` untuk melihat perubahan tanpa mengirim.

## Pindah dari cPanel (sekali)

> 23 Des 2026: langkah 1–3 selesai. Data **tidak** dipindah; dasnet.site dibiarkan berjalan terpisah,
> jadi langkah 4 dan seterusnya tidak dijalankan.

1. **DNS** di Rumahweb: A record `sparingin` → `129.212.238.232`.
2. **Setup server** (minta password sudo; aman diulang, mis. kalau DNS tadi belum aktif):

   ```bash
   ssh -t USER@SERVER 'sudo bash ~/sparingin-setup.sh'
   ```

   Kalau `deploy/vps/server-setup.sh` diubah, kirim ulang dulu:
   `scp deploy/vps/server-setup.sh USER@SERVER:sparingin-setup.sh`
3. **Deploy pertama**: `bash deploy/vps/deploy.sh`, lalu cek situs baru (database masih kosong).
4. **Tutup situs lama** (pilih jam sepi): `bash deploy/vps/pindah-data.sh tutup`
5. **Export database** di phpMyAdmin cPanel: pilih database SparingIn → Export → Quick → SQL.
6. **Salin data**: `bash deploy/vps/pindah-data.sh salin ~/Downloads/NAMA.sql`
   (database, foto, bukti transfer, dan APP_KEY). Bandingkan jumlah data yang ditampilkan dengan yang lama.
   Kalau database baru sudah terisi data uji, tambahkan `--timpa` di akhir (dicadangkan dulu ke `~/sparingin-backup`).
7. **Cek** login admin, foto pemain, bukti transfer, link status.
8. **Alihkan alamat lama**: `bash deploy/vps/pindah-data.sh alihkan`
9. Hapus file dump dari laptop (berisi nomor HP pemain).

Batal? Sebelum langkah 8: `pindah-data.sh buka`. Sesudahnya: `batalkan`, lalu `buka`.
Setelah pindah, jangan pakai `deploy/ftp-deploy.sh` lagi. Biarkan hosting lama aktif 1–2 bulan untuk pengalihan link.

## Kalau ada masalah

- Log app: `ssh USER@SERVER 'tail -50 /home/docker/sparingin/storage/logs/laravel.log'`
- Setelah mengubah `.env`: `ssh USER@SERVER 'cd /home/docker/sparingin && php artisan optimize'`

## Database

MySQL sendiri di container Docker `sparingin_mysql` (terpisah dari `rimyn_mysql`), hanya bisa diakses dari server di
`127.0.0.1:3307`, memori dibatasi 384 MB. Data ada di volume `sparingin_mysql`: **jangan** hapus volume itu
(`docker volume rm` / `docker volume prune -a`). Password ada di `/root/sparingin-mysql.env` dan `.env` app.

- Log: `sudo docker logs --tail 30 sparingin_mysql`
- Pemakaian memori: `sudo docker stats --no-stream`
