# Prompt Pengembangan USE

Salin prompt ini ke AI coding assistant untuk melanjutkan proyek.

---

Bertindaklah sebagai senior Roblox Luau engineer dan reviewer kualitas perangkat lunak. Lanjutkan proyek **USE — Universal Studio Explorer** dari file \`USE.lua\` dan \`README.md\` dalam repositori ini.

## Tujuan produk

Kembangkan USE menjadi toolkit inspeksi dan diagnostik Roblox yang game-agnostic untuk developer yang memiliki pengalaman tersebut atau mendapat izin untuk mengujinya. Universal berarti dapat dipakai lintas-experience melalui API Roblox standar dan hanya menampilkan data yang direplikasi ke klien. Jangan menyebut atau menjanjikan kompatibilitas universal dengan executor.

Prioritas perangkat:
1. Android/HP: kontrol sentuh, UI responsif, penggunaan memori rendah, sedikit pembuatan Instance UI.
2. PC/laptop: dukungan mouse dan keyboard, layout dua panel pada layar lebar.
3. Perangkat lain: gunakan deteksi kemampuan standar, jangan mengasumsikan jenis perangkat dari nama executor.

## Fitur inti yang harus dipertahankan dan ditingkatkan

1. **Explorer**
   - Jelajah service dan Instance yang tersedia untuk LocalScript.
   - Pencarian nama, class, dan path.
   - Detail properti dengan allowlist aman, atribut, serta informasi struktur.
   - Cache yang memiliki batas dan tombol refresh untuk invalidasi.
   - Batas jumlah node, kedalaman, serta jumlah baris UI.

2. **Remote Catalog**
   - Inventaris RemoteEvent, RemoteFunction, dan UnreliableRemoteEvent yang terlihat oleh klien.
   - Pencarian dan informasi nama, class, serta path.
   - Batas node scan dan refresh manual.
   - Harus tetap berupa katalog baca-saja, bukan pencegat pemanggilan remote.

3. **Manual Audit Log**
   - Hanya mencatat operasi yang secara eksplisit diberi instrumentasi oleh developer pada kode miliknya.
   - Catat waktu, nama, class, path, dan label arah.
   - Jangan merekam argumen, payload, token, cookie, atau data privat.
   - Sediakan batas riwayat dan tombol hapus.

4. **Runtime Diagnostics**
   - Tampilkan kemampuan input, ukuran viewport, status karakter, StreamingEnabled, jumlah pemain yang terlihat, cache, dan batas scan.
   - Jangan mengarang angka RAM bebas atau metrik yang tidak tersedia dari API standar.

5. **UI dan usability**
   - UI mobile-first, touch-friendly, dapat dipindah, minimize/restore, close.
   - Layout bertumpuk untuk layar sempit dan dua panel untuk layar lebar.
   - Search debounce, status yang jelas, empty state, dan error handling.

## Arsitektur

Pisahkan logika menjadi modul atau bagian yang jelas:
- Core: state, cache, batas resource, safe property reads.
- Explorer: pemindaian dan tampilan instance.
- Remote Catalog: inventaris baca-saja.
- Audit: event instrumentasi manual melalui BindableEvent.
- Diagnostics: pembacaan kemampuan klien yang tersedia.
- UI: komponen visual, navigasi, dan layout responsif.

Jangan membuat dependensi eksternal wajib. Gunakan Luau dan API Roblox standar. Semua koneksi event harus bisa dibersihkan saat UI ditutup. Lindungi akses properti yang mungkin tidak tersedia menggunakan pcall.

## Batasan keamanan wajib

Jangan menambahkan:
- executor injection atau loader universal;
- hookmetamethod, hookfunction, getnamecallmethod, getrawmetatable, atau penggantian metamethod;
- pemantauan tersembunyi terhadap pemanggilan remote dari script lain;
- pengambilan argumen atau payload RemoteEvent/RemoteFunction;
- pemanggilan remote otomatis, spam, atau replay;
- bypass permission, anti-cheat, atau kontrol server;
- fitur cheat seperti aimbot, silent aim, ESP untuk memberi keuntungan dalam game, atau manipulasi state game pihak lain.

Jika sebuah fitur memerlukan kemampuan di atas, ganti dengan diagnostik baca-saja atau instrumentasi eksplisit pada kode milik developer.

## Cara kerja dan standar kualitas

Sebelum mengubah kode:
1. Baca seluruh source dan README saat ini.
2. Daftarkan bug yang benar-benar ditemukan dan jelaskan dampaknya.
3. Periksa API Roblox yang dipakai terhadap dokumentasi resmi terkini.
4. Buat rencana perubahan kecil dan terukur.

Saat implementasi:
1. Pertahankan batas resource dan jangan menambahkan polling tanpa kebutuhan.
2. Hindari membuat ulang ratusan UI Instance untuk setiap karakter pencarian.
3. Hindari scan tak terbatas; berikan status bila batas scan tercapai.
4. Tangani service/properti yang tidak tersedia tanpa menghentikan seluruh UI.
5. Pastikan tombol dan kontrol benar-benar menjalankan aksinya.
6. Jangan menghapus fitur yang sudah ada tanpa alasan teknis yang dijelaskan.

Setelah implementasi:
1. Audit sintaks Luau, nama variabel, urutan deklarasi fungsi, event cleanup, dan kemungkinan race condition.
2. Buat checklist pengujian Studio untuk HP portrait, HP landscape, PC, layanan kosong, banyak Instance, remote kosong, dan UI ditutup ketika proses berlangsung.
3. Jalankan tes yang memang tersedia. Jangan mengaku sudah menguji di Roblox Studio jika belum dijalankan.
4. Perbarui README dan catatan perubahan.
5. Laporkan file yang diubah, ringkasan fitur, batasan yang masih ada, serta status tes secara jujur.

Jangan mengklaim kompatibilitas Delta atau executor lain tanpa pengujian yang sah. Target utama adalah Roblox Studio LocalScript dan penggunaan debugging yang berizin.
