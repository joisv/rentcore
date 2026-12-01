enum ReceiptPaperWidth {
  mm58(columns: 32, label: '58mm (Standar Portabel)'),
  mm80(columns: 48, label: '80mm (Desktop POS)');

  final int columns;
  final String label;
  const ReceiptPaperWidth({required this.columns, required this.label});

  static ReceiptPaperWidth fromName(String? name) {
    if (name == 'mm80' || name == '80mm') return ReceiptPaperWidth.mm80;
    return ReceiptPaperWidth.mm58;
  }
}

enum PrintMode {
  normal(label: 'Normal (Cetak Fisik Bluetooth)', description: 'Mengirim perintah ESC/POS langsung ke printer thermal fisik.'),
  echo(label: 'Echo (Virtual Audit / Dry-Run)', description: 'Simulasi cetak & cermin audit terminal tanpa menghabiskan kertas thermal.');

  final String label;
  final String description;
  const PrintMode({required this.label, required this.description});

  static PrintMode fromName(String? name) {
    if (name == 'echo') return PrintMode.echo;
    return PrintMode.normal;
  }
}

enum PrinterConnectionStatus {
  disconnected,
  scanning,
  connecting,
  connected,
  error;

  String get label {
    switch (this) {
      case PrinterConnectionStatus.disconnected:
        return 'Tidak Terhubung';
      case PrinterConnectionStatus.scanning:
        return 'Mencari Printer...';
      case PrinterConnectionStatus.connecting:
        return 'Menghubungkan...';
      case PrinterConnectionStatus.connected:
        return 'Terhubung & Siap';
      case PrinterConnectionStatus.error:
        return 'Gagal Terhubung';
    }
  }
}

enum ReceiptHeaderAlignment {
  left,
  center;

  static ReceiptHeaderAlignment fromName(String? name) {
    if (name == 'left') return ReceiptHeaderAlignment.left;
    return ReceiptHeaderAlignment.center;
  }
}

class ThermalPrinterDevice {
  final String name;
  final String address;
  final bool isConnected;
  final int? rssi;
  final bool isBonded;
  final String deviceType; // 'classic' or 'ble'

  const ThermalPrinterDevice({
    required this.name,
    required this.address,
    this.isConnected = false,
    this.rssi,
    this.isBonded = false,
    this.deviceType = 'classic',
  });

  ThermalPrinterDevice copyWith({
    String? name,
    String? address,
    bool? isConnected,
    int? rssi,
    bool? isBonded,
    String? deviceType,
  }) {
    return ThermalPrinterDevice(
      name: name ?? this.name,
      address: address ?? this.address,
      isConnected: isConnected ?? this.isConnected,
      rssi: rssi ?? this.rssi,
      isBonded: isBonded ?? this.isBonded,
      deviceType: deviceType ?? this.deviceType,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'address': address,
    'isConnected': isConnected,
    'rssi': rssi,
    'isBonded': isBonded,
    'deviceType': deviceType,
  };

  factory ThermalPrinterDevice.fromJson(Map<String, dynamic> json) => ThermalPrinterDevice(
    name: json['name']?.toString() ?? 'Thermal Printer',
    address: json['address']?.toString() ?? '',
    isConnected: json['isConnected'] == true,
    rssi: json['rssi'] is int ? json['rssi'] as int : null,
    isBonded: json['isBonded'] == true,
    deviceType: json['deviceType']?.toString() ?? 'classic',
  );
}

class ReceiptCustomizationSettings {
  final ReceiptPaperWidth paperWidth;
  final PrintMode printMode;
  final String customShopName;
  final String customSlogan;
  final String customBranchName;
  final String storeAddress;
  final String storePhone;
  final ReceiptHeaderAlignment headerAlignment;

  // Field toggles
  final bool showCashierName;
  final bool showCustomerPhone;
  final bool maskCustomerPhone;
  final bool showCollateralInfo;
  final bool showReturnTerms;
  final bool showQrBarcode;
  final bool showChangeDue;
  final bool showPenaltyDetails;

  // Custom text
  final String customFooterMessage;
  final String returnTermsText;

  // Formatting options
  final bool compactSpacing;
  final String separatorStyle; // 'dash' (-) or 'double' (=)
  final int extraFeedLines;
  final bool useRasterQr;

  const ReceiptCustomizationSettings({
    this.paperWidth = ReceiptPaperWidth.mm58,
    this.printMode = PrintMode.normal,
    this.customShopName = '',
    this.customSlogan = '',
    this.customBranchName = '',
    this.storeAddress = '',
    this.storePhone = '',
    this.headerAlignment = ReceiptHeaderAlignment.center,
    this.showCashierName = true,
    this.showCustomerPhone = true,
    this.maskCustomerPhone = true,
    this.showCollateralInfo = true,
    this.showReturnTerms = true,
    this.showQrBarcode = true,
    this.showChangeDue = true,
    this.showPenaltyDetails = true,
    this.customFooterMessage = '*** TERIMA KASIH ***\nSimpan struk ini sebagai bukti resmi',
    this.returnTermsText = 'Harap mengembalikan unit tepat waktu sesuai jadwal sewa. Keterlambatan dikenakan denda resmi.',
    this.compactSpacing = false,
    this.separatorStyle = 'dash',
    this.extraFeedLines = 3,
    this.useRasterQr = false,
  });

  ReceiptCustomizationSettings copyWith({
    ReceiptPaperWidth? paperWidth,
    PrintMode? printMode,
    String? customShopName,
    String? customSlogan,
    String? customBranchName,
    String? storeAddress,
    String? storePhone,
    ReceiptHeaderAlignment? headerAlignment,
    bool? showCashierName,
    bool? showCustomerPhone,
    bool? maskCustomerPhone,
    bool? showCollateralInfo,
    bool? showReturnTerms,
    bool? showQrBarcode,
    bool? showChangeDue,
    bool? showPenaltyDetails,
    String? customFooterMessage,
    String? returnTermsText,
    bool? compactSpacing,
    String? separatorStyle,
    int? extraFeedLines,
    bool? useRasterQr,
  }) {
    return ReceiptCustomizationSettings(
      paperWidth: paperWidth ?? this.paperWidth,
      printMode: printMode ?? this.printMode,
      customShopName: customShopName ?? this.customShopName,
      customSlogan: customSlogan ?? this.customSlogan,
      customBranchName: customBranchName ?? this.customBranchName,
      storeAddress: storeAddress ?? this.storeAddress,
      storePhone: storePhone ?? this.storePhone,
      headerAlignment: headerAlignment ?? this.headerAlignment,
      showCashierName: showCashierName ?? this.showCashierName,
      showCustomerPhone: showCustomerPhone ?? this.showCustomerPhone,
      maskCustomerPhone: maskCustomerPhone ?? this.maskCustomerPhone,
      showCollateralInfo: showCollateralInfo ?? this.showCollateralInfo,
      showReturnTerms: showReturnTerms ?? this.showReturnTerms,
      showQrBarcode: showQrBarcode ?? this.showQrBarcode,
      showChangeDue: showChangeDue ?? this.showChangeDue,
      showPenaltyDetails: showPenaltyDetails ?? this.showPenaltyDetails,
      customFooterMessage: customFooterMessage ?? this.customFooterMessage,
      returnTermsText: returnTermsText ?? this.returnTermsText,
      compactSpacing: compactSpacing ?? this.compactSpacing,
      separatorStyle: separatorStyle ?? this.separatorStyle,
      extraFeedLines: (extraFeedLines ?? this.extraFeedLines).clamp(0, 15),
      useRasterQr: useRasterQr ?? this.useRasterQr,
    );
  }

  Map<String, dynamic> toJson() => {
    'paperWidth': paperWidth.name,
    'printMode': printMode.name,
    'customShopName': customShopName,
    'customSlogan': customSlogan,
    'customBranchName': customBranchName,
    'storeAddress': storeAddress,
    'storePhone': storePhone,
    'headerAlignment': headerAlignment.name,
    'showCashierName': showCashierName,
    'showCustomerPhone': showCustomerPhone,
    'maskCustomerPhone': maskCustomerPhone,
    'showCollateralInfo': showCollateralInfo,
    'showReturnTerms': showReturnTerms,
    'showQrBarcode': showQrBarcode,
    'showChangeDue': showChangeDue,
    'showPenaltyDetails': showPenaltyDetails,
    'customFooterMessage': customFooterMessage,
    'returnTermsText': returnTermsText,
    'compactSpacing': compactSpacing,
    'separatorStyle': separatorStyle,
    'extraFeedLines': extraFeedLines,
    'useRasterQr': useRasterQr,
  };

  factory ReceiptCustomizationSettings.fromJson(Map<String, dynamic> json) {
    final rawFeed = json['extraFeedLines'];
    final parsedFeed = rawFeed is int
        ? rawFeed
        : int.tryParse(rawFeed?.toString() ?? '') ?? 3;
    return ReceiptCustomizationSettings(
      paperWidth: ReceiptPaperWidth.fromName(json['paperWidth']?.toString()),
      printMode: PrintMode.fromName(json['printMode']?.toString()),
      customShopName: json['customShopName']?.toString() ?? '',
      customSlogan: json['customSlogan']?.toString() ?? '',
      customBranchName: json['customBranchName']?.toString() ?? '',
      storeAddress: json['storeAddress']?.toString() ?? '',
      storePhone: json['storePhone']?.toString() ?? '',
      headerAlignment: ReceiptHeaderAlignment.fromName(json['headerAlignment']?.toString()),
      showCashierName: json['showCashierName'] != false,
      showCustomerPhone: json['showCustomerPhone'] != false,
      maskCustomerPhone: json['maskCustomerPhone'] != false,
      showCollateralInfo: json['showCollateralInfo'] != false,
      showReturnTerms: json['showReturnTerms'] != false,
      showQrBarcode: json['showQrBarcode'] != false,
      showChangeDue: json['showChangeDue'] != false,
      showPenaltyDetails: json['showPenaltyDetails'] != false,
      customFooterMessage: json['customFooterMessage']?.toString() ?? '*** TERIMA KASIH ***\nSimpan struk ini sebagai bukti resmi',
      returnTermsText: json['returnTermsText']?.toString() ?? 'Harap mengembalikan unit tepat waktu sesuai jadwal sewa. Keterlambatan dikenakan denda resmi.',
      compactSpacing: json['compactSpacing'] == true,
      separatorStyle: json['separatorStyle']?.toString() ?? 'dash',
      extraFeedLines: parsedFeed.clamp(0, 15),
      useRasterQr: json['useRasterQr'] == true,
    );
  }

  static ReceiptCustomizationSettings defaultSettings({String? shopName, String? branchName}) {
    return ReceiptCustomizationSettings(
      customShopName: shopName ?? '',
      customBranchName: branchName ?? '',
    );
  }
}

