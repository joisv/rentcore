import 'package:flutter/material.dart';

/// Support WhatsApp number in international format without `+`.
///
/// Override per build: `--dart-define=SUPPORT_WHATSAPP=6281122233344`.
/// shortcut: placeholder number, replace with the live support line before release.
const String supportWhatsAppNumber = String.fromEnvironment(
  'SUPPORT_WHATSAPP',
  defaultValue: '6281234567890',
);

class HelpTopic {
  final String id;
  final String title;
  final String summary;
  final String body;
  final List<String> keywords;

  const HelpTopic({
    required this.id,
    required this.title,
    required this.summary,
    required this.body,
    this.keywords = const [],
  });

  String get _searchable =>
      '$title $summary $body ${keywords.join(' ')}'.toLowerCase();

  bool matches(String lowerQuery) => _searchable.contains(lowerQuery);
}

class HelpCategory {
  final String id;
  final String title;
  final IconData icon;
  final List<HelpTopic> topics;

  const HelpCategory({
    required this.id,
    required this.title,
    required this.icon,
    required this.topics,
  });
}

const List<HelpCategory> helpCategories = [
  HelpCategory(
    id: 'transaksi',
    title: 'Transaksi & Sewa',
    icon: Icons.receipt_long_outlined,
    topics: [
      HelpTopic(
        id: 'buat-transaksi',
        title: 'Membuat Transaksi Sewa Baru',
        summary: 'Dari pilih unit sampai pembayaran selesai.',
        keywords: ['transaksi', 'sewa baru', 'booking', 'pelanggan', 'antrean'],
        body:
            '1. Buka tab Transaksi lalu pilih unit berstatus Siap Sewa, atau biarkan sistem memilih unit floating.\n'
            '2. Isi data pelanggan, lalu tentukan mulai sewa dan durasi. Sewa langsung dimulai sekarang; sewa terjadwal memakai tanggal & jam pengambilan.\n'
            '3. Periksa add-on, voucher, dan jaminan bila diaktifkan oleh Owner.\n'
            '4. Simpan transaksi, lalu selesaikan pembayaran tunai, QRIS, bank, atau e-wallet.\n'
            '5. Setelah unit diserahkan, transaksi masuk ke antrean aktif dan siap dikembalikan.\n\n'
            'Pastikan shift kasir sudah dibuka sebelum menerima pembayaran.',
      ),
      HelpTopic(
        id: 'perpanjangan',
        title: 'Perpanjangan & Penyesuaian Durasi',
        summary: 'Ubah durasi sewa dan hitung selisih biayanya.',
        keywords: [
          'perpanjang',
          'extend',
          'durasi',
          'prorata',
          'ubah jadwal',
          'reschedule',
        ],
        body:
            '1. Buka detail transaksi dari Antrean Sewa.\n'
            '2. Pilih Atur Durasi / Perpanjang.\n'
            '3. Tentukan durasi baru; aplikasi menghitung prorata biaya, voucher, dan sisa pembayaran secara otomatis.\n'
            '4. Perubahan nominal manual memerlukan PIN Manager (Owner/Admin).\n'
            '5. Bayar selisihnya bila ada, lalu unit tetap berjalan sampai jadwal kembali yang baru.\n\n'
            'Untuk sewa terjadwal yang belum diambil, gunakan Ubah Jadwal agar unit lain tidak bentrok.',
      ),
      HelpTopic(
        id: 'pengembalian',
        title: 'Pengembalian Unit',
        summary: 'Cek kondisi unit, denda, dan serah terima jaminan.',
        keywords: [
          'kembali',
          'return',
          'pengembalian',
          'kondisi',
          'kerusakan',
          'jaminan',
        ],
        body:
            '1. Buka Antrean Sewa dan pilih Kembalikan Unit.\n'
            '2. Periksa kondisi unit, kelengkapan add-on, dan catat kerusakan bila ada.\n'
            '3. Sistem menampilkan denda keterlambatan serta biaya kerusakan.\n'
            '4. Denda kerusakan atau pembebasan denda memerlukan PIN Manager sesuai kebijakan toko.\n'
            '5. Simpan pengembalian; status unit kembali Siap Sewa dan jaminan dapat diserahkan kembali.',
      ),
      HelpTopic(
        id: 'denda',
        title: 'Perhitungan Denda Keterlambatan',
        summary: 'Grace period, pembulatan, tarif, dan batas harian.',
        keywords: [
          'denda',
          'terlambat',
          'late fee',
          'grace',
          'toleransi',
          'pembulatan',
        ],
        body:
            'Denda dihitung otomatis saat pengembalian memakai pengaturan Owner:\n'
            '• Grace period: waktu toleransi sebelum denda mulai dihitung.\n'
            '• Pembulatan: per jam penuh, setengah jam, atau per menit.\n'
            '• Tarif: nominal tetap per jam atau persentase tarif harian.\n'
            '• Batas denda: dapat dibatasi maksimal satu tarif harian.\n\n'
            'Kasir hanya dapat membebaskan denda bila kebijakan mengizinkan, dan wajib mengisi alasan pembebasan.',
      ),
    ],
  ),
  HelpCategory(
    id: 'kasir',
    title: 'Kasir & Shift',
    icon: Icons.point_of_sale_outlined,
    topics: [
      HelpTopic(
        id: 'buka-shift',
        title: 'Membuka Shift Kasir',
        summary: 'Buka shift dan catat modal awal sebelum transaksi.',
        keywords: ['shift', 'buka shift', 'modal awal', 'kasir'],
        body:
            '1. Buka tab Kasir dan tekan Buka Shift.\n'
            '2. Pada mode Semua Cabang, pilih cabang tujuan terlebih dahulu.\n'
            '3. Masukkan modal awal kas (uang tunai di laci).\n'
            '4. Shift aktif ditandai di header Kasir dan menu akun.\n\n'
            'Pembayaran, pengeluaran, dan tutup buku hanya bisa dilakukan saat shift aktif.',
      ),
      HelpTopic(
        id: 'pengeluaran',
        title: 'Mencatat Pengeluaran Kas',
        summary: 'Catat biaya operasional dan lampirkan struk.',
        keywords: ['pengeluaran', 'expense', 'kas', 'struk', 'biaya'],
        body:
            '1. Dari Kasir atau Keuangan, pilih Pengeluaran lalu Catat Pengeluaran.\n'
            '2. Pilih cabang, kategori, isi nominal dan keterangan. Lampirkan foto struk bila ada.\n'
            '3. Staf dengan nominal di atas batas toko wajib memakai PIN Manager.\n'
            '4. Simpan; pengeluaran mengurangi kas shift berjalan dan tampil di ringkasan tutup buku.',
      ),
      HelpTopic(
        id: 'qris',
        title: 'Pembayaran QRIS & Non-Tunai',
        summary: 'Terima QRIS statis maupun dinamis dengan aman.',
        keywords: [
          'qris',
          'qr',
          'non tunai',
          'transfer',
          'bank',
          'ewallet',
          'e-wallet',
        ],
        body:
            '1. Saat menerima pembayaran, pilih metode QRIS.\n'
            '2. Arahkan pelanggan memindai QRIS statis toko, atau tampilkan QRIS dinamis berisi nominal tagihan.\n'
            '3. Masukkan nomor referensi/ID transaksi dari aplikasi pembayaran pelanggan bila diminta.\n'
            '4. Konfirmasi pembayaran; status transaksi menjadi lunas dan struk dapat dicetak.\n\n'
            'Pastikan gambar QRIS sudah diunggah di Pengaturan → Metode Pembayaran.',
      ),
      HelpTopic(
        id: 'tutup-shift',
        title: 'Menutup Shift Harian',
        summary: 'Cocokkan kas fisik dan simpan ringkasan harian.',
        keywords: [
          'tutup shift',
          'tutup buku',
          'closing',
          'kas fisik',
          'selisih',
        ],
        body:
            '1. Buka Kasir lalu pilih Tutup Shift.\n'
            '2. Cocokkan kas fisik di laci dengan nilai yang tercatat sistem.\n'
            '3. Isi kas aktual dan catatan bila ada selisih; selisih tampil pada ringkasan.\n'
            '4. Konfirmasi tutup shift. Ringkasan tunai, QRIS, bank, e-wallet, dan pengeluaran tersimpan di riwayat shift.\n\n'
            'Di mode Semua Cabang, pilih cabang sebelum menutup shift. Selesaikan transaksi berjalan sebelum tutup buku.',
      ),
    ],
  ),
  HelpCategory(
    id: 'inventaris',
    title: 'Inventaris & Import',
    icon: Icons.inventory_2_outlined,
    topics: [
      HelpTopic(
        id: 'tambah-model-unit',
        title: 'Menambah Model & Unit',
        summary: 'Buat model tarif lalu daftarkan unit fisiknya.',
        keywords: [
          'model',
          'unit',
          'tambah barang',
          'tarif',
          'inventaris',
          'aset',
        ],
        body:
            'Model adalah jenis barang beserta tarifnya; unit adalah barang fisik yang disewakan.\n'
            '1. Buka Inventaris → Tambah Model. Isi nama, kategori, tarif harian, dan tarif tambahan bila perlu.\n'
            '2. Simpan model, lalu tambahkan unit fisik dengan kode unik (mis. KAM-001) dan kondisi barang.\n'
            '3. Kebijakan pendaftaran unit mengikuti pengaturan Owner:\n'
            '   • Self service: staf langsung menambah unit.\n'
            '   • Butuh persetujuan: unit menunggu persetujuan Owner/Admin.\n'
            '   • Owner saja: hanya Owner yang dapat menambah unit.\n'
            '4. Unit berstatus Siap Sewa langsung muncul di pilihan transaksi.',
      ),
      HelpTopic(
        id: 'import-teks',
        title: 'Format Import Unit dengan Teks',
        summary: 'Tempel daftar barang untuk tarif tunggal atau multi-tarif.',
        keywords: [
          'import',
          'bulk',
          'csv',
          'xlsx',
          'teks',
          'multi tarif',
          'whatsapp',
        ],
        body:
            'Buka Inventaris → Import, tempel daftar barang atau unggah berkas CSV/XLSX.\n\n'
            'Tarif tunggal:\n'
            'Lensa Sigma 35mm - 100rb - 2 unit\n\n'
            'Beberapa tarif:\n'
            'Kamera Sony A7 III - 6j: 100rb, 12j: 175rb, 24j: 250rb - 3 unit\n\n'
            'Format tiap baris: Nama - Tarif - Jumlah/Kode Unit.\n'
            '• Nama model harus unik.\n'
            '• Tarif boleh ditulis 100rb, 100.000, atau 100000.\n'
            '• Jumlah unit boleh diganti kode unit yang dipisahkan koma.\n\n'
            'Di mode Semua Cabang, pilih cabang tujuan sebelum mengimpor karena unit selalu terikat cabang.',
      ),
      HelpTopic(
        id: 'model-tidak-bisa-dihapus',
        title: 'Model Tidak Bisa Dihapus',
        summary: 'Unit aktif atau riwayat sewa membuat model diarsipkan.',
        keywords: [
          'hapus model',
          'tidak bisa dihapus',
          'arsip',
          'retired',
          'lintas cabang',
        ],
        body:
            'Model tidak dapat dihapus selama masih memiliki unit aktif di cabang mana pun — termasuk status siap sewa, sedang disewa, perawatan, mutasi, atau menunggu persetujuan.\n'
            '• Pindahkan/mutasi unit ke cabang lain atau arsipkan unit terlebih dahulu.\n'
            '• Unit dengan riwayat sewa otomatis diarsipkan (Retired), bukan dihapus, demi integritas laporan.\n'
            '• Model dengan riwayat booking juga diarsipkan dan hilang dari katalog aktif, tetapi datanya tetap tersimpan.\n\n'
            'Hanya Owner/Admin yang dapat menghapus model atau unit.',
      ),
    ],
  ),
  HelpCategory(
    id: 'multi-cabang',
    title: 'Multi-Cabang & Akses',
    icon: Icons.account_tree_outlined,
    topics: [
      HelpTopic(
        id: 'hak-akses',
        title: 'Hak Akses Owner, Admin & Staf',
        summary: 'Siapa boleh mengatur apa di setiap cabang.',
        keywords: [
          'owner',
          'admin',
          'staf',
          'kasir',
          'role',
          'hak akses',
          'izin',
          'pin',
        ],
        body:
            'Owner\n'
            '• Melihat semua cabang (mode Semua Cabang) dan laporan gabungan.\n'
            '• Mengatur tim, kebijakan booking, denda, jaminan, dan metode pembayaran.\n'
            '• Menghapus model/unit dan menyetujui permintaan staf.\n\n'
            'Admin\n'
            '• Mengelola operasional cabang yang ditugaskan.\n'
            '• Dapat menyetujui unit atau pengeluaran sesuai batas.\n'
            '• Pengaturan sensitif tertentu tetap memerlukan Owner.\n\n'
            'Staf / Kasir\n'
            '• Membuat transaksi, membuka/menutup shift, dan memproses pengembalian.\n'
            '• Void transaksi, denda, atau pengeluaran di atas batas memerlukan PIN Manager.',
      ),
      HelpTopic(
        id: 'pindah-cabang',
        title: 'Pindah Cabang & Mode Semua Cabang',
        summary: 'Ganti cabang aktif atau gabungkan data untuk Owner.',
        keywords: [
          'pindah cabang',
          'ganti cabang',
          'semua cabang',
          'konsolidasi',
          'owner',
        ],
        body:
            '1. Buka menu Ganti Usaha / Cabang dari beranda atau Pengaturan.\n'
            '2. Pilih usaha, lalu pilih cabang tertentu atau Semua Cabang (khusus Owner).\n'
            '3. Data langsung mengikuti cabang aktif: inventaris, antrean, kasir, dan laporan.\n\n'
            'Pada mode Semua Cabang, daftar & laporan digabung untuk Owner. Form yang menulis data (transaksi, pengeluaran, import, shift) tetap wajib memilih cabang tujuan.',
      ),
      HelpTopic(
        id: 'isolasi-cabang',
        title: 'Isolasi Data Antar Cabang',
        summary: 'Setiap transaksi dan unit terikat ke satu cabang.',
        keywords: ['isolasi', 'data cabang', 'akses ditolak', '403', 'tenant'],
        body:
            '• Setiap transaksi, unit, shift, dan pengeluaran terikat pada satu cabang.\n'
            '• Staf hanya melihat data cabang yang ditugaskan; permintaan ke cabang lain ditolak (403 Akses cabang ditolak).\n'
            '• Owner dapat berpindah cabang kapan saja tanpa kehilangan data.\n'
            '• Jangan memakai akun staf untuk mengakses cabang lain — minta Owner memindahkan penugasan bila perlu.',
      ),
    ],
  ),
];

/// Returns categories whose title or topics match [query].
///
/// A category title match keeps all of its topics; otherwise only matching
/// topics are kept and empty categories are dropped.
List<HelpCategory> searchHelpCategories(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return helpCategories;

  final results = <HelpCategory>[];
  for (final category in helpCategories) {
    if (category.title.toLowerCase().contains(q)) {
      results.add(category);
      continue;
    }
    final matchingTopics = category.topics
        .where((topic) => topic.matches(q))
        .toList();
    if (matchingTopics.isNotEmpty) {
      results.add(
        HelpCategory(
          id: category.id,
          title: category.title,
          icon: category.icon,
          topics: matchingTopics,
        ),
      );
    }
  }
  return results;
}
