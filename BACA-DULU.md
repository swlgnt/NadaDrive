# NadaDrive 1.5.4 untuk iPhone dan CarPlay

## Baru di 1.5.4

- **Widget Now Playing (pemutar + lirik)**: lirik di kanan kini muncul walau data app tidak sampai ke widget (instalasi tanpa App Group). Seperti widget Lyrics, widget membaca Apple Music sendiri lalu mencari liriknya.
- Cover yang kosong di widget dicari di katalog iTunes dan disimpan di cache widget.
- Catatan: tanpa App Group, lirik Spotify dan lirik yang Anda simpan sendiri belum bisa tampil di widget (widget hanya bisa membaca Apple Music). Lihat **Settings → Diagnostics → Widget bridge**.

## Sebelumnya di 1.5.3


## Baru di 1.5.3

- **Pencarian lirik lebih pintar**: LRCLIB dicari dengan tiga cara (tanda tangan lagu, judul + artis, lalu teks bebas). Judul dibersihkan dari “(feat. …)”, “[Remastered]”, “- Radio Edit”; beberapa artis (“A & B”, “A, B”, “A x B”) dicocokkan satu per satu; selisih durasi hingga 15 detik diterima.
- **Lirik sendiri per lagu**: bila lagu tidak punya lirik tersinkron, tab Lyrics menampilkan kotak untuk menempel LRC. Lirik itu disimpan dan dipakai otomatis setiap kali lagu tersebut diputar.
- **Estimated timing** (opsional, mati secara bawaan): bila LRCLIB hanya punya lirik tanpa waktu, baris dibagi rata sepanjang lagu. Hasilnya perkiraan, tidak pas dengan nyanyian.
- Lirik resmi Apple Music tidak dapat diambil: Apple tidak menyediakannya untuk aplikasi pihak ketiga.

## Sebelumnya di 1.5.2


## Baru di 1.5.2

- **Widget Now Playing ukuran sedang**: pemutar (cover, judul, penyanyi, bar lagu, tombol) di kiri, lirik di kanan.
- **Widget Now Playing ukuran besar**: cover di atas, lalu judul dan penyanyi, bar lagu, tombol pemutar, kemudian lirik.
- **Cover album**: lagu streaming Apple Music sering tidak menyertakan gambar lewat MediaPlayer. NadaDrive kini mencoba MusicKit, lalu katalog iTunes (tanpa akun), sehingga cover juga tampil di widget kecil.
- Widget yang sudah terpasang mungkin perlu diganti ukurannya: tekan lama widget → ubah ukuran, atau hapus lalu tambahkan **Now Playing** dalam ukuran yang diinginkan.

## Sebelumnya di 1.5.1


## Baru di 1.5.1

- **Widget Lyrics tidak lagi macet**: sebelumnya app memuat ulang widget di setiap baris, sehingga iOS membatasinya (lirik diam atau telat). Kini widget menerima jadwal semua baris dan berganti sendiri; app hanya memuat ulang saat ganti lagu, jeda/putar, atau posisi meloncat lebih dari 1 detik.
- **Dynamic Island** (tahan Live Activity di atas layar): lirik selalu berwarna terang di latar hitam Dynamic Island, apa pun latar kartunya.
- Judul lagu ditampilkan bersama penyanyinya: *Judul — Penyanyi*.

## Sebelumnya di 1.5.0


## Baru di 1.5.0

- **Tab di bawah**: *Now Playing* (cover besar, kontrol, pratinjau lirik), *Lyrics* (otomatis, mulai manual, PiP), *Style* (tata letak, huruf, latar kartu, Dynamic Island, dengan pratinjau tetap di atas), *Settings* (Apple Music, Spotify, YouTube Music, widget, Pintasan, latar belakang, diagnosis), dan *About*.
- **Latar kartu** kini dipilih lewat *Type*: System, Glass, Frost, Colour, Gradient. Contoh warna tampil satu baris dan bisa digeser, jadi tidak tumpang tindih.
- **Warna bebas**: pilih *Custom* pada Colour untuk satu warna apa saja, atau *Custom* pada Gradient untuk 2–3 warna sendiri.
- **Jenis gradasi**: Linear (↘︎ ↓ → ↗︎), Radial, Angular. Berlaku juga untuk gradasi bawaan.

## Sebelumnya di 1.4.1


## Baru di 1.4.1

- **Widget Lyrics**: SideStore/AltStore mengganti nama App Group saat menandatangani ulang (biasanya ditambah Team ID). NadaDrive kini membaca nama grup yang sebenarnya dari provisioning profile, sehingga app dan widget berbagi data. Cek di **Lyrics → Diagnostics → Widget bridge**: seharusnya tertulis *App Group …*.
- Jika App Group tetap tidak ada, widget Lyrics membaca Apple Music sendiri dan mencari liriknya di LRCLIB.
- **Dynamic Island** (Lyrics → Lyric layout): *Icons* atau *Hidden*. *Hidden* mengosongkan ikon di bagian atas layar saat memakai app lain; Live Activity tetap berjalan di Lock Screen dan CarPlay.


Seluruh tampilan aplikasi kini berbahasa Inggris. Petunjuk ini tetap berbahasa Indonesia.

## Baru di 1.4.0

- **Tata letak lirik** (Lyrics → Lyric layout): *Current line*, *Current + next line*, *Three lines*, atau *Whole verse* (satu bait, dipisah baris kosong di LRC atau jeda panjang).
- **Baris panjang** (Long lines): *Wrap* (turun ke baris berikutnya), *One line, shrink to fit*, atau *Split into timed pages*. Lirik tidak pernah dipotong dengan "…": bila kartu terlalu kecil, baris lain disembunyikan dulu, lalu huruf diperkecil.
- **Latar kartu** (Card background): System, Glass, Frost, 6 warna, dan 6 gradasi. Dipakai Live Activity, widget Lyrics, widget Now Playing, dan pratinjau di app.
- **Widget Lyrics di Home Screen dan CarPlay** kini menampilkan lirik. Tanpa App Group, data dikirim lewat *named pasteboard* (berlaku hanya untuk app dan ekstensi dengan tanda tangan yang sama). Status jembatan terlihat di **Lyrics → Diagnostics → Widget bridge / Last widget read**.
- **Satu widget Now Playing** menggantikan Musik Pilihan, Apple Music, Spotify, dan YouTube Music. Widget menampilkan judul, artis, cover, progres, dan tombol kontrol, serta mendeteksi app yang sedang memutar. Widget lama yang terpasang perlu dihapus lalu diganti **Now Playing**.
- **Spotify otomatis**: di layar utama isi *Spotify Client ID*, lalu ketuk **Connect Spotify**. Cara membuat Client ID:
  1. Masuk ke developer.spotify.com/dashboard dengan akun Spotify yang dipakai mendengarkan.
  2. Create app; isi Redirect URI `nadadrive://spotify-callback`, centang **Web API**, simpan.
  3. Salin Client ID dari Settings app tersebut.
  Spotify mewajibkan pemilik Client ID berlangganan **Premium**.
- **YouTube Music** tidak membagikan lagu yang diputar ke aplikasi lain. NadaDrive hanya tahu ada aplikasi lain yang sedang memutar audio (tampil di widget Now Playing). Lirik YouTube Music tetap memakai **Manual timing**.
- **About**: deskripsi aplikasi, 3 catatan perubahan terakhir, WhatsApp, dan email (pilihan Mail bawaan, Gmail, Outlook, Yahoo Mail, Spark, atau salin alamat).
- Pemulihan dari 1.3.3 tetap: **Location backup** sebaiknya dibiarkan menyala agar lirik terus berjalan saat iPhone terkunci.

## Baru di 1.3.3: lirik Apple Music otomatis

- **Mulai dan akhiri sendiri.** Di **Lirik Lagu**, sakelar **Ikuti Apple Music otomatis** menyala secara bawaan. Setelah NadaDrive dibuka sekali, lirik mulai sendiri begitu Apple Music memutar lagu, ikut berganti saat Next/Previous, dan berakhir sendiri 2 menit setelah musik berhenti. Pemantauan berhenti setelah 30 menit tanpa musik.
- **Tanpa membuka aplikasi.** Di app Pintasan: **Otomatisasi → + → CarPlay → Tersambung → Jalankan Segera**, lalu tambah tindakan **NadaDrive → Ikuti lirik Apple Music**. Opsional: **CarPlay → Terputus → Akhiri lirik NadaDrive**.
- **Lagu tanpa lirik tidak lagi menghentikan sesi.** Sebelumnya, satu lagu yang tidak ada di LRCLIB mengakhiri sesi diam-diam, sehingga lagu berikutnya tidak pernah dicari. Sekarang Live Activity menulis “Lirik bertanda waktu belum tersedia” lalu lanjut ke lagu berikutnya.
- **Tombol ⟳ di Live Activity** membangunkan NadaDrive di latar belakang dan membaca ulang Apple Music.
- **Penjaga latar belakang** memutar sinyal yang tidak terdengar dan bercampur dengan Apple Music. Jika iOS tetap menidurkan NadaDrive, nyalakan **Diagnosis → Cadangan: pakai lokasi** (ikon lokasi biru tampil, lokasi tidak disimpan).
- **Catatan diagnosis** di bagian bawah **Lirik Lagu** mencatat kapan aplikasi ke latar belakang, apakah tetap hidup, posisi yang dilaporkan Apple Music, ganti lagu, dan galat Live Activity. Jika lirik masih berhenti saat terkunci, kunci iPhone sekitar 1 menit sambil lagu diputar, ganti lagu sekali, buka NadaDrive, lalu **Salin semua catatan**.

Versi ini menyimpan pilihan di iPhone walaupun penandatanganan aplikasi tidak menyediakan App Group. Widget Spotify dan YouTube Music dapat ditambahkan secara langsung tanpa izin pustaka musik. Kontrol Apple Music memerlukan izin **Media & Apple Music** untuk NadaDrive.

## Mengurangi jeda, membaca baris panjang, dan kembali ke Home

Di **Lirik Lagu → Tampilan dan sinkronisasi lirik**, atur 12–32 pt, jenis huruf, warna huruf, serta koreksi −3000 sampai +3000 ms dengan langkah 100 ms. Mulai dari 0. Jika lirik selalu tertinggal sekitar setengah detik, coba +500 ms. Koreksi ini menggeser semua penanda LRC. Jeda acak akibat pembaruan WidgetKit atau LRC dari versi rekaman yang salah membutuhkan penanganan berbeda.

- **Layar NadaDrive** menampilkan teks lengkap, melipat kata ke bawah, dan memantau waktu menuju penanda lirik berikutnya. Panel CarPlay dan widget menyesuaikan lebar dan tinggi yang tersedia. Kalimat yang melebihi ruang dibagi menjadi beberapa halaman selama interval kalimat tersebut. Pada Home, widget ukuran sedang atau besar memberi lebih banyak ruang. Mode warna monokrom iOS dapat menggantikan warna pilihan pengguna.
- **Widget Lirik Lagu di Home** menerima jadwal lagu selama posisi dan waktu diketahui. Keluar ke Home seperti biasa. Jika menggunakan signing tanpa App Group, tekan lama widget di Home → **Edit Widget**, isi judul dan artis, lalu ketuk **Mulai / ulang** saat pemutaran dimulai. Anda dapat mengatur ukuran, warna, jenis huruf dan koreksi waktu langsung pada widget itu. Jadwal manual disimpan oleh ekstensi dan tidak membaca pilihan dari aplikasi. Jika pemutar eksternal dijeda atau lagunya diganti, perbarui konfigurasi atau waktu mulai. iOS tetap dapat menunda atau melewati entri.
- **Untuk pergantian baris yang lebih dekat ke waktu lagu di Home**, mulai sesi, pilih **Siapkan Picture in Picture**, lalu ketuk ikon PiP pada pemutar video lirik di iPhone (buka layar penuh jika perlu). Kembali ke Home. NadaDrive menyiapkan video dari teks dan waktu LRC untuk lagu tersebut. Setelah video siap, AVPlayer dapat memutar halamannya tanpa menunggu WidgetKit. PiP adalah jendela mengambang di iPhone dan bergantung pada dukungan perangkat. Jika iOS menangguhkan NadaDrive, video melanjutkan jadwal terakhir. Jeda, seek dan perubahan lagu di pemutar lain baru dapat dicocokkan ketika NadaDrive memperoleh waktu eksekusi.
- **Jika aplikasi ditutup paksa**, iOS menghentikan pemutaran PiP dan audio milik proses aplikasi. Widget dapat menampilkan jadwal yang sudah diterima pada waktu yang ditentukan iOS. NadaDrive menyimpan sesi dan mencoba menyinkronkan kembali saat dibuka. Untuk file audio, ketuk **Lanjutkan file audio tersimpan**. Jika salinan file sementara sudah dibersihkan iOS, pilih file lagi.
- **Uji praktis saat parkir:** jalankan **Coba tampilan 25 detik**, buka pengaturan huruf dan ubah ke Serif 24 pt. Uji kembali ke Home dengan widget, kemudian ulangi dengan PiP. Contoh mempunyai pergantian teks pada detik 0, 6, 12 dan 15. Pada mode file audio, coba jeda dan lanjutkan untuk memeriksa posisi yang sama. Untuk widget tanpa App Group, gunakan judul dan artis dari lagu sungguhan di Edit Widget.

## Menampilkan lirik di mobil

1. Build dan pasang versi 1.5.4 dengan skrip di folder ini. Pada iPhone, masuk ke **NadaDrive → Lirik Lagu**. Saat parkir, pilih **Coba tampilan 25 detik** untuk memeriksa baris lirik di iPhone dan Dashboard tanpa jaringan atau akun musik.
2. Untuk Apple Music, putar lagu, buka **NadaDrive → Lirik Lagu → Apple Music → Mulai lirik**, lalu izinkan pembacaan pustaka Musik. NadaDrive membaca judul, artis, posisi, jeda, dan perubahan lagu selama proses aplikasinya aktif. Identitas lagu yang tidak disediakan oleh Musik bisa diisi melalui mode manual.
3. Jika signing Anda tidak menyediakan App Group, gunakan **Live Activity** pada Dashboard CarPlay. Aktifkan Live Activities untuk NadaDrive di Pengaturan iPhone jika sebelumnya dimatikan. Tata letak dan kapan kartu terlihat ditentukan oleh CarPlay, termasuk pengaturan notifikasi mobil. Tidak ada penempatan tetap di sebelah peta.
4. Untuk tumpukan widget, di iPhone buka **Pengaturan → Umum → CarPlay → [mobil] → Widget → Tambah Widget → NadaDrive → Lirik Lagu**. Dengan App Group pada kedua target, kartu membaca jadwal lirik sesi dari iPhone. Jika antarmuka sistem menyediakan **Edit Widget**, Anda juga dapat mengisi judul, artis, dan detik mulai langsung pada konfigurasi kartu. Tombol **Mulai / ulang** pada kartu tersebut akan mengambil lirik melalui internet dan menjalankan waktu manual, termasuk tanpa App Group. Kartu manual tetap mengikuti lagu yang dikonfigurasi.
5. **Spotify / YouTube Music** menggunakan judul, artis, dan posisi lagu dalam detik yang Anda isi. Tekan **Mulai lirik** sesuai posisi pemutar; tombol jeda serta ±5 detik mengoreksi waktu lirik saja. Mulai sesi baru bila ganti lagu.
6. **File audio** memutar file milik Anda (.mp3/.m4a yang dapat dibaca iOS) di NadaDrive. Isi judul/artis atau tempel LRC bertanda waktu. Mode ini menggunakan sesi audio latar belakang selama file diputar dan dapat memperbarui Live Activity meski iPhone terkunci. Live Activity memakai teks singkat agar mudah dibaca penumpang.
7. Judul dan artis dikirim ke LRCLIB setelah sesi pencarian dimulai. Kecocokan versi dan ketersediaan lirik dapat berbeda. Untuk versi lagu yang belum ada, tempel LRC Anda. Contoh format satu baris: `[00:08.20]Teks baris pertama`. Mode LRC tempel dan demo tidak memerlukan internet untuk lagu tersebut.

**Ketepatan tampilan.** WidgetKit menentukan waktu render setiap entri. Pada kartu widget, pergantian baris bisa terlambat atau terlewat. Live Activity memperbarui baris saat NadaDrive dapat berjalan. Mulai 1.3.2 NadaDrive berusaha tetap aktif selama sesi berjalan; ketuk ⟳ pada Live Activity bila tertinggal. Jika aplikasi ditutup paksa dari App Switcher, Live Activity dapat menampilkan “Menunggu sinkronisasi…”. Saat kembali aktif, Apple Music dibaca ulang; waktu mode manual menggunakan jam sejak sesi dimulai. Pada mode file, putar audionya di NadaDrive bila memerlukan pembaruan latar belakang. Akhiri sesi dari iPhone. Tidak ada janji sinkronisasi per kata.

Versi ini ditujukan untuk uji pribadi saat parkir atau untuk penumpang. Pedoman audio CarPlay Apple melarang lirik di layar CarPlay; jangan menganggap proyek telah disetujui untuk distribusi App Store. Lihat [CarPlay Developer Guide](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf), [Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities), dan [API LRCLIB](https://lrclib.net/docs).

## Perbarui dari versi sebelumnya

1. Ekstrak ZIP di Mac. Di Terminal buka folder hasil ekstrak yang berisi proyek dan jalankan `bash Sign-NadaDrive-IPA.sh`. Gunakan Xcode 26 atau lebih baru. Mode lokal tidak meminta Team ID.
2. Pasang IPA menggunakan cara signing perangkat yang sebelumnya berhasil. Untuk memperbarui aplikasi yang sudah ada, gunakan identitas aplikasi yang sama dan pastikan ekstensi **NadaWidget.appex** ikut dipasang. Buka NadaDrive, pilih layanan sekali, lalu buka ulang aplikasi untuk memeriksa tanda centangnya.
3. Saat parkir, di iPhone buka **Pengaturan → Umum → CarPlay → [mobil] → Widget → Tambah Widget**. Cari **NadaDrive** lalu pilih nama layanannya, misalnya **Spotify**. Jika kartu versi lama masih tampil, ganti kartu **Musik Pilihan** dengan kartu layanan tersebut. Di layar CarPlay, buka halaman widget.

## Pilihan di iPhone dan di mobil

| Widget | Cara memilih layanan |
| --- | --- |
| Apple Music, Spotify, YouTube Music | Pilih kartu bernama sama di pengaturan CarPlay. Layanannya tetap, termasuk saat App Group tidak tersedia atau saat Anda memilih aplikasi lain di NadaDrive. |
| Musik Pilihan dengan App Group aktif pada kedua target | Ganti layanan di NadaDrive pada iPhone. Setelah WidgetKit memperbarui kartu, layanan baru muncul. **Ganti pilihan** di widget memperbarui pilihan bersama. |
| Musik Pilihan tanpa App Group | Pada layar sentuh, tekan **Pilih** lalu **Ganti pilihan** untuk berganti Apple Music → Spotify → YouTube Music. Widget mengingat pilihannya sendiri. Untuk layar tanpa sentuh, gunakan kartu bernama layanan dari pengaturan CarPlay di iPhone. |

Untuk Apple Music, pilih Apple Music di NadaDrive, tekan **Izinkan akses Musik**, lalu pilih lagu pertama di aplikasi Musik. Jika izin pernah ditolak, gunakan tombol **Buka Pengaturan** di NadaDrive. Untuk Spotify atau YouTube Music, mulai lagu di layanan tersebut dan gunakan **Sedang Diputar** di CarPlay. Memilih layanan di NadaDrive menyimpan preferensi tanpa memulai pemutaran.

## Jika menggunakan automatic signing di Xcode

Untuk sinkronisasi otomatis **Musik Pilihan**, gunakan App Group yang sama pada target NadaDrive dan NadaWidget, sesuai `NADA_GROUP` di `Config.xcconfig`. Pada instalasi dengan penandatanganan ulang, izin grup juga harus tersedia pada aplikasi dan ekstensi yang akhirnya terpasang. Widget per layanan tetap dapat digunakan tanpa sinkronisasi.

[Pengaturan widget CarPlay](https://support.apple.com/guide/iphone/iphb4d6a0bbb/ios) · [Penyimpanan bersama untuk widget](https://developer.apple.com/documentation/widgetkit/developing-a-widgetkit-strategy)

Jika build gagal, pesan terperinci dicetak di akhir Terminal. Log lengkap ada di folder `dist/BuildError.*/xcodebuild.log` yang disebutkan skrip.
