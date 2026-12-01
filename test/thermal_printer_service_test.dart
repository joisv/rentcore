import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/core/services/printer_bluetooth_driver.dart';
import 'package:sewakasir/core/services/thermal_printer_service.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';

void main() {
  group('PlatformBluetoothDriver payload encoding', () {
    test('converts Uint8List to a plain List<int> the plugin can cast to List<Int>', () {
      final source = Uint8List.fromList([0x1B, 0x40, 0x41, 0xFF]);
      final payload = PlatformBluetoothDriver.toPluginPayload(source);

      expect(payload, isNot(isA<Uint8List>()));
      expect(payload, equals([0x1B, 0x40, 0x41, 0xFF]));

      // StandardMessageCodec encodes Uint8List as byte[] (type 8) and a
      // plain List as a generic list (type 12). The plugin needs the latter.
      const codec = StandardMessageCodec();
      final encoded = codec.encodeMessage(payload)!;
      expect(encoded.getUint8(0), equals(12));
      final encodedRaw = codec.encodeMessage(source)!;
      expect(encodedRaw.getUint8(0), equals(8));
    });
  });

  group('ThermalPrinterModels Serialization & Defaults Tests', () {
    test('ReceiptCustomizationSettings initializes with default values', () {
      const settings = ReceiptCustomizationSettings();
      expect(settings.paperWidth, equals(ReceiptPaperWidth.mm58));
      expect(settings.printMode, equals(PrintMode.normal));
      expect(settings.headerAlignment, equals(ReceiptHeaderAlignment.center));
      expect(settings.showCashierName, isTrue);
      expect(settings.showCustomerPhone, isTrue);
      expect(settings.maskCustomerPhone, isTrue);
      expect(settings.showQrBarcode, isTrue);
      expect(settings.separatorStyle, equals('dash'));
    });

    test('ReceiptCustomizationSettings serializes to and from JSON accurately', () {
      final original = const ReceiptCustomizationSettings(
        paperWidth: ReceiptPaperWidth.mm80,
        printMode: PrintMode.echo,
        customShopName: 'SKYRENTAL BALI',
        customBranchName: 'Cabang Kuta',
        storeAddress: 'Jl. Sunset Road 88',
        storePhone: '081299998888',
        headerAlignment: ReceiptHeaderAlignment.left,
        showCashierName: false,
        showCustomerPhone: true,
        maskCustomerPhone: false,
        showCollateralInfo: true,
        showReturnTerms: true,
        showQrBarcode: false,
        showChangeDue: true,
        showPenaltyDetails: true,
        customFooterMessage: 'Terima kasih telah menyewa!',
        returnTermsText: 'Denda 50rb per jam.',
        compactSpacing: true,
        separatorStyle: 'double',
      );

      final jsonMap = original.toJson();
      final restored = ReceiptCustomizationSettings.fromJson(jsonMap);

      expect(restored.paperWidth, equals(ReceiptPaperWidth.mm80));
      expect(restored.printMode, equals(PrintMode.echo));
      expect(restored.customShopName, equals('SKYRENTAL BALI'));
      expect(restored.customBranchName, equals('Cabang Kuta'));
      expect(restored.storeAddress, equals('Jl. Sunset Road 88'));
      expect(restored.storePhone, equals('081299998888'));
      expect(restored.headerAlignment, equals(ReceiptHeaderAlignment.left));
      expect(restored.showCashierName, isFalse);
      expect(restored.showCustomerPhone, isTrue);
      expect(restored.maskCustomerPhone, isFalse);
      expect(restored.showQrBarcode, isFalse);
      expect(restored.separatorStyle, equals('double'));
    });

    test('ThermalPrinterDevice serializes and deserializes', () {
      const device = ThermalPrinterDevice(
        name: 'Panda PRJ-58D',
        address: '11:22:33:44:55:66',
        isConnected: true,
        rssi: -65,
        isBonded: true,
        deviceType: 'classic',
      );

      final json = device.toJson();
      final restored = ThermalPrinterDevice.fromJson(json);

      expect(restored.name, equals('Panda PRJ-58D'));
      expect(restored.address, equals('11:22:33:44:55:66'));
      expect(restored.isConnected, isTrue);
      expect(restored.rssi, equals(-65));
      expect(restored.isBonded, isTrue);
    });
  });

  group('ThermalPrinterService Layout Engine Tests', () {
    late ThermalPrinterService service;

    setUp(() {
      service = ThermalPrinterService();
      service.setDriver(MockPrinterDriver());
    });

    test('generates valid ESC/POS rental booking slip bytes (58mm)', () {
      const settings = ReceiptCustomizationSettings(
        paperWidth: ReceiptPaperWidth.mm58,
        customShopName: 'RENTCORE ELECTRONICS',
        customBranchName: 'Cabang Mataram',
      );

      final doc = ReceiptDocumentData(
        storeName: 'RENTCORE ELECTRONICS',
        branchName: 'Cabang Mataram',
        title: 'STRUK SEWA PERANGKAT',
        transactionCode: 'RC-202610-0099',
        bookingCode: 'RC-202610-0099',
        printedAt: '2026-10-17 14:00',
        cashierName: 'Budi Kasir',
        customerName: 'Ahmad Dahlan',
        customerPhone: '081234567890',
        rentalPeriodLabel: '24 Jam - s/d 18 Okt 2026, 15:00',
        collateralSummary: 'KTP Fisik - Slot A1',
        items: const [
          ReceiptDocumentItem(
            name: 'iPhone 15 Pro Max 256GB',
            variantOrCode: 'IMEI358999001122',
            unitPrice: 350000,
            totalPrice: 350000,
          ),
        ],
        subtotal: 350000,
        discount: 50000,
        totalAmount: 300000,
        paidAmount: 350000,
        changeAmount: 50000,
        paymentMethodLabel: 'Tunai',
      ).applySettings(settings);

      final bytes = service.buildReceiptBytes(doc);
      expect(bytes, isNotEmpty);
      // ESC @ (init)
      expect(bytes[0], equals(0x1B));
      expect(bytes[1], equals(0x40));
      // GS V 1 (cut)
      expect(bytes[bytes.length - 3], equals(0x1D));
      expect(bytes[bytes.length - 2], equals(0x56));
      expect(bytes[bytes.length - 1], equals(0x01));

      // Contains masked phone
      final rawString = utf8.decode(bytes, allowMalformed: true);
      expect(rawString, contains('0812****7890'));
      expect(rawString, contains('RC-202610-0099'));
      expect(rawString, contains('iPhone 15 Pro Max'));
    });

    test('generates valid ESC/POS POS payment slip bytes (80mm)', () {
      const settings = ReceiptCustomizationSettings(
        paperWidth: ReceiptPaperWidth.mm80,
        customShopName: 'RENTCORE BALI',
        customBranchName: 'Cabang Kuta',
        separatorStyle: 'double',
      );

      final doc = ReceiptDocumentData(
        storeName: 'RENTCORE BALI',
        branchName: 'Cabang Kuta',
        title: 'STRUK TRANSAKSI POS',
        transactionCode: 'INV-202610-7711',
        bookingCode: 'RC-202610-0088',
        printedAt: '2026-10-17 14:30',
        cashierName: 'Dewi',
        customerName: 'Siti Rahma',
        items: const [],
        subtotal: 450000,
        totalAmount: 450000,
        paidAmount: 450000,
        paymentMethodLabel: 'QRIS BCA',
      ).applySettings(settings);

      final bytes = service.buildReceiptBytes(doc);
      expect(bytes, isNotEmpty);
      expect(bytes[0], equals(0x1B));
      expect(bytes[1], equals(0x40));

      final rawString = utf8.decode(bytes, allowMalformed: true);
      expect(rawString, contains('INV-202610-7711'));
      expect(rawString, contains('QRIS BCA'));
      expect(rawString, contains('LUNAS'));
    });

    test('generates valid ESC/POS rental return slip bytes', () {
      const settings = ReceiptCustomizationSettings(
        paperWidth: ReceiptPaperWidth.mm58,
      );

      final doc = ReceiptDocumentData(
        storeName: 'Toko Rental',
        branchName: 'Cabang Pusat',
        title: 'BUKTI PENGEMBALIAN UNIT',
        transactionCode: 'RC-202610-0033',
        bookingCode: 'RC-202610-0033',
        printedAt: '2026-10-17 16:00',
        cashierName: 'Rudi',
        customerName: 'Bambang',
        rentalPeriodLabel: 'Kondisi: Grade A (Mulus)',
        collateralSummary: 'KTP DIKEMBALIKAN',
        items: const [
          ReceiptDocumentItem(
            name: 'Sony A7IV Mirrorless',
            unitPrice: 0,
            totalPrice: 0,
          ),
        ],
        subtotal: 0,
        penaltyAmount: 75000,
        totalAmount: 75000,
        paidAmount: 75000,
        paymentMethodLabel: 'Tunai',
      ).applySettings(settings);

      final bytes = service.buildReceiptBytes(doc);
      expect(bytes, isNotEmpty);

      final rawString = utf8.decode(bytes, allowMalformed: true);
      expect(rawString, contains('Grade A (Mulus)'));
      expect(rawString, contains('KTP DIKEMBALIKAN'));
      expect(rawString, contains('75.000'));
    });

    test('generates valid diagnostic test receipt bytes', () {
      const settings = ReceiptCustomizationSettings(
        paperWidth: ReceiptPaperWidth.mm58,
        printMode: PrintMode.normal,
      );

      final bytes = service.buildTestSlipBytes(settings);
      expect(bytes, isNotEmpty);

      final rawString = utf8.decode(bytes, allowMalformed: true);
      expect(rawString, contains('TEST PRINT THERMAL'));
      expect(rawString, contains('Thermal Printer Diagnostic'));
      expect(rawString, contains('TEST-PRINT-OK'));
    });

    test('verifies Normal and Echo print modes execution', () async {
      SharedPreferences.setMockInitialValues({});
      service.setConnectedDevice(const ThermalPrinterDevice(
        name: 'Test Thermal Printer',
        address: '00:11:22:33:44:55',
        isConnected: true,
      ));

      final testBytes = service.buildTestSlipBytes(const ReceiptCustomizationSettings());

      // 1. Normal mode
      final normalResult = await service.sendPrintJob(testBytes, PrintMode.normal);
      expect(normalResult, isTrue);

      // 2. Echo mode (physical transmission with compact log)
      final echoResult = await service.sendPrintJob(testBytes, PrintMode.echo);
      expect(echoResult, isTrue);
      expect(service.lastEchoLog, contains('ECHO OK'));

      // 3. Disconnected printer in Normal mode should fail
      service.setConnectedDevice(null);
      final disconnectedResult = await service.sendPrintJob(testBytes, PrintMode.normal);
      expect(disconnectedResult, isFalse);
      expect(service.lastError, equals('Belum ada printer yang dipilih.'));

      // 4. Disconnected printer in Echo mode should also fail (physical transmission required)
      final echoWithoutPrinter = await service.sendPrintJob(testBytes, PrintMode.echo);
      expect(echoWithoutPrinter, isFalse);
      expect(service.lastError, equals('Belum ada printer yang dipilih.'));
    });

    test('auto-reconnects when socket dropped and sets error if connection fails', () async {
      service.setConnectedDevice(const ThermalPrinterDevice(
        name: 'Sleeping Printer',
        address: '99:88:77:66:55:44',
        isConnected: true,
      ));

      // 1. Connection failure during auto-reconnect
      service.setDriver(_FailingConnectMockDriver());
      final testBytes = service.buildTestSlipBytes(const ReceiptCustomizationSettings());
      final failedResult = await service.sendPrintJob(testBytes, PrintMode.normal);
      expect(failedResult, isFalse);
      expect(service.lastError, contains('Gagal terhubung ke Sleeping Printer'));

      // 2. Write failure when connected
      service.setDriver(_FailingWriteMockDriver());
      final writeFailedResult = await service.sendPrintJob(testBytes, PrintMode.normal);
      expect(writeFailedResult, isFalse);
      expect(service.lastError, contains('Gagal mengirim data cetak ke printer'));
    });

    test('buildReceiptBytes generates standard and compact echo documents retaining essential fields', () {
      const settings = ReceiptCustomizationSettings(
        paperWidth: ReceiptPaperWidth.mm58,
        customShopName: 'RENTCORE BALI',
        customBranchName: 'Cabang Kuta',
        storePhone: '081234567890',
        storeAddress: 'Jl. Legian No. 1',
      );
      final stdDoc = ReceiptDocumentData.sample(
        const BusinessState(),
        settings: settings,
      );
      final echoDoc = ReceiptDocumentData.sample(
        const BusinessState(),
        settings: settings,
        modeOverride: PrintMode.echo,
      );

      final stdBytes = service.buildReceiptBytes(stdDoc);
      final echoBytes = service.buildReceiptBytes(echoDoc);
      expect(stdBytes, isNotEmpty);
      expect(echoBytes, isNotEmpty);

      // Standard mode emits double-size header (GS ! 0x11); Echo mode omits it
      expect(_containsSublist(stdBytes, ThermalPrinterService.cmdDoubleSize), isTrue);
      expect(_containsSublist(echoBytes, ThermalPrinterService.cmdDoubleSize), isFalse);

      final echoText = latin1.decode(echoBytes);
      expect(echoText, contains('RENTCORE BALI'));
      expect(echoText, contains('TOTAL'));
      expect(echoText, contains('Kembalian'));
    });

    test('buildClosingShiftSlipBytes encodes shift and cash drawer reconciliation accurately', () {
      final bytes = service.buildClosingShiftSlipBytes(
        branchName: 'Cabang Utama Mataram',
        cashierName: 'Budi Kasir',
        date: '26 Okt 2026 20:00',
        totalTransactions: 15,
        totalRevenue: 2500000,
        paymentBreakdown: {
          'Tunai': 1500000,
          'QRIS': 1000000,
        },
        openingCashFloat: 500000,
        netCashRevenue: 1500000,
        cashDrawerExpenses: 100000,
        expectedCashInDrawer: 1900000,
        shiftNumber: 'SHIFT-001',
      );

      final rawString = utf8.decode(bytes, allowMalformed: true);
      expect(rawString, contains('LAPORAN CLOSING SHIFT'));
      expect(rawString, contains('Cabang Utama Mataram'));
      expect(rawString, contains('Shift: SHIFT-001'));
      expect(rawString, contains('Budi Kasir'));
      expect(rawString, contains('Total Transaksi'));
      expect(rawString, contains('15'));
      expect(rawString, contains('REKONSILIASI KAS LACI'));
      expect(rawString, contains('Modal Awal Laci'));
      expect(rawString, contains('Kas Masuk Bersih'));
      expect(rawString, contains('Beban Kas Laci'));
      expect(rawString, contains('FISIK KAS SISTEM'));
    });

    test('supports dynamic tenant branding, clean empty fallbacks, extraFeedLines, raster QR, and reprint header', () {
      const settings = ReceiptCustomizationSettings(
        paperWidth: ReceiptPaperWidth.mm58,
        extraFeedLines: 5,
        useRasterQr: true,
        customFooterMessage: 'Terima kasih banyak!',
      );
      final doc = ReceiptDocumentData(
        storeName: 'Lombok Camera Rent',
        branchName: 'Cabang Senggigi',
        storeAddress: '',
        storePhone: '081900001111',
        title: 'STRUK TRANSAKSI POS',
        isReprint: true,
        transactionCode: 'INV-9988',
        bookingCode: 'LCR-001',
        printedAt: '2026-10-17 16:00',
        cashierName: 'Kasir',
        customerName: 'Rina',
        items: const [],
        subtotal: 250000,
        totalAmount: 250000,
        paidAmount: 250000,
        paymentMethodLabel: 'Tunai',
        qrData: 'LCR-001',
      ).applySettings(settings);

      final docBytes = service.buildReceiptBytes(doc);
      final rawText = latin1.decode(docBytes);

      expect(rawText, contains('Lombok Camera Rent'));
      expect(rawText, contains('Cabang Senggigi'));
      expect(rawText, contains('Telp: 081900001111'));
      expect(rawText, contains('[CETAK ULANG]'));
      expect(rawText, contains('Terima kasih banyak!'));
      expect(rawText, isNot(contains('RENTCORE')));
      // Raster QR emits GS v 0 (0x1D, 0x76, 0x30, 0x00) instead of native GS ( k (0x1D, 0x28, 0x6B)
      expect(_containsSublist(docBytes, const [0x1D, 0x76, 0x30, 0x00]), isTrue);
      expect(_containsSublist(docBytes, const [0x1D, 0x28, 0x6B]), isFalse);
      // Extra feed lines = 5 (0x1B, 0x64, 0x05) before GS V 1 (0x1D, 0x56, 0x01)
      expect(docBytes.sublist(docBytes.length - 6), equals([0x1B, 0x64, 0x05, 0x1D, 0x56, 0x01]));
    });

    test('silently auto-reconnects from saved SharedPreferences mac_address and handles permission denial cleanly', () async {
      SharedPreferences.setMockInitialValues({
        'mac_address': 'AA:BB:CC:DD:EE:FF',
        'printer_name': 'Saved Portable 58',
      });
      service.setConnectedDevice(null);
      final testBytes = service.buildTestSlipBytes(const ReceiptCustomizationSettings());

      // Silent hydrate + reconnect succeeds
      final ok = await service.sendPrintJob(testBytes, PrintMode.normal);
      expect(ok, isTrue);
      expect(service.connectedDevice?.address, equals('AA:BB:CC:DD:EE:FF'));
      expect(service.connectedDevice?.name, equals('Saved Portable 58'));

      // Permission denial returns false with clean error and does not throw
      service.setDriver(_DeniedPermissionMockDriver());
      final denied = await service.sendPrintJob(testBytes, PrintMode.normal);
      expect(denied, isFalse);
      expect(service.lastError, contains('Izin Bluetooth ditolak'));
    });
  });
}

bool _containsSublist(List<int> haystack, List<int> needle) {
  if (needle.isEmpty) return true;
  for (int i = 0; i <= haystack.length - needle.length; i++) {
    var matched = true;
    for (int j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        matched = false;
        break;
      }
    }
    if (matched) return true;
  }
  return false;
}

class _DeniedPermissionMockDriver extends MockPrinterDriver {
  @override
  Future<bool> checkAndRequestPermissions() async => false;
}

class _FailingConnectMockDriver extends MockPrinterDriver {
  @override
  Future<bool> isConnected() async => false;

  @override
  Future<bool> connect(String address) async => false;
}

class _FailingWriteMockDriver extends MockPrinterDriver {
  @override
  Future<bool> isConnected() async => true;

  @override
  Future<bool> writeBytes(Uint8List bytes) async => false;
}
