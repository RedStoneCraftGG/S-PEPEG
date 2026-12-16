# LAPORAN ANALISIS TEKNIS DAN TEMUAN KEAMANAN
# INSTALLER VPN CCTV BGN

**Jenis pemeriksaan:** Analisis statis script dan pengujian perilaku instalasi  
**Tanggal pemeriksaan:** 16 Desember 2026  
**Lingkungan pengujian:** Ubuntu 24.04 LTS melalui Windows Subsystem for Linux (WSL)  
**Objek utama:** Installer `setup-linux`  
**Status pengujian:** Proses instalasi sebagian berhasil, enrollment ditolak oleh server dengan HTTP 403  
**Sifat dokumen:** Dokumentasi teknis independen

---

# 1. Ringkasan Eksekutif

Pemeriksaan ini dilakukan untuk memahami mekanisme kerja installer VPN CCTV yang tersedia melalui endpoint:

`https://vpn-cctv.bgn.go.id/setup-linux`

Pemeriksaan mencakup pembacaan kode sumber installer, identifikasi perubahan konfigurasi sistem yang dilakukan, serta pengujian langsung dalam lingkungan Ubuntu 24.04 LTS melalui Windows Subsystem for Linux (WSL).

Hasil pemeriksaan menunjukkan bahwa installer tidak hanya bertugas memasang perangkat lunak VPN. Installer juga melakukan sejumlah konfigurasi administratif pada sistem operasi, antara lain:

1. Memasang OpenSSH Server apabila belum tersedia.
2. Mengaktifkan layanan SSH.
3. Menambahkan public key administrator berlabel `bgn-infra` ke akun root.
4. Mengubah kebijakan autentikasi root SSH apabila ditemukan konfigurasi tertentu.
5. Memasang Tailscale versi 1.106.5.
6. Mengirimkan identitas perangkat ke endpoint enrollment.
7. Mengunduh dan memasang sertifikat DERP ke dalam penyimpanan sertifikat tepercaya sistem.
8. Mengubah resolusi nama host melalui berkas `/etc/hosts`.
9. Menghubungkan perangkat ke server koordinasi VPN khusus setelah proses enrollment berhasil.

Pengujian menggunakan identitas uji menghasilkan respons HTTP 403 ketika mengakses endpoint enrollment. Dengan demikian, proses pengujian tidak mencapai tahap konfigurasi koneksi VPN, pemasangan sertifikat DERP, maupun sinkronisasi status enrollment.

Namun, sebelum penolakan tersebut terjadi, installer telah berhasil memasang OpenSSH Server, menambahkan public key administrator, dan memasang Tailscale.

Hal ini menunjukkan bahwa sebagian perubahan administratif dilakukan sebelum keberhasilan enrollment dipastikan.

Temuan paling penting dalam pemeriksaan ini adalah adanya mekanisme akses SSH berbasis public key ke akun root yang dikonfigurasi secara otomatis oleh installer. Mekanisme tersebut berpotensi memberikan akses administratif jarak jauh kepada pemegang private key yang bersesuaian apabila layanan SSH dapat dijangkau.

Pemeriksaan ini tidak membuktikan bahwa akses tersebut telah digunakan oleh pihak tertentu, bahwa sistem telah disusupi, atau bahwa terdapat tindakan akses tanpa izin.

---

# 2. Latar Belakang

Installer VPN CCTV merupakan script berbasis Linux yang digunakan untuk mempersiapkan perangkat agar dapat bergabung ke jaringan VPN yang dikelola melalui infrastruktur koordinasi khusus.

Installer diperoleh melalui endpoint publik `vpn-cctv.bgn.go.id`, dengan perintah instalasi yang menggunakan Bash:

`wget -O- https://vpn-cctv.bgn.go.id/setup-linux | sudo bash`

Script meminta dua informasi dari pengguna, yaitu:

- ID SPPG.
- Alamat email Kepala SPPG.

Kedua informasi tersebut kemudian dikirimkan ke endpoint enrollment untuk memperoleh konfigurasi koneksi VPN.

Pemeriksaan dilakukan karena script tersebut memiliki akses administratif terhadap sistem yang menjalankannya. Oleh sebab itu, penting untuk mengetahui perubahan apa saja yang dilakukan, informasi apa yang dikirimkan, dan bagaimana sistem menangani kegagalan proses instalasi.

---

# 3. Ruang Lingkup Pemeriksaan

Pemeriksaan dibatasi pada tiga kelompok utama.

## 3.1 Analisis statis script

Analisis dilakukan terhadap kode sumber `setup-linux` untuk mengidentifikasi:

- Fungsi dan urutan proses instalasi.
- Endpoint komunikasi yang digunakan.
- Paket perangkat lunak yang dipasang.
- Perubahan konfigurasi sistem.
- Mekanisme autentikasi dan enrollment.
- Mekanisme uninstall.
- Potensi kelemahan implementasi.

## 3.2 Pengujian perilaku instalasi

Script dijalankan dalam lingkungan Ubuntu 24.04 LTS melalui WSL.

Pengujian bertujuan mengamati:

- Paket yang dipasang.
- Layanan sistem yang diaktifkan.
- Perubahan pada konfigurasi SSH.
- Penambahan public key.
- Status pemasangan Tailscale.
- Respons server terhadap permintaan enrollment.

## 3.3 Penelusuran informasi publik

Penelusuran tambahan dilakukan untuk mengetahui apakah terdapat komponen lain yang berkaitan dengan distribusi VPN dan pengelolaan CCTV.

Penelusuran ini mencakup informasi publik dan dokumentasi pihak ketiga. Informasi tersebut tidak diperlakukan sebagai bukti langsung mengenai implementasi backend atau konfigurasi produksi BGN.

## 3.4 Batasan pemeriksaan

Pemeriksaan tidak mencakup:

- Pengujian penetrasi terhadap server produksi.
- Pemindaian port atau jaringan internal.
- Akses ke database atau akun administratif.
- Pengujian autentikasi terhadap identitas SPPG sebenarnya.
- Pemeriksaan source code backend.
- Verifikasi kepemilikan private key administrator.
- Pembuktian adanya akses jarak jauh yang benar-benar dilakukan.

---

# 4. Analisis Mekanisme Kerja Installer

## 4.1 Pengambilan script

Installer tersedia melalui:

`https://vpn-cctv.bgn.go.id/setup-linux`

Script diunduh dan diteruskan langsung ke Bash dengan hak akses root.

Penggunaan pola tersebut membuat seluruh perintah di dalam script dapat dijalankan dengan hak administratif.

Konsekuensinya, setiap perubahan yang dilakukan installer memiliki kewenangan untuk memodifikasi konfigurasi sistem, memasang paket, mengaktifkan layanan, dan mengubah berkas milik root.

**Catatan keamanan:**

Menjalankan script jarak jauh secara langsung menggunakan hak root memiliki risiko apabila sumber script berubah, terjadi kesalahan distribusi, atau terdapat perubahan yang tidak diinginkan.

Praktik yang lebih transparan adalah mengunduh script terlebih dahulu, memeriksa isinya, memverifikasi integritasnya, kemudian menjalankannya.

## 4.2 Pengumpulan identitas perangkat

Installer meminta:

- `SITE_ID`
- `EMAIL`

Nilai tersebut dibersihkan dari karakter carriage return dan spasi di bagian awal maupun akhir.

Keduanya kemudian dimasukkan ke dalam objek JSON dan dikirim melalui HTTP POST ke:

`https://vpn-cctv.bgn.go.id/enroll`

Berdasarkan script, server diharapkan memberikan tiga informasi:

- `login_server`
- `auth_key`
- `gateway_ip`

Script melakukan pemeriksaan apakah ketiga nilai yang diperlukan tersedia sebelum melanjutkan proses.

**Catatan:**

Validasi apakah identitas tersebut benar-benar terdaftar atau berhak mengikuti program dilakukan oleh server. Script lokal hanya memeriksa apakah input tidak kosong.

## 4.3 Instalasi OpenSSH Server

Installer memeriksa keberadaan program `sshd`.

Apabila tidak ditemukan, installer akan memasang OpenSSH Server menggunakan APT pada sistem berbasis Debian/Ubuntu.

Setelah pemasangan, installer:

1. Menghasilkan host key SSH jika diperlukan.
2. Mengaktifkan layanan SSH.
3. Menambahkan public key administrator.
4. Memeriksa konfigurasi `PermitRootLogin`.
5. Melakukan restart layanan SSH apabila konfigurasi tersebut diubah.

Hal ini berarti pemasangan OpenSSH merupakan bagian dari proses utama installer, bukan sekadar fitur tambahan yang ditawarkan secara opsional.

### Perubahan kebijakan autentikasi root

Installer mencari konfigurasi:

`PermitRootLogin no`

Jika ditemukan, konfigurasi tersebut diganti menjadi:

`PermitRootLogin prohibit-password`

Konfigurasi `prohibit-password` mengizinkan autentikasi root menggunakan metode tertentu seperti public key, tetapi menolak autentikasi root menggunakan password.

Dengan demikian, perubahan tersebut membuka kemungkinan autentikasi root melalui public key.

Perlu diperhatikan bahwa perubahan ini tidak otomatis membuktikan akses jarak jauh dapat dilakukan. Akses tetap bergantung pada keterjangkauan jaringan, konfigurasi SSH lainnya, dan kepemilikan private key yang sesuai.

## 4.4 Penambahan public key administrator

Script memiliki sebuah public key RSA yang diberi label:

`bgn-infra`

Public key tersebut ditambahkan ke:

`/root/.ssh/authorized_keys`

Script juga mengatur izin direktori dan berkas:

- Direktori `/root/.ssh` menggunakan izin 700.
- Berkas `authorized_keys` menggunakan izin 600.

Sebelum menambahkan key, script memeriksa apakah bagian blob public key sudah terdapat dalam berkas tersebut untuk menghindari penambahan duplikat.

### Dampak keamanan

Public key di dalam `authorized_keys` merupakan mekanisme yang memungkinkan pemegang private key pasangannya melakukan autentikasi tanpa memasukkan password akun.

Karena key ditempatkan pada akun root, akses yang berhasil melalui key tersebut berpotensi memperoleh hak administratif tertinggi pada sistem.

Temuan ini penting karena installer menambahkan key tersebut secara otomatis, tanpa meminta persetujuan terpisah dari pengguna.

Namun, pemeriksaan ini hanya membuktikan bahwa mekanisme autentikasi tersebut dikonfigurasi. Pemeriksaan tidak membuktikan siapa pemegang private key, apakah key masih aktif, atau apakah akses pernah digunakan.

## 4.5 Instalasi Tailscale

Installer memasang Tailscale versi:

`1.106.5`

Instalasi dilakukan menggunakan script resmi Tailscale dan dilanjutkan dengan pemasangan paket melalui repositori Tailscale.

Parameter versi ditentukan secara eksplisit melalui variabel:

`TAILSCALE_VERSION=1.106.5`

Dengan demikian, installer tidak sekadar memasang versi terbaru yang tersedia, tetapi menentukan versi tertentu.

Paket tambahan yang diperlukan juga dipasang melalui APT.

## 4.6 Enrollment dan server koordinasi khusus

Setelah instalasi Tailscale, script mengirimkan identitas perangkat ke endpoint enrollment.

Apabila server memberikan respons yang sesuai, script mengambil:

- Alamat server koordinasi.
- Authentication key.
- Alamat IP gateway.

Informasi tersebut digunakan untuk menjalankan perintah `tailscale up`.

Parameter yang digunakan meliputi:

- `--login-server`
- `--auth-key`
- `--hostname`
- `--accept-routes=false`
- `--accept-dns=false`
- `--reset`

Penggunaan `--login-server` menunjukkan bahwa perangkat diarahkan ke server koordinasi yang ditentukan, bukan selalu menggunakan layanan koordinasi publik bawaan Tailscale.

Sementara itu:

- `--accept-routes=false` menonaktifkan penerimaan advertised subnet routes.
- `--accept-dns=false` menonaktifkan penerimaan pengaturan DNS dari jaringan tersebut.
- `--reset` meminta Tailscale mengatur ulang konfigurasi koneksi sebelumnya sesuai perilaku perintah tersebut.

Hal ini memperlihatkan bahwa perangkat dirancang untuk menjadi bagian dari jaringan VPN dengan konfigurasi yang dikelola secara terpusat.

## 4.7 Perubahan resolusi nama host

Installer menggunakan alamat IP gateway yang diberikan server untuk menambahkan pemetaan nama host:

`argus-core-sipgn.bgn.go.id`

Pemetaan tersebut dimasukkan ke:

`/etc/hosts`

Sebelum menambahkan entri baru, script menghapus baris yang telah memuat nama host tersebut.

Perubahan ini membuat sistem menggunakan alamat IP yang ditentukan secara lokal ketika melakukan resolusi nama host tersebut.

## 4.8 Pemasangan sertifikat DERP

Installer mengunduh sertifikat dari:

`https://vpn-cctv.bgn.go.id/enroll/{SITE_ID}/derp.crt`

Sertifikat disimpan sementara di `/tmp`, kemudian disalin ke:

`/usr/local/share/ca-certificates/headscale-derp.crt`

Setelah itu, installer menjalankan:

`update-ca-certificates`

Layanan Tailscale juga dapat direstart setelah proses pemasangan sertifikat.

### Catatan keamanan

Pemeriksaan sertifikat di dalam script hanya memastikan adanya teks:

`BEGIN CERTIFICATE`

Tidak terlihat pemeriksaan fingerprint sertifikat atau validasi identitas sertifikat secara eksplisit sebelum sertifikat dimasukkan ke trust store sistem.

Pemeriksaan tersebut belum cukup untuk membuktikan sertifikat yang diterima merupakan sertifikat yang benar-benar dimaksudkan oleh pengelola.

Disarankan agar installer memverifikasi fingerprint atau mekanisme autentikasi sertifikat lain yang kuat sebelum memasangnya sebagai sertifikat tepercaya.

## 4.9 Sinkronisasi enrollment

Setelah koneksi VPN berhasil, installer menunggu hingga perangkat memperoleh alamat IPv4 dari Tailscale.

Selanjutnya, installer mengirim permintaan sinkronisasi ke:

`https://vpn-cctv.bgn.go.id/enroll/{SITE_ID}/sync`

Permintaan dilakukan secara berulang hingga server memberikan status:

`enrolled`

Apabila status tersebut tidak diperoleh dalam batas waktu yang ditentukan, installer menghentikan proses dengan pesan kegagalan.

---

# 5. Analisis Mekanisme Uninstall

Script menyediakan opsi:

`--uninstall`

Namun, terdapat beberapa hal yang perlu diperhatikan.

## 5.1 Penghapusan data Tailscale

Fungsi uninstall awal menghentikan layanan Tailscale, menonaktifkan layanan, dan menghapus direktori:

`/var/lib/tailscale`

Terdapat pula implementasi uninstall lain yang melakukan logout, menghentikan daemon, dan menghapus berkas:

`/var/lib/tailscale/tailscaled.state`

## 5.2 Definisi fungsi yang berulang

Dalam script ditemukan dua definisi fungsi dengan nama yang sama:

`uninstall_tailscale()`

Selain itu, terdapat pemeriksaan argumen `--uninstall` sebelum definisi fungsi kedua.

Karena script memanggil fungsi uninstall dan keluar lebih awal ketika argumen tersebut diberikan, implementasi fungsi pertama yang digunakan dalam jalur tersebut adalah fungsi yang telah didefinisikan sebelumnya.

Akibatnya, fungsi uninstall kedua dan pemeriksaan argumen yang berada setelahnya tidak menjadi jalur utama yang dijalankan ketika `--uninstall` diberikan.

Hal ini menunjukkan adanya inkonsistensi implementasi yang perlu diperbaiki.

## 5.3 Perubahan yang tidak dikembalikan

Mekanisme uninstall tidak terlihat menghapus seluruh perubahan yang dilakukan selama instalasi.

Beberapa perubahan yang tidak ditangani secara eksplisit oleh fungsi uninstall awal antara lain:

- OpenSSH Server.
- Public key `bgn-infra` di `/root/.ssh/authorized_keys`.
- Perubahan konfigurasi `PermitRootLogin`.
- Sertifikat `headscale-derp.crt`.
- Entri host `argus-core-sipgn.bgn.go.id` di `/etc/hosts`.
- Paket dan konfigurasi tambahan yang dipasang.

Dengan demikian, menjalankan uninstall tidak dapat diasumsikan mengembalikan sistem ke kondisi sebelum installer dijalankan.

---

# 6. Hasil Pengujian pada Ubuntu 24.04 WSL

## 6.1 Lingkungan pengujian

Pengujian dilakukan pada:

| Komponen | Informasi |
|---|---|
| Sistem operasi | Ubuntu 24.04 LTS |
| Platform | Windows Subsystem for Linux |
| Hostname | HYPEAMD |
| Arsitektur paket | AMD64 |
| Pengguna Linux | redstone |

Pengujian menggunakan nilai identitas uji yang bukan identitas operasional SPPG.

## 6.2 Pengambilan installer

Installer berhasil diunduh dari endpoint:

`https://vpn-cctv.bgn.go.id/setup-linux`

Log menunjukkan respons HTTP 200 OK dengan ukuran file 15.802 byte pada saat pengujian.

Hal ini membuktikan endpoint installer dapat diakses dan memberikan konten script pada waktu pengujian tersebut.

## 6.3 Instalasi OpenSSH

APT melaporkan hasil:

- 5 paket baru dipasang.
- 5 paket diperbarui.
- Tidak ada paket yang dihapus.
- Tambahan penggunaan disk sekitar 6.863 kB.

Paket utama yang dipasang adalah OpenSSH Server beserta dependensinya.

Host key SSH RSA, ECDSA, dan ED25519 juga berhasil dibuat.

Setelah itu, log menunjukkan:

`Pubkey bgn-infra dipasang di /root/.ssh/authorized_keys.`

Dengan demikian, penambahan public key administrator terbukti terjadi dalam pengujian.

## 6.4 Instalasi Tailscale

Tailscale berhasil dipasang dengan versi 1.106.5.

APT melaporkan:

- 10 paket baru dipasang.
- Tidak ada paket yang diperbarui pada tahap ini.
- Tambahan penggunaan disk sekitar 83,4 MB.

Paket tersebut mencakup Tailscale dan dependensi jaringan seperti iptables dan nftables.

## 6.5 Kegagalan enrollment

Setelah instalasi Tailscale selesai, script mengirim permintaan enrollment.

Server memberikan respons:

`HTTP 403 Forbidden`

Installer kemudian menampilkan pesan bahwa enrollment ditolak dan meminta pengguna memastikan status pendaftaran piloting serta kebenaran ID dan email.

Karena enrollment gagal, tahapan berikut tidak dijalankan:

1. Penambahan pemetaan host Argus ke `/etc/hosts`.
2. Pengunduhan sertifikat DERP.
3. Koneksi ke server koordinasi melalui `tailscale up`.
4. Penantian alamat IP VPN.
5. Sinkronisasi hingga status enrolled.

Respons HTTP 403 tidak menjelaskan secara pasti alasan penolakan. Tidak dapat dipastikan apakah penolakan disebabkan identitas tidak terdaftar, status piloting, kebijakan server, atau alasan lainnya.

## 6.6 Status layanan SSH

Pemeriksaan layanan menunjukkan bahwa SSH sempat berjalan dan mendengarkan pada:

- `0.0.0.0:22`
- `[::]:22`

Hal tersebut menunjukkan layanan SSH menerima koneksi pada seluruh antarmuka IPv4 dan IPv6 yang tersedia di lingkungan pengujian saat pemeriksaan dilakukan.

Konfigurasi efektif SSH yang diperiksa menunjukkan:

- `PermitRootLogin without-password`
- `PubkeyAuthentication yes`
- `PasswordAuthentication yes`

Nilai `without-password` merupakan nama lama atau alias untuk kebijakan yang dikenal sebagai `prohibit-password`.

Akun root juga dilaporkan dalam keadaan terkunci untuk autentikasi password.

Percobaan login root menggunakan password gagal. Namun, pengujian tersebut tidak membuktikan autentikasi public key gagal, karena autentikasi key tidak diuji dengan private key yang bersesuaian.

## 6.7 Status Tailscale

Setelah enrollment ditolak, pemeriksaan status Tailscale menunjukkan:

- Layanan `tailscaled` berjalan.
- Backend berada pada status `NeedsLogin`.
- Perintah `tailscale status` melaporkan perangkat belum login.

Dengan demikian, Tailscale telah terpasang, tetapi perangkat belum berhasil bergabung ke jaringan VPN.

---

# 7. Temuan Mengenai Repositori dan Sumber Paket

Log instalasi memperlihatkan penggunaan beberapa sumber distribusi paket.

Sumber yang terlihat meliputi:

1. `cdn.repo.cloudeka.id/ubuntu`
2. `archive.ubuntu.com/ubuntu`
3. `security.ubuntu.com/ubuntu`
4. `pkgs.tailscale.com`

Sumber Cloudeka digunakan sebagai mirror paket Ubuntu dalam lingkungan pengujian. Repositori resmi Ubuntu dan repositori resmi Tailscale juga digunakan.

Pada pengujian, paket OpenSSH dan beberapa dependensi Tailscale diambil dari mirror Cloudeka. Sementara itu, paket Tailscale diambil dari repositori resmi Tailscale.

### 7.1 Batasan interpretasi

Keberadaan alamat repositori pada log tidak dengan sendirinya membuktikan adanya kebocoran repositori privat BGN.

Dalam bahan yang diperiksa, belum ditemukan bukti langsung mengenai:

- URL Git privat milik BGN.
- Kredensial repositori internal.
- Token akses repositori privat.
- Konfigurasi autentikasi repositori internal.

Karena itu, temuan ini sebaiknya dicatat sebagai identifikasi sumber paket yang digunakan selama instalasi, bukan sebagai bukti kebocoran repositori privat.

### 7.2 Insiden Hash Sum mismatch

Dalam pengujian sebelumnya, APT sempat mengalami ketidaksesuaian checksum ketika mengunduh paket `openssh-client` dari mirror Cloudeka.

APT menolak paket tersebut karena hash yang diterima tidak sesuai dengan hash yang diharapkan.

Kondisi tersebut merupakan mekanisme perlindungan integritas paket yang bekerja sebagaimana mestinya.

Salah satu kemungkinan penyebab adalah cache mirror atau sinkronisasi repositori yang belum konsisten. Namun, penyebab pastinya belum dibuktikan.

Pemeriksaan ini tidak menyarankan untuk menonaktifkan pemeriksaan checksum APT atau melewati verifikasi integritas paket.

---

# 8. Penelusuran Komponen CCTV Tambahan

Selain installer VPN, penelusuran informasi publik menemukan referensi pihak ketiga terhadap komponen CCTV Agent dan portal pengelolaan CCTV.

Informasi yang ditemukan mengindikasikan adanya pemisahan fungsi antara konektivitas VPN dan perangkat lunak pengelolaan CCTV.

Secara konseptual, arsitektur yang mungkin digunakan adalah:

1. Perangkat kamera, DVR, atau NVR berada di lokasi SPPG.
2. Sebuah perangkat gateway atau Mini PC menjalankan komponen VPN.
3. CCTV Agent menangani integrasi atau komunikasi CCTV.
4. Infrastruktur pusat menyediakan layanan koordinasi dan pengelolaan.

Namun, diagram tersebut merupakan rekonstruksi konseptual berdasarkan script VPN dan informasi publik pihak ketiga, bukan hasil pemeriksaan sistem produksi.

### 8.1 Installer Windows

Dalam pemeriksaan `setup-linux`, tidak ditemukan implementasi installer Windows.

Penelusuran informasi publik yang dilakukan juga belum menghasilkan bukti yang cukup untuk memastikan keberadaan installer Windows resmi.

Oleh sebab itu, status dukungan instalasi Windows dinyatakan belum diketahui.

Tidak dapat disimpulkan bahwa installer Windows tidak tersedia hanya karena belum ditemukan dalam pemeriksaan ini.

---

# 9. Daftar Temuan dan Tingkat Perhatian

Penilaian berikut merupakan prioritas pemeriksaan teknis, bukan hasil pengukuran tingkat eksploitabilitas atau penetapan tingkat keparahan resmi.

| ID | Temuan | Prioritas perhatian |
|---|---|---|
| F-01 | Public key administrator ditambahkan ke akun root secara otomatis | Tinggi |
| F-02 | SSH Server diaktifkan sebelum enrollment berhasil | Tinggi |
| F-03 | Perubahan sistem tidak seluruhnya dikembalikan saat uninstall | Tinggi |
| F-04 | Sertifikat DERP dipasang tanpa verifikasi fingerprint eksplisit dalam script | Tinggi |
| F-05 | Definisi fungsi uninstall berulang dan alur uninstall tidak konsisten | Sedang |
| F-06 | Script menggunakan array Bash meskipun shebang menyatakan `/bin/sh` | Sedang |
| F-07 | Installer menggunakan endpoint koordinasi VPN khusus | Informasional |
| F-08 | Sumber paket dapat diidentifikasi melalui log APT | Informasional |

## 9.1 F-01: Public key administrator pada akun root

**Bukti:** Fungsi `install_admin_pubkey()`.

**Pengamatan:** Script menambahkan public key berlabel `bgn-infra` ke `/root/.ssh/authorized_keys`.

**Dampak potensial:** Pemegang private key yang sesuai dapat memperoleh akses SSH sebagai root apabila layanan dapat dijangkau dan konfigurasi lain mengizinkan.

**Rekomendasi:** Jelaskan pemilik key, tujuan penggunaannya, kebijakan rotasi, pembatasan akses, dan prosedur pencabutan.

## 9.2 F-02: SSH diaktifkan sebelum enrollment

**Bukti:** Urutan fungsi utama installer.

**Pengamatan:** `ensure_openssh` dijalankan sebelum `enroll`.

**Dampak potensial:** Layanan SSH dan public key administrator dapat sudah terpasang meskipun perangkat belum berhasil didaftarkan.

**Rekomendasi:** Pertimbangkan untuk menunda aktivasi akses administratif hingga enrollment dan otorisasi perangkat berhasil, atau menyediakan persetujuan terpisah.

## 9.3 F-03: Tidak ada rollback menyeluruh

**Bukti:** Fungsi uninstall dan urutan perubahan sistem.

**Pengamatan:** Penghapusan berfokus pada data Tailscale dan tidak mengembalikan semua perubahan yang dibuat installer.

**Dampak potensial:** Pengguna dapat mengira sistem telah kembali ke kondisi awal, padahal konfigurasi SSH atau sertifikat tambahan masih tertinggal.

**Rekomendasi:** Sediakan mekanisme rollback yang terdokumentasi dan dapat diverifikasi.

## 9.4 F-04: Validasi sertifikat DERP

**Bukti:** Fungsi `trust_derp_cert()`.

**Pengamatan:** Validasi hanya mencari penanda `BEGIN CERTIFICATE`.

**Dampak potensial:** Pemeriksaan tersebut tidak membuktikan sertifikat berasal dari pihak yang semestinya.

**Rekomendasi:** Verifikasi fingerprint atau identitas sertifikat melalui kanal tepercaya sebelum memasukkannya ke trust store.

## 9.5 F-05: Implementasi uninstall tidak konsisten

**Bukti:** Dua definisi `uninstall_tailscale()`.

**Pengamatan:** Terdapat fungsi dengan nama sama dan pemeriksaan argumen yang berulang.

**Dampak potensial:** Perilaku uninstall dapat membingungkan dan tidak sesuai dengan maksud implementasi terakhir yang ditulis.

**Rekomendasi:** Gunakan satu implementasi fungsi uninstall dan satu jalur pemrosesan argumen.

## 9.6 F-06: Ketidaksesuaian shebang dan sintaks

**Bukti:** Baris awal script dan deklarasi array `ADMIN_PUBKEYS`.

**Pengamatan:** Script menyatakan menggunakan `/bin/sh`, tetapi menggunakan sintaks array Bash.

**Dampak potensial:** Script dapat gagal jika dieksekusi langsung melalui shell POSIX seperti Dash.

**Rekomendasi:** Gunakan shebang Bash secara konsisten atau ubah implementasi agar kompatibel dengan POSIX shell.

---

# 10. Rekomendasi Perbaikan

Berdasarkan temuan di atas, beberapa perbaikan yang disarankan adalah:

1. Menyediakan dokumentasi resmi mengenai alasan pemasangan OpenSSH Server.
2. Menjelaskan secara transparan penggunaan public key administrator pada akun root.
3. Menyediakan informasi mengenai pemilik, masa berlaku, rotasi, dan pencabutan public key.
4. Menunda aktivasi layanan SSH sampai perangkat berhasil melalui proses enrollment atau memperoleh persetujuan administrator.
5. Menggunakan autentikasi dengan pembatasan hak akses apabila akses root penuh tidak diperlukan.
6. Memverifikasi sertifikat DERP melalui fingerprint atau mekanisme autentikasi yang dapat dipercaya.
7. Menyediakan rollback yang menghapus semua perubahan yang dibuat installer.
8. Memperbaiki duplikasi fungsi uninstall.
9. Menyesuaikan shebang dengan sintaks shell yang digunakan.
10. Mendokumentasikan endpoint, sumber paket, dan alur komunikasi yang digunakan.
11. Menyediakan checksum atau tanda tangan digital untuk memverifikasi integritas installer.
12. Menyediakan petunjuk resmi untuk menghapus instalasi dan memeriksa perubahan yang tertinggal.

---

# 11. Kesimpulan

Berdasarkan pemeriksaan script `setup-linux` dan pengujian pada Ubuntu 24.04 WSL, dapat disimpulkan bahwa installer memiliki fungsi yang lebih luas daripada sekadar memasang perangkat lunak VPN.

Installer juga melakukan konfigurasi akses administratif melalui OpenSSH, menambahkan public key administrator ke akun root, memasang Tailscale, dan mempersiapkan perangkat untuk bergabung ke jaringan VPN dengan server koordinasi khusus.

Temuan paling penting adalah bahwa konfigurasi SSH dan pemasangan public key dilakukan sebelum proses enrollment berhasil. Pengujian menunjukkan bahwa meskipun enrollment ditolak dengan HTTP 403, perubahan tersebut telah berhasil diterapkan pada lingkungan pengujian.

Selain itu, mekanisme uninstall belum terlihat mengembalikan seluruh perubahan sistem. Terdapat pula kelemahan implementasi pada validasi sertifikat dan konsistensi fungsi uninstall.

Pemeriksaan terhadap sumber paket tidak menemukan bukti yang cukup untuk menyatakan bahwa repositori privat BGN telah bocor. Informasi yang tersedia hanya menunjukkan penggunaan mirror Ubuntu Cloudeka, repositori Ubuntu, dan repositori resmi Tailscale selama proses instalasi.

Penelusuran informasi publik tambahan mengindikasikan adanya komponen CCTV Agent yang terpisah dari installer VPN. Akan tetapi, arsitektur backend, mekanisme pengelolaan kamera, dan ketersediaan installer Windows belum dapat dipastikan.

Secara keseluruhan, temuan ini menunjukkan perlunya peningkatan transparansi mengenai akses administratif, validasi sertifikat, urutan instalasi, dan mekanisme penghapusan konfigurasi.

Tidak ada bukti dalam pemeriksaan ini yang cukup untuk menyatakan bahwa infrastruktur BGN telah disusupi, bahwa public key administrator telah digunakan untuk mengakses perangkat pengujian, atau bahwa telah terjadi akses tanpa izin.

---

# 12. Pernyataan Ruang Lingkup dan Tanggung Jawab

Dokumen ini dibuat untuk tujuan dokumentasi teknis, transparansi, dan diskusi keamanan.

Pemeriksaan dilakukan secara terbatas pada script installer yang tersedia secara publik dan lingkungan pengujian milik pemeriksa.

Tidak dilakukan akses ke sistem produksi, jaringan internal, database, atau akun administratif pihak lain.

Script yang disertakan dalam dokumentasi merupakan objek analisis, bukan rekomendasi untuk menjalankan atau memasangnya pada perangkat produksi.

Setiap temuan harus dipahami sesuai bukti yang tersedia pada tanggal pemeriksaan. Perubahan pada installer atau infrastruktur setelah tanggal tersebut dapat menyebabkan hasil pemeriksaan tidak lagi mencerminkan kondisi terkini.

Dokumen ini tidak menyatakan adanya tindakan jahat atau penyalahgunaan akses oleh pihak tertentu. Tujuannya adalah menyampaikan perilaku teknis yang teramati dan rekomendasi perbaikan yang dapat ditindaklanjuti.
