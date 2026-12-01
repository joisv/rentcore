import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:qr/qr.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/receipt_document_data.dart';
import '../models/thermal_printer_models.dart';
import '../utils/currency_formatter.dart';
import 'printer_bluetooth_driver.dart';
import 'thermal_receipt_escpos_builder.dart';

export '../models/receipt_document_data.dart';
export '../models/thermal_printer_models.dart';
export 'thermal_receipt_escpos_builder.dart';

class ThermalPrinterService {
  static final ThermalPrinterService _instance = ThermalPrinterService._internal();
  factory ThermalPrinterService() => _instance;
  ThermalPrinterService._internal();

  PrinterBluetoothDriver _driver = PlatformBluetoothDriver();

  /// Set the active Bluetooth driver (useful for tests or mocking).
  void setDriver(PrinterBluetoothDriver driver) {
    _driver = driver;
  }

  PrinterBluetoothDriver get driver => _driver;

  ThermalPrinterDevice? _connectedDevice;
  String? _lastError;
  String? _lastEchoLog;

  ThermalPrinterDevice? get connectedDevice => _connectedDevice;
  String? get lastError => _lastError;
  String? get lastEchoLog => _lastEchoLog;

  void setConnectedDevice(ThermalPrinterDevice? device) {
    _connectedDevice = device;
  }

  // --- ESC/POS Command Constants ---
  static const List<int> cmdInit = [0x1B, 0x40]; // ESC @
  static const List<int> cmdAlignLeft = [0x1B, 0x61, 0x00]; // ESC a 0
  static const List<int> cmdAlignCenter = [0x1B, 0x61, 0x01]; // ESC a 1
  static const List<int> cmdAlignRight = [0x1B, 0x61, 0x02]; // ESC a 2
  static const List<int> cmdBoldOn = [0x1B, 0x45, 0x01]; // ESC E 1
  static const List<int> cmdBoldOff = [0x1B, 0x45, 0x00]; // ESC E 0
  static const List<int> cmdDoubleSize = [0x1D, 0x21, 0x11]; // GS ! 0x11
  static const List<int> cmdNormalSize = [0x1D, 0x21, 0x00]; // GS ! 0x00
  static const List<int> cmdFeed3Lines = [0x1B, 0x64, 0x03]; // ESC d 3
  static const List<int> cmdFeed1Line = [0x1B, 0x64, 0x01]; // ESC d 1
  static const List<int> cmdCutPaper = [0x1D, 0x56, 0x01]; // GS V 1 (Partial Cut)

  // =========================================================================
  // Unified Receipt Pipeline (Single Source of Truth)
  // =========================================================================

  /// Builds ESC/POS bytes directly from the unified [ReceiptDocumentData] model.
  Uint8List buildReceiptBytes(ReceiptDocumentData data) {
    return ThermalReceiptEscPosBuilder.build(data);
  }

  /// Prints a unified [ReceiptDocumentData] directly via [ThermalReceiptEscPosBuilder]
  /// so physical thermal prints match `UnifiedThermalReceiptPreview` 1:1.
  Future<bool> printReceipt(ReceiptDocumentData data) async {
    final bytes = ThermalReceiptEscPosBuilder.build(data);
    return sendPrintJob(bytes, data.printMode);
  }

  // ==========================================
  // 1. Voucher Slip
  // ==========================================
  Uint8List buildVoucherSlipBytes({
    required String shopName,
    required String branchName,
    required String voucherCode,
    required double discountPercentage,
    required double minTransaction,
    required String validUntil,
    String? branchAddress,
    String? branchPhone,
    ReceiptCustomizationSettings? settings,
  }) {
    final effectiveSettings = settings ?? const ReceiptCustomizationSettings();
    final resolvedShop = effectiveSettings.customShopName.trim().isNotEmpty
        ? effectiveSettings.customShopName.trim()
        : (shopName.trim().isNotEmpty ? shopName.trim() : 'Toko Rental');
    final resolvedBranch = effectiveSettings.customBranchName.trim().isNotEmpty
        ? effectiveSettings.customBranchName.trim()
        : (branchName.trim().isNotEmpty ? branchName.trim() : 'Cabang Utama');
    final resolvedAddress = effectiveSettings.storeAddress.trim().isNotEmpty
        ? effectiveSettings.storeAddress.trim()
        : (branchAddress?.trim() ?? '');
    final resolvedPhone = effectiveSettings.storePhone.trim().isNotEmpty
        ? effectiveSettings.storePhone.trim()
        : (branchPhone?.trim() ?? '');
    final width = effectiveSettings.paperWidth.columns;
    final dividerChar = effectiveSettings.separatorStyle == 'double' ? '=' : '-';
    final divider = dividerChar * width;

    final builder = BytesBuilder();
    builder.add(cmdInit);
    builder.add(cmdAlignCenter);
    builder.add(cmdBoldOn);
    builder.add(cmdDoubleSize);
    builder.add(ThermalReceiptEscPosBuilder.encode('$resolvedShop\n'));
    builder.add(cmdNormalSize);
    builder.add(cmdBoldOff);
    builder.add(ThermalReceiptEscPosBuilder.encode('$resolvedBranch\n'));
    if (resolvedAddress.isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('$resolvedAddress\n'));
    }
    if (resolvedPhone.isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('Telp: $resolvedPhone\n'));
    }
    builder.add(ThermalReceiptEscPosBuilder.encode('$divider\n'));

    builder.add(cmdBoldOn);
    builder.add(ThermalReceiptEscPosBuilder.encode('VOUCHER DISKON SPESIAL\n'));
    builder.add(cmdDoubleSize);
    builder.add(ThermalReceiptEscPosBuilder.encode('${discountPercentage.toInt()}% OFF\n'));
    builder.add(cmdNormalSize);
    builder.add(cmdBoldOff);
    builder.add(ThermalReceiptEscPosBuilder.encode('$divider\n'));

    builder.add(cmdAlignLeft);
    builder.add(ThermalReceiptEscPosBuilder.encode('Kode Voucher  : $voucherCode\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('Min. Transaksi: Rp ${CurrencyFormatter.formatNumber(minTransaction)}\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('Berlaku s/d   : $validUntil\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('$divider\n'));

    builder.add(cmdAlignCenter);
    builder.add(
      buildQrCodeBytes(
        voucherCode,
        paperWidth: effectiveSettings.paperWidth,
        useRasterQr: effectiveSettings.useRasterQr,
      ),
    );
    builder.add(ThermalReceiptEscPosBuilder.encode('\n$voucherCode\n\n'));

    builder.add(ThermalReceiptEscPosBuilder.encode('* Tunjukkan slip fisik ini atau\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('  scan QR Code saat sewa gadget.\n'));
    if (effectiveSettings.customFooterMessage.trim().isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('${effectiveSettings.customFooterMessage.trim()}\n'));
    } else {
      builder.add(ThermalReceiptEscPosBuilder.encode('Terima kasih atas kunjungan Anda!\n'));
    }
    builder.add(ThermalReceiptEscPosBuilder.encode('${'=' * width}\n'));

    builder.add(_buildFeedLinesCmd(effectiveSettings.extraFeedLines));
    builder.add(cmdCutPaper);

    return builder.toBytes();
  }

  // ==========================================
  // 2. Closing Shift Slip (58mm/80mm Aware)
  // ==========================================
  Uint8List buildClosingShiftSlipBytes({
    required String branchName,
    required String cashierName,
    required String date,
    required int totalTransactions,
    required double totalRevenue,
    required Map<String, double> paymentBreakdown,
    ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm58,
    String? openedAt,
    String? closedAt,
    double? openingCashFloat,
    double? netCashRevenue,
    double? nonCashInflow,
    double? cashDrawerExpenses,
    double? expectedCashInDrawer,
    double? actualCashCounted,
    double? cashDifference,
    String? shiftNumber,
    String? shopName,
    String? branchAddress,
    String? branchPhone,
    ReceiptCustomizationSettings? settings,
  }) {
    final effectiveWidth = settings?.paperWidth ?? paperWidth;
    final builder = BytesBuilder();
    final width = effectiveWidth.columns;
    final doubleDivider = '=' * width;
    final singleDivider = '-' * width;

    final resolvedShop = (settings?.customShopName.trim().isNotEmpty == true)
        ? settings!.customShopName.trim()
        : (shopName?.trim().isNotEmpty == true ? shopName!.trim() : '');
    final resolvedBranch = (settings?.customBranchName.trim().isNotEmpty == true)
        ? settings!.customBranchName.trim()
        : (branchName.trim().isNotEmpty ? branchName.trim() : 'Cabang Utama');
    final resolvedAddress = (settings?.storeAddress.trim().isNotEmpty == true)
        ? settings!.storeAddress.trim()
        : (branchAddress?.trim() ?? '');
    final resolvedPhone = (settings?.storePhone.trim().isNotEmpty == true)
        ? settings!.storePhone.trim()
        : (branchPhone?.trim() ?? '');

    builder.add(cmdInit);
    builder.add(cmdAlignCenter);
    builder.add(cmdBoldOn);
    builder.add(cmdDoubleSize);
    if (resolvedShop.isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('$resolvedShop\n'));
      builder.add(cmdNormalSize);
      builder.add(ThermalReceiptEscPosBuilder.encode('LAPORAN CLOSING SHIFT\n'));
    } else {
      builder.add(ThermalReceiptEscPosBuilder.encode('LAPORAN CLOSING SHIFT\n'));
      builder.add(cmdNormalSize);
    }
    builder.add(cmdBoldOff);
    builder.add(ThermalReceiptEscPosBuilder.encode('$resolvedBranch\n'));
    if (resolvedAddress.isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('$resolvedAddress\n'));
    }
    if (resolvedPhone.isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('Telp: $resolvedPhone\n'));
    }
    if (shiftNumber != null && shiftNumber.isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('Shift: $shiftNumber\n'));
    }
    builder.add(ThermalReceiptEscPosBuilder.encode('$doubleDivider\n'));

    builder.add(cmdAlignLeft);
    builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Tanggal', date, width)}\n'));
    if (openedAt != null && openedAt.isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Buka Shift', openedAt, width)}\n'));
    }
    if (closedAt != null && closedAt.isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Tutup Shift', closedAt, width)}\n'));
    }
    builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Kasir', cashierName, width)}\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('$singleDivider\n'));

    builder.add(cmdBoldOn);
    builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Total Transaksi', '$totalTransactions', width)}\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Total Omset', 'Rp ${CurrencyFormatter.formatNumber(totalRevenue)}', width)}\n'));
    builder.add(cmdBoldOff);
    if (nonCashInflow != null && nonCashInflow > 0) {
      builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Kas Non-Tunai', 'Rp ${CurrencyFormatter.formatNumber(nonCashInflow)}', width)}\n'));
    }
    builder.add(ThermalReceiptEscPosBuilder.encode('$singleDivider\n'));

    builder.add(ThermalReceiptEscPosBuilder.encode('RINCIAN METODE PEMBAYARAN:\n'));
    paymentBreakdown.forEach((method, amount) {
      final prefix = amount < 0 ? '-Rp ' : 'Rp ';
      final line = ThermalReceiptEscPosBuilder.formatTwoColumn(method, '$prefix${CurrencyFormatter.formatNumber(amount.abs())}', width);
      builder.add(ThermalReceiptEscPosBuilder.encode('$line\n'));
    });

    if (expectedCashInDrawer != null) {
      builder.add(ThermalReceiptEscPosBuilder.encode('$singleDivider\n'));
      builder.add(cmdBoldOn);
      builder.add(ThermalReceiptEscPosBuilder.encode('REKONSILIASI KAS LACI:\n'));
      builder.add(cmdBoldOff);
      if (openingCashFloat != null && openingCashFloat > 0) {
        builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Modal Awal Laci', 'Rp ${CurrencyFormatter.formatNumber(openingCashFloat)}', width)}\n'));
      }
      if (netCashRevenue != null) {
        builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Kas Masuk Bersih', 'Rp ${CurrencyFormatter.formatNumber(netCashRevenue)}', width)}\n'));
      }
      if (cashDrawerExpenses != null && cashDrawerExpenses > 0) {
        builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Beban Kas Laci', '-Rp ${CurrencyFormatter.formatNumber(cashDrawerExpenses)}', width)}\n'));
      }
      builder.add(ThermalReceiptEscPosBuilder.encode('$singleDivider\n'));
      builder.add(cmdBoldOn);
      builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('FISIK KAS SISTEM', 'Rp ${CurrencyFormatter.formatNumber(expectedCashInDrawer)}', width)}\n'));
      if (actualCashCounted != null) {
        builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('FISIK KAS DIHITUNG', 'Rp ${CurrencyFormatter.formatNumber(actualCashCounted)}', width)}\n'));
      }
      if (cashDifference != null) {
        final diffPrefix = cashDifference < 0 ? '-Rp ' : (cashDifference > 0 ? '+Rp ' : 'Rp ');
        builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('SELISIH KAS', '$diffPrefix${CurrencyFormatter.formatNumber(cashDifference.abs())}', width)}\n'));
      }
      builder.add(cmdBoldOff);
    }

    builder.add(ThermalReceiptEscPosBuilder.encode('$doubleDivider\n'));

    builder.add(cmdAlignCenter);
    builder.add(ThermalReceiptEscPosBuilder.encode('Tanda Tangan Kasir / Supervisor\n\n\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('( ____________________ )\n'));
    if (settings != null && settings.customFooterMessage.trim().isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('\n${settings.customFooterMessage.trim()}\n'));
    }

    builder.add(_buildFeedLinesCmd(settings?.extraFeedLines ?? 3));
    builder.add(cmdCutPaper);

    return builder.toBytes();
  }

  // =========================================================================
  // 3. Test Receipt Slip (Hardware verification, fonts, paper width)
  // =========================================================================
  Uint8List buildTestSlipBytes(ReceiptCustomizationSettings settings) {
    final builder = BytesBuilder();
    final width = settings.paperWidth.columns;
    final dividerChar = settings.separatorStyle == 'double' ? '=' : '-';
    final divider = dividerChar * width;
    final headerTitle = settings.customShopName.trim().isNotEmpty
        ? settings.customShopName.trim()
        : 'TEST PRINT THERMAL';

    builder.add(cmdInit);

    builder.add(cmdAlignCenter);
    builder.add(cmdBoldOn);
    builder.add(cmdDoubleSize);
    builder.add(ThermalReceiptEscPosBuilder.encode('$headerTitle\n'));
    builder.add(cmdNormalSize);
    builder.add(cmdBoldOff);
    if (settings.customBranchName.trim().isNotEmpty) {
      builder.add(ThermalReceiptEscPosBuilder.encode('${settings.customBranchName.trim()}\n'));
    }
    builder.add(ThermalReceiptEscPosBuilder.encode('Thermal Printer Diagnostic\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('$divider\n'));

    builder.add(cmdAlignLeft);
    builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Lebar Kertas', settings.paperWidth.label, width)}\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Mode Cetak', settings.printMode.name.toUpperCase(), width)}\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Total Kolom', '$width Karakter', width)}\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Feed Akhir', '${settings.extraFeedLines} Baris', width)}\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('${ThermalReceiptEscPosBuilder.formatTwoColumn('Mode QR', settings.useRasterQr ? 'Raster Bitmap' : 'ESC/POS Native', width)}\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('$divider\n'));

    builder.add(ThermalReceiptEscPosBuilder.encode('1. Teks Biasa: ABCDEFGHIJKLMNOPQRSTUVWXYZ\n'));
    builder.add(cmdBoldOn);
    builder.add(ThermalReceiptEscPosBuilder.encode('2. Teks Bold: 0123456789 (Angka Tebal)\n'));
    builder.add(cmdBoldOff);

    builder.add(cmdAlignLeft);
    builder.add(ThermalReceiptEscPosBuilder.encode('Format: Teks Rata Kiri\n'));
    builder.add(cmdAlignCenter);
    builder.add(ThermalReceiptEscPosBuilder.encode('Format: Teks Rata Tengah\n'));
    builder.add(cmdAlignRight);
    builder.add(ThermalReceiptEscPosBuilder.encode('Format: Teks Rata Kanan\n'));
    builder.add(cmdAlignLeft);
    builder.add(ThermalReceiptEscPosBuilder.encode('$divider\n'));

    String ruler = '';
    for (int i = 1; i <= width; i++) {
      ruler += (i % 10).toString();
    }
    builder.add(ThermalReceiptEscPosBuilder.encode('Ruler: $ruler\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('$divider\n'));

    if (settings.showQrBarcode) {
      builder.add(cmdAlignCenter);
      builder.add(
        buildQrCodeBytes(
          'TEST-PRINT-OK',
          paperWidth: settings.paperWidth,
          useRasterQr: settings.useRasterQr,
        ),
      );
      builder.add(ThermalReceiptEscPosBuilder.encode('TEST-PRINT-OK\n\n'));
    }

    builder.add(cmdAlignCenter);
    builder.add(ThermalReceiptEscPosBuilder.encode('Hardware siap & berfungsi baik!\n'));
    builder.add(ThermalReceiptEscPosBuilder.encode('$divider\n'));

    builder.add(_buildFeedLinesCmd(settings.extraFeedLines));
    builder.add(cmdCutPaper);
    return builder.toBytes();
  }

  List<int> _buildFeedLinesCmd(int lines) {
    final clamped = lines.clamp(0, 15);
    if (clamped == 0) return const [];
    return [0x1B, 0x64, clamped];
  }

  // --- QR Code ESC/POS Builder ---
  /// Builds ESC/POS bytes for a QR code, choosing either native ESC/POS
  /// `GS ( k` or monochrome raster bitmap `GS v 0` when [useRasterQr] is true.
  List<int> buildQrCodeBytes(
    String data, {
    ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm80,
    bool useRasterQr = false,
  }) {
    if (useRasterQr) {
      return _buildQrCodeRasterEscPos(data, paperWidth: paperWidth);
    }
    return _buildQrCodeEscPos(data, paperWidth: paperWidth);
  }

  List<int> _buildQrCodeEscPos(
    String data, {
    ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm80,
  }) {
    final bytes = <int>[];
    final dataBytes = utf8.encode(data);
    final dataLen = dataBytes.length + 3;
    final pL = dataLen % 256;
    final pH = dataLen ~/ 256;
    final moduleSize = paperWidth == ReceiptPaperWidth.mm58 ? 0x04 : 0x06;

    // 1. Model 2: GS ( k 4 0 49 65 50 0
    bytes.addAll([0x1D, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00]);
    // 2. Module Size (size4 for 58mm, size6 for 80mm): GS ( k 3 0 49 67 <moduleSize>
    bytes.addAll([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, moduleSize]);
    // 3. Error Correction Level M: GS ( k 3 0 49 69 49
    bytes.addAll([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31]);
    // 4. Store Data: GS ( k pL pH 49 80 48 <data>
    bytes.addAll([0x1D, 0x28, 0x6B, pL, pH, 0x31, 0x50, 0x30]);
    bytes.addAll(dataBytes);
    // 5. Print Symbol: GS ( k 3 0 49 81 48
    bytes.addAll([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30]);

    return bytes;
  }

  /// Renders [data] to a monochrome [img.Image] and encodes it with ESC/POS
  /// `GS v 0` raster bit-image commands for low-cost ESC/POS printers that
  /// lack native `GS ( k` QR firmware support.
  List<int> _buildQrCodeRasterEscPos(
    String data, {
    ReceiptPaperWidth paperWidth = ReceiptPaperWidth.mm80,
  }) {
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(qrCode);
    final moduleCount = qrImage.moduleCount;
    final targetPx = paperWidth == ReceiptPaperWidth.mm58 ? 192 : 256;
    final modulePx = (targetPx ~/ (moduleCount + 4)).clamp(3, 10);
    final rawSize = moduleCount * modulePx + modulePx * 4;
    // Align width to 8-pixel byte boundary for GS v 0
    final size = ((rawSize + 7) ~/ 8) * 8;
    final offset = (size - moduleCount * modulePx) ~/ 2;

    final bitmap = img.Image(width: size, height: size);
    img.fill(bitmap, color: img.ColorRgb8(255, 255, 255));

    for (var row = 0; row < moduleCount; row++) {
      for (var col = 0; col < moduleCount; col++) {
        if (qrImage.isDark(row, col)) {
          final x0 = offset + col * modulePx;
          final y0 = offset + row * modulePx;
          img.fillRect(
            bitmap,
            x1: x0,
            y1: y0,
            x2: x0 + modulePx - 1,
            y2: y0 + modulePx - 1,
            color: img.ColorRgb8(0, 0, 0),
          );
        }
      }
    }

    return encodeRasterImageEscPos(bitmap);
  }

  /// Encodes a [img.Image] as a 1-bit monochrome ESC/POS `GS v 0` raster image.
  @visibleForTesting
  List<int> encodeRasterImageEscPos(img.Image image) {
    final width = image.width;
    final height = image.height;
    final xBytes = (width + 7) ~/ 8;
    final xL = xBytes & 0xFF;
    final xH = (xBytes >> 8) & 0xFF;
    final yL = height & 0xFF;
    final yH = (height >> 8) & 0xFF;

    final bytes = <int>[0x1D, 0x76, 0x30, 0x00, xL, xH, yL, yH];
    for (var y = 0; y < height; y++) {
      for (var xByte = 0; xByte < xBytes; xByte++) {
        var slice = 0;
        for (var bit = 0; bit < 8; bit++) {
          final x = xByte * 8 + bit;
          if (x < width) {
            final pixel = image.getPixel(x, y);
            final luminance = (0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b);
            if (luminance < 128) {
              slice |= (1 << (7 - bit));
            }
          }
        }
        bytes.add(slice);
      }
    }
    return bytes;
  }

  /// Restores the saved printer from SharedPreferences if [_connectedDevice] is null.
  Future<ThermalPrinterDevice?> loadSavedDeviceFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final deviceJson = prefs.getString('rentcore_printer_saved_device_v1');
      if (deviceJson != null && deviceJson.trim().isNotEmpty) {
        final decoded = json.decode(deviceJson) as Map<String, dynamic>;
        final parsed = ThermalPrinterDevice.fromJson(decoded);
        if (parsed.address.trim().isNotEmpty) return parsed;
      }
      final mac = (prefs.getString('mac_address') ??
              prefs.getString('last_connected_printer_mac') ??
              prefs.getString('selected_printer_device') ??
              '')
          .trim();
      if (mac.isNotEmpty) {
        final name = (prefs.getString('printer_name') ??
                prefs.getString('last_connected_printer_name') ??
                'Thermal Printer')
            .trim();
        return ThermalPrinterDevice(
          name: name.isNotEmpty ? name : 'Thermal Printer',
          address: mac,
        );
      }
    } catch (e) {
      debugPrint('[ThermalPrinterService] loadSavedDeviceFromPrefs error: $e');
    }
    return null;
  }

  // ==========================================
  // Print Job Transmission (Normal vs Echo)
  // ==========================================
  Future<bool> sendPrintJob(Uint8List payload, [PrintMode mode = PrintMode.normal]) async {
    if (mode == PrintMode.echo) {
      _lastEchoLog = 'ECHO OK: ${payload.length} bytes dispatched at ${DateTime.now().toIso8601String()}';
    }

    _connectedDevice ??= await loadSavedDeviceFromPrefs();
    if (_connectedDevice == null || _connectedDevice!.address.trim().isEmpty) {
      _lastError = 'Belum ada printer yang dipilih.';
      return false;
    }

    try {
      final bool hasPermission = await _driver.checkAndRequestPermissions();
      if (!hasPermission) {
        _lastError = 'Izin Bluetooth ditolak. Aktifkan izin Bluetooth di Pengaturan aplikasi.';
        return false;
      }

      final bool btAvailable = await _driver.isBluetoothAvailable();
      if (!btAvailable) {
        _lastError = 'Bluetooth nonaktif. Silakan nyalakan Bluetooth Anda terlebih dahulu.';
        return false;
      }

      final bool socketAlive = await _driver.isConnected();
      if (!socketAlive) {
        final bool reconnected = await _driver.connect(_connectedDevice!.address);
        if (!reconnected) {
          _lastError = 'Gagal terhubung ke ${_connectedDevice!.name}. Pastikan printer menyala dan dalam jangkauan.';
          _connectedDevice = _connectedDevice!.copyWith(isConnected: false);
          return false;
        }
        _connectedDevice = _connectedDevice!.copyWith(isConnected: true);
      }

      final bool success = await _driver.writeBytes(payload);
      if (!success) {
        _lastError = 'Gagal mengirim data cetak ke printer. Periksa status kertas atau koneksi Bluetooth.';
        return false;
      }

      _lastError = null;
      return true;
    } catch (e) {
      _lastError = 'Terjadi kesalahan saat transmisi ke printer: $e';
      return false;
    }
  }
}
