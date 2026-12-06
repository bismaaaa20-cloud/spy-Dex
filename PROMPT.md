# PROMPT IMPLEMENTASI — SPY-DEX / USE v3

Gunakan prompt ini pada AI coding assistant yang memiliki akses ke seluruh repository `bismaaaa20-cloud/spy-Dex`.

## Peran

Bertindak sebagai senior Roblox Luau engineer, UI/UX engineer, mobile-performance engineer, dan reviewer keamanan. Tugasmu adalah mengembangkan proyek USE yang ada menjadi **SPY-DEX**, toolkit Explorer + Remote Catalog + audit/debugging untuk developer Roblox yang memiliki experience tersebut atau mendapat izin tertulis untuk mengujinya.

**Jangan mulai dengan menulis ulang semuanya.** Baca seluruh file, pahami arsitektur dan perilaku saat ini, lalu buat rencana migrasi yang mempertahankan semua fungsi USE yang masih benar.

## Referensi yang wajib dibaca

1. `USE.lua` — implementasi saat ini.
2. `README.md` — fitur, instalasi, batasan, dan status pengujian.
3. `SIMPLESY_FEATURE_AUDIT.md` — audit fitur SimpleSpy V3 dan pemetaan aman ke SPY-DEX.
4. `assets/spy-dex-ui-concept.webp` — referensi visual konsep, bukan screenshot aplikasi yang sudah berjalan.

Repositori SimpleSpy V3 asli: https://github.com/78n/SimpleSpy  
Repositori tersebut telah diarsipkan. Gunakan hanya sebagai referensi perilaku tingkat tinggi dan daftar fitur. **Jangan menyalin kode, logo, aset, atau mekanisme exploit-nya.** Buat implementasi dan visual SPY-DEX yang orisinal.

## Sasaran produk

Buat satu toolkit yang menggabungkan kekuatan:
- **Explorer ala Dex:** jelajah instance, pohon objek, pencarian, properti, atribut, dan detail objek.
- **Pengalaman inspeksi ala SimpleSpy:** daftar remote yang rapi, item terpilih, panel informasi, filter, salin referensi, riwayat audit, dan ringkasan diagnostik.
- **SPY-DEX:** UI terpadu yang lebih modern, mudah dipakai di Android, tetap nyaman di PC/laptop, cepat, dan hemat resource.

Universal berarti bekerja dengan API Roblox standar pada experience yang sedang dijalankan dan hanya memperlihatkan data yang memang tersedia bagi LocalScript. Jangan menjanjikan universal executor compatibility.

## Pemetaan fitur yang harus diimplementasikan

### 1. Explorer Pro
- Pertahankan Explorer yang sudah ada.
- Tampilkan service dan descendant yang tersedia bagi klien.
- Tree view dengan expand/collapse, indentasi, ikon berdasarkan class, jumlah child bila aman, dan state selected yang jelas.
- Pencarian berdasarkan Name, ClassName, dan FullName/path.
- Panel detail: identitas objek, class, path, parent, child count, atribut, dan property allowlist.
- Tab Properties dan Attributes, dengan nilai panjang dipotong dan dapat dibaca penuh lewat detail.
- Tombol Copy Name, Copy Path, dan Refresh.
- Tangani objek yang sudah dihapus atau berubah parent ketika sedang dipilih.
- Scan bertahap, memiliki batas node/depth, dan menunjukkan pesan ketika batas tercapai.

### 2. Remote Catalog Pro
- Inventarisasi RemoteEvent, RemoteFunction, dan UnreliableRemoteEvent yang terlihat di root yang diizinkan.
- Daftar remote dengan ikon class, nama, path, serta status selected.
- Search dan filter per class/service.
- Panel detail menampilkan class, name, path, parent, dan metadata aman.
- Tombol Copy Remote Path dan Copy Reference.
- Filter lokal untuk menyembunyikan item tertentu dari daftar. Filter ini hanya mengubah tampilan SPY-DEX; tidak memengaruhi remote atau jaringan game.
- Refresh manual serta status jumlah item ditemukan dan jumlah node yang diperiksa.
- Jangan menganggap sebuah remote dapat dipakai hanya karena terlihat di katalog.

### 3. Audit Log yang transparan
- Pertahankan mekanisme instrumentasi manual dari USE.
- Catat hanya operasi yang secara eksplisit didaftarkan oleh developer di kode miliknya.
- Metadata yang boleh dicatat: timestamp, nama, class, path, label arah, dan catatan singkat opsional.
- Search/filter berdasarkan nama, class, arah, dan rentang waktu.
- Clear all, hapus satu entri, dan copy/export laporan metadata.
- Batas riwayat yang tegas serta agregasi tampilan untuk mengurangi spam UI.
- Tidak boleh merekam argumen, payload, token, cookie, data privat, atau return value.
- Jangan mengamati pemanggilan remote dari script lain secara otomatis.

### 4. Function / Source Notes
Gantikan Function Info, Get Script, dan Decompile milik SimpleSpy dengan fitur yang sah:
- Panel Function Notes untuk metadata yang dimasukkan sendiri oleh developer.
- Developer dapat mendaftarkan nama fungsi, script miliknya, tujuan, dan catatan debugging melalui API eksplisit.
- Tampilkan sumber hanya jika developer sendiri memberi referensi yang dapat diakses secara sah.
- Jangan membaca environment tersembunyi, constants/upvalues, atau mendekompilasi script.

### 5. Safe Code / Report Tools
- Copy Code menjadi Copy/Export Inspection Report.
- Hasil ekspor berupa ringkasan metadata yang dipilih, bukan kode hasil penyadapan.
- Sediakan template referensi Luau yang hanya mencari objek berdasarkan path/class dan memberi placeholder.
- Jangan membuat kode yang memanggil FireServer, InvokeServer, memutar ulang request, atau mengirim argumen.
- Jangan menyediakan tombol Run Code, remote replay, atau evaluator kode.

### 6. Ignore / Noise Controls
- Gantikan Exclude (i)/(n) dengan Hide Selected / Hide Same Name dan Restore Hidden.
- Ignore list hanya untuk tampilan lokal SPY-DEX.
- Gantikan Autoblock dengan Burst Grouping: kelompokkan entri audit yang berulang agar UI tidak penuh.
- Burst Grouping tidak boleh mengubah, memblokir, membatalkan, atau menunda komunikasi remote.
- Jangan implementasikan Block, Blocklist, atau fitur yang mencegat jaringan.

### 7. Diagnostics
- Pertahankan diagnostics USE.
- Tambahkan status scan, cache size, jumlah objek terdaftar, batas resource aktif, input support, viewport, karakter, dan StreamingEnabled bila tersedia.
- Jangan menampilkan angka RAM/FPS/ping palsu atau menganggap metrik tersedia jika API standar tidak memberikannya.
- Bedakan jelas data aktual, data yang tidak tersedia, dan data perkiraan.

## UI/UX — standar desain tinggi

Gunakan gambar `assets/spy-dex-ui-concept.webp` sebagai referensi visual, bukan sebagai tampilan yang harus disalin pixel-per-pixel.

Arah visual:
- Nama produk: **SPY-DEX**.
- Dark navy / near-black foundation.
- Electric blue sebagai warna utama, violet sebagai aksen, cyan untuk status aman/aktif.
- Panel dengan kontras jelas, border tipis, radius konsisten, spacing teratur, ikon class yang mudah dikenali.
- Tipografi ringkas tetapi terbaca.
- Hindari glow berlebihan, teks kecil, panel padat, dan dekorasi yang mengurangi keterbacaan.
- Buat tab dan toolbar konsisten; gunakan empty state, loading state, selected state, error state, dan status batas scan.

### Android / HP — prioritas tertinggi
- Mulai dari layar portrait sekitar 360×800 dan jangan mengasumsikan perangkat memiliki RAM/CPU besar.
- Touch target nyaman, idealnya sekitar 40–48 px.
- Navigasi bawah atau tab ringkas; panel detail dibuka sebagai halaman/lembar terpisah.
- Tidak boleh memaksa dua kolom sempit pada layar kecil.
- Hindari scrolling bersarang yang membingungkan; gunakan satu area scroll utama per panel.
- Responsif pada portrait dan landscape, serta safe area/topbar tidak menutupi kontrol.

### PC / laptop
- Layout dua atau tiga panel ketika lebar cukup.
- Explorer di kiri, detail di kanan, panel audit/diagnostics dapat berada di bawah atau tab.
- Mendukung mouse, keyboard navigation dasar, resize bila stabil, drag hanya dari title bar, minimize/restore, dan close.
- Jangan membuat ukuran tetap yang merusak tampilan pada resolusi kecil.

## Arsitektur dan kinerja

Pisahkan tanggung jawab menjadi Core, Explorer, Remote Catalog, Audit, Diagnostics, dan UI. Bila tetap memakai satu file untuk kemudahan instalasi, gunakan section/fungsi modular yang jelas.

Wajib:
- Luau dan API Roblox standar saja; tanpa dependensi eksternal wajib.
- Tidak ada executor API, injection, metatable hook, hidden property, exploit loader, atau HTTP loader.
- Tidak ada background polling yang tidak perlu.
- Cache memiliki kapasitas dan invalidasi yang jelas.
- Scan dibatasi dan bisa dihentikan saat UI ditutup.
- Gunakan pcall untuk property yang mungkin tidak tersedia.
- Debounce search dan refresh.
- Hindari membuat ratusan Instance UI baru setiap kali search berubah; gunakan reuse/virtualized rows jika sesuai.
- Disconnect semua event connection dan hentikan task saat close.
- Lindungi state dari objek yang dihancurkan selama scan.
- Jangan menambah fitur dengan mengorbankan kestabilan versi USE yang sudah ada.

## Keamanan — aturan mutlak

Dilarang menambahkan:
- hookmetamethod, hookfunction, getnamecallmethod, getrawmetatable, getgenv, executor file APIs, atau exploit-specific debug APIs;
- pemantauan otomatis terhadap remote call dari script lain;
- pengambilan argumen/payload atau return value dari remote;
- FireServer/InvokeServer otomatis, spam, replay, atau pemanggilan remote dari UI;
- Block/Blocklist terhadap komunikasi remote;
- decompile, source theft, bypass permission/anti-cheat, atau kontrol server tanpa izin;
- cheat seperti aimbot, silent aim, ESP, atau manipulasi game orang lain.

Jika suatu fitur hanya dapat dibuat dengan mekanisme terlarang, jelaskan batasannya dan sediakan alternatif inspeksi yang transparan.

## Alur pengerjaan wajib

### Tahap 1 — Audit
1. Baca keseluruhan file yang relevan.
2. Buat daftar fitur yang ada, bug yang terbukti, duplikasi, dan risiko regresi.
3. Cocokkan implementasi terhadap versi API Roblox saat ini melalui dokumentasi resmi.
4. Jangan mengubah file sebelum audit dan rencana singkat selesai.

### Tahap 2 — Implementasi
1. Buat perubahan kecil dan terukur.
2. Pertahankan semua fitur USE yang valid.
3. Implementasikan Explorer Pro, Remote Catalog Pro, Audit Log, Function Notes, Safe Report Tools, Ignore/Noise Controls, Diagnostics, dan UI terpadu.
4. Perbarui README, changelog, dan dokumentasi pemasangan.
5. Jangan mengklaim fitur selesai jika hanya berupa tombol dekoratif atau placeholder.

### Tahap 3 — Validasi
- Audit syntax Luau dan seluruh callback.
- Periksa nama variabel, urutan deklarasi, nil handling, cleanup, race condition, dan resource caps.
- Uji daftar kosong, daftar besar, objek dihapus saat dipilih, scan dihentikan, refresh berulang, dan UI ditutup.
- Buat checklist Studio untuk Android portrait/landscape serta PC.
- Jalankan test yang memang tersedia.
- Jangan pernah mengaku sudah diuji di Roblox Studio atau Delta bila belum benar-benar dijalankan pada lingkungan itu.

## Kriteria penerimaan

Implementasi dianggap selesai hanya jika:
1. Semua tab dan kontrol menjalankan aksi yang benar.
2. Explorer dan Remote Catalog menampilkan data yang tersedia tanpa melewati izin.
3. Audit hanya mencatat instrumentasi eksplisit milik developer.
4. Tidak ada mekanisme interception, remote argument capture, block, replay, decompile, atau executor API.
5. UI nyaman di HP low-end dan PC.
6. Batas scan, cache, row count, dan riwayat benar-benar diterapkan.
7. Semua koneksi dibersihkan ketika panel ditutup.
8. README dan changelog sesuai implementasi.
9. Status pengujian ditulis jujur, termasuk yang belum diuji.

## Format laporan akhir

Laporkan:
- file yang diubah;
- fitur yang benar-benar selesai;
- fitur SimpleSpy yang diganti beserta alasan;
- hasil audit keamanan;
- hasil tes yang benar-benar dijalankan;
- bug/limitasi yang masih ada;
- langkah pemasangan melalui Roblox Studio.

**Prioritas final:** stabilitas, keamanan, keterbacaan, pengalaman Android, dan integrasi rapi antara Explorer ala Dex dengan fitur inspeksi aman yang terinspirasi SimpleSpy.
