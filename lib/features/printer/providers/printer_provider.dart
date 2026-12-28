import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/services/thermal_printer_service.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/business_provider.dart';

const String _kPrinterSettingsKey = 'rentcore_printer_settings_v1';
const String _kPrinterSavedDeviceKey = 'rentcore_printer_saved_device_v1';
const String _kHasEverConnectedPrinterPrefix = 'has_ever_connected_printer';
const String _kPrefMacAddress = 'mac_address';
const String _kPrefPrinterName = 'printer_name';
const String _kPrefPaperWidth = 'paper_width';
const String _kPrefExtraFeedLines = 'extra_feed_lines';
const String _kPrefUseRasterQr = 'use_raster_qr';
const List<String> _kStoreBrandingFields = [
  'customShopName',
  'customSlogan',
  'customBranchName',
  'storeAddress',
  'storePhone',
  'customFooterMessage',
];

/// Receipt settings are tenant branding; unscoped keys leak headers across businesses.
String _printerSettingsKeyFor(int? businessId) =>
    businessId == null ? _kPrinterSettingsKey : '${_kPrinterSettingsKey}_b$businessId';

class PrinterState {
  final ThermalPrinterDevice? connectedDevice;
  final List<ThermalPrinterDevice> discoveredDevices;
  final PrinterConnectionStatus status;
  final ReceiptCustomizationSettings settings;
  final bool isScanning;
  final bool isConnecting;
  final String? connectingDeviceAddress;
  final bool isPrinting;
  final bool hasEverConnectedPrinter;
  final String? lastEchoLog;
  final String? errorMessage;

  bool get isPairedOrConnected =>
      (connectedDevice != null &&
          (connectedDevice!.address.trim().isNotEmpty ||
              connectedDevice!.name.trim().isNotEmpty)) ||
      status == PrinterConnectionStatus.connected;

  const PrinterState({
    this.connectedDevice,
    this.discoveredDevices = const [],
    this.status = PrinterConnectionStatus.disconnected,
    this.settings = const ReceiptCustomizationSettings(),
    this.isScanning = false,
    this.isConnecting = false,
    this.connectingDeviceAddress,
    this.isPrinting = false,
    this.hasEverConnectedPrinter = false,
    this.lastEchoLog,
    this.errorMessage,
  });

  PrinterState copyWith({
    ThermalPrinterDevice? connectedDevice,
    bool clearConnectedDevice = false,
    List<ThermalPrinterDevice>? discoveredDevices,
    PrinterConnectionStatus? status,
    ReceiptCustomizationSettings? settings,
    bool? isScanning,
    bool? isConnecting,
    String? connectingDeviceAddress,
    bool clearConnectingDeviceAddress = false,
    bool? isPrinting,
    bool? hasEverConnectedPrinter,
    String? lastEchoLog,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PrinterState(
      connectedDevice: clearConnectedDevice ? null : (connectedDevice ?? this.connectedDevice),
      discoveredDevices: discoveredDevices ?? this.discoveredDevices,
      status: status ?? this.status,
      settings: settings ?? this.settings,
      isScanning: isScanning ?? this.isScanning,
      isConnecting: isConnecting ?? this.isConnecting,
      connectingDeviceAddress: clearConnectingDeviceAddress
          ? null
          : (connectingDeviceAddress ?? this.connectingDeviceAddress),
      isPrinting: isPrinting ?? this.isPrinting,
      hasEverConnectedPrinter: hasEverConnectedPrinter ?? this.hasEverConnectedPrinter,
      lastEchoLog: lastEchoLog ?? this.lastEchoLog,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final thermalPrinterServiceProvider = Provider<ThermalPrinterService>((ref) {
  return ThermalPrinterService();
});

final printerProvider = NotifierProvider<PrinterNotifier, PrinterState>(() {
  return PrinterNotifier();
});

class PrinterNotifier extends Notifier<PrinterState> {
  ThermalPrinterService get _service => ref.read(thermalPrinterServiceProvider);

  static String hasEverConnectedStorageKey({String? userId, int? storeId}) {
    final u = (userId != null && userId.trim().isNotEmpty) ? userId.trim() : 'default';
    final s = storeId?.toString() ?? 'default';
    return '${_kHasEverConnectedPrinterPrefix}_${u}_$s';
  }

  String _resolveCurrentScopeKey(SharedPreferences prefs) {
    String? userId;
    if (ref.read(authProvider.exists)) {
      userId = ref.read(authProvider).user?['id']?.toString();
    } else {
      final cachedEmail = prefs.getString('user_email')?.trim();
      if (cachedEmail != null && cachedEmail.isNotEmpty) {
        userId = cachedEmail;
      }
    }
    final storeId = ref.read(businessProvider.exists)
        ? ref.read(businessProvider).activeBusinessId
        : prefs.getInt('active_business_id');
    return hasEverConnectedStorageKey(userId: userId, storeId: storeId);
  }

  bool _hasSavedPrinterConfig(SharedPreferences prefs) {
    final deviceJson = prefs.getString(_kPrinterSavedDeviceKey);
    if (deviceJson != null && deviceJson.trim().isNotEmpty) return true;
    final mac = prefs.getString(_kPrefMacAddress) ??
        prefs.getString('last_connected_printer_mac') ??
        prefs.getString('selected_printer_device');
    return mac != null && mac.trim().isNotEmpty;
  }

  Future<bool> _readAndSyncEverConnectedFlag(
    SharedPreferences prefs, {
    bool hasSavedConfig = false,
  }) async {
    final scopedKey = _resolveCurrentScopeKey(prefs);
    bool flag = prefs.getBool(scopedKey) == true;
    if (!flag && hasSavedConfig) {
      flag = true;
      await prefs.setBool(scopedKey, true);
    }
    return flag;
  }

  Future<void> syncHasEverConnectedFlag() async {
    try {
      if (!ref.mounted) return;
      if (ref.read(authProvider.exists) &&
          !ref.read(authProvider).isAuthenticated &&
          ref.read(businessProvider).activeBusinessId == null) {
        if (state.hasEverConnectedPrinter) {
          state = state.copyWith(hasEverConnectedPrinter: false);
        }
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      final hasSaved = _hasSavedPrinterConfig(prefs) || state.connectedDevice != null;
      final everConnected = await _readAndSyncEverConnectedFlag(
        prefs,
        hasSavedConfig: hasSaved,
      );
      if (!ref.mounted) return;
      if (state.hasEverConnectedPrinter != everConnected) {
        state = state.copyWith(hasEverConnectedPrinter: everConnected);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrinterNotifier] syncHasEverConnectedFlag error: $e');
      }
    }
  }

  @override
  PrinterState build() {
    ref.listen<int?>(
      businessProvider.select((s) => s.activeBusinessId),
      (previous, next) {
        if (previous != next) {
          // Reload business-scoped receipt branding before any save can overwrite it.
          Future.microtask(() => _init());
        }
      },
    );
    if (ref.read(authProvider.exists)) {
      ref.listen<(bool, dynamic)>(
        authProvider.select((s) => (s.isAuthenticated, s.user?['id'])),
        (previous, next) {
          final wasAuth = previous?.$1 ?? false;
          final isAuth = next.$1;
          if (wasAuth && !isAuth) {
            reset();
          } else if (isAuth && (!wasAuth || previous?.$2 != next.$2)) {
            Future.microtask(() => _init());
          } else if (isAuth) {
            syncHasEverConnectedFlag();
          }
        },
      );
    }
    Future.microtask(() => _init());
    return const PrinterState();
  }

  Future<void> _init() async {
    try {
      if (!ref.mounted) return;
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;

      // 1. Load saved customization settings & hydrate explicit flat keys
      final businessId = ref.read(businessProvider.exists)
          ? ref.read(businessProvider).activeBusinessId
          : prefs.getInt('active_business_id');
      final scopedSettingsKey = _printerSettingsKeyFor(businessId);
      var settingsJson = prefs.getString(scopedSettingsKey);
      if (settingsJson == null) {
        // Migrate legacy unscoped settings to the active business once.
        settingsJson = prefs.getString(_kPrinterSettingsKey);
        if (settingsJson != null && businessId != null) {
          await prefs.setString(scopedSettingsKey, settingsJson);
          await prefs.remove(_kPrinterSettingsKey);
        }
      }
      ReceiptCustomizationSettings settings = const ReceiptCustomizationSettings();
      if (settingsJson != null) {
        try {
          final decoded = json.decode(settingsJson) as Map<String, dynamic>;
          settings = ReceiptCustomizationSettings.fromJson(decoded);
        } catch (e) {
          if (kDebugMode) {
            debugPrint('[PrinterNotifier] Error parsing saved settings: $e');
          }
        }
      }
      final savedPaperWidth = prefs.getInt(_kPrefPaperWidth);
      final savedExtraFeed = prefs.getInt(_kPrefExtraFeedLines);
      final savedRasterQr = prefs.getBool(_kPrefUseRasterQr);
      if (savedPaperWidth != null || savedExtraFeed != null || savedRasterQr != null) {
        settings = settings.copyWith(
          paperWidth: savedPaperWidth == 80
              ? ReceiptPaperWidth.mm80
              : (savedPaperWidth == 58 ? ReceiptPaperWidth.mm58 : null),
          extraFeedLines: savedExtraFeed,
          useRasterQr: savedRasterQr,
        );
      }

      // 2. Load saved device (JSON or explicit mac_address/printer_name keys)
      final deviceJson = prefs.getString(_kPrinterSavedDeviceKey);
      ThermalPrinterDevice? device;
      if (deviceJson != null) {
        try {
          final decoded = json.decode(deviceJson) as Map<String, dynamic>;
          device = ThermalPrinterDevice.fromJson(decoded);
        } catch (e) {
          if (kDebugMode) {
            debugPrint('[PrinterNotifier] Error parsing saved device: $e');
          }
        }
      }

      if (device == null || device.address.trim().isEmpty) {
        final savedMac = prefs.getString(_kPrefMacAddress) ??
            prefs.getString('last_connected_printer_mac') ??
            prefs.getString('selected_printer_device');
        if (savedMac != null && savedMac.trim().isNotEmpty) {
          device = ThermalPrinterDevice(
            name: prefs.getString(_kPrefPrinterName) ??
                prefs.getString('last_connected_printer_name') ??
                'Thermal Printer',
            address: savedMac.trim(),
          );
        }
      }

      if (!ref.mounted) return;

      // Fallback: if no saved device, check ThermalPrinterService current device
      device ??= _service.connectedDevice;

      // Verify active hardware connection status
      bool isActuallyConnected = false;
      if (device != null) {
        try {
          isActuallyConnected = await _service.driver.isConnected();
        } catch (_) {
          isActuallyConnected = false;
        }
        if (!ref.mounted) return;
        device = device.copyWith(isConnected: isActuallyConnected);
      }
      _service.setConnectedDevice(device);

      if (!ref.mounted) return;
      final hasEverConnected = await _readAndSyncEverConnectedFlag(
        prefs,
        hasSavedConfig: device != null || _hasSavedPrinterConfig(prefs),
      );
      if (!ref.mounted) return;
      state = state.copyWith(
        settings: settings,
        connectedDevice: device,
        hasEverConnectedPrinter: hasEverConnected,
        status: isActuallyConnected
            ? PrinterConnectionStatus.connected
            : PrinterConnectionStatus.disconnected,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrinterNotifier] _init error: $e');
      }
    }
  }

  Future<void> scanDevices() async {
    if (state.isScanning) return;

    state = state.copyWith(
      isScanning: true,
      status: PrinterConnectionStatus.scanning,
      clearError: true,
    );

    try {
      final hasPerm = await _service.driver.checkAndRequestPermissions();
      if (!hasPerm) {
        state = state.copyWith(
          isScanning: false,
          status: PrinterConnectionStatus.error,
          errorMessage: 'Izin Bluetooth belum diberikan. Mohon izinkan Bluetooth di Pengaturan.',
        );
        return;
      }

      final isBtOn = await _service.driver.isBluetoothAvailable();
      if (!isBtOn) {
        state = state.copyWith(
          isScanning: false,
          status: PrinterConnectionStatus.error,
          errorMessage: 'Bluetooth nonaktif. Silakan nyalakan Bluetooth Anda terlebih dahulu.',
        );
        return;
      }

      final devices = await _service.driver.startDiscovery();

      // Deduplicate devices by address
      final uniqueMap = <String, ThermalPrinterDevice>{};
      for (final d in devices) {
        if (d.address.isNotEmpty) {
          uniqueMap[d.address] = d;
        }
      }

      state = state.copyWith(
        isScanning: false,
        discoveredDevices: uniqueMap.values.toList(),
        status: (state.connectedDevice != null && state.connectedDevice!.isConnected)
            ? PrinterConnectionStatus.connected
            : PrinterConnectionStatus.disconnected,
      );
    } catch (e) {
      state = state.copyWith(
        isScanning: false,
        status: PrinterConnectionStatus.error,
        errorMessage: 'Gagal mencari printer Bluetooth: $e',
      );
    }
  }

  Future<bool> connectDevice(ThermalPrinterDevice device) async {
    if (state.isConnecting) return false;

    state = state.copyWith(
      isConnecting: true,
      connectingDeviceAddress: device.address,
      status: PrinterConnectionStatus.connecting,
      clearError: true,
    );

    try {
      final hasPerm = await _service.driver.checkAndRequestPermissions();
      if (!hasPerm) {
        state = state.copyWith(
          isConnecting: false,
          clearConnectingDeviceAddress: true,
          status: PrinterConnectionStatus.error,
          errorMessage: 'Izin Bluetooth ditolak. Aktifkan izin Perangkat Terdekat (Bluetooth) di Pengaturan aplikasi.',
        );
        return false;
      }

      final isBtOn = await _service.driver.isBluetoothAvailable();
      if (!isBtOn) {
        state = state.copyWith(
          isConnecting: false,
          clearConnectingDeviceAddress: true,
          status: PrinterConnectionStatus.error,
          errorMessage: 'Bluetooth nonaktif. Silakan nyalakan Bluetooth Anda terlebih dahulu.',
        );
        return false;
      }

      final success = await _service.driver.connect(device.address);
      if (success) {
        final connected = device.copyWith(isConnected: true);
        _service.setConnectedDevice(connected);

        // Persist saved device, flat mac_address/printer_name keys & scoped ever-connected flag
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_kPrinterSavedDeviceKey, json.encode(connected.toJson()));
        await prefs.setString(_kPrefMacAddress, connected.address);
        await prefs.setString(_kPrefPrinterName, connected.name);
        await prefs.setBool(_resolveCurrentScopeKey(prefs), true);

        state = state.copyWith(
          isConnecting: false,
          clearConnectingDeviceAddress: true,
          connectedDevice: connected,
          hasEverConnectedPrinter: true,
          status: PrinterConnectionStatus.connected,
        );
        return true;
      } else {
        state = state.copyWith(
          isConnecting: false,
          clearConnectingDeviceAddress: true,
          status: PrinterConnectionStatus.error,
          errorMessage: 'Gagal terhubung ke ${device.name}. Pastikan printer menyala dan dalam jarak dekat.',
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        isConnecting: false,
        clearConnectingDeviceAddress: true,
        status: PrinterConnectionStatus.error,
        errorMessage: 'Terjadi kesalahan saat menghubungkan: $e',
      );
      return false;
    }
  }

  Future<void> disconnect() async {
    try {
      await _service.driver.disconnect();
      _service.setConnectedDevice(null);

      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kPrinterSavedDeviceKey);
      await prefs.remove(_kPrefMacAddress);
      await prefs.remove(_kPrefPrinterName);
      await prefs.remove('last_connected_printer_mac');
      await prefs.remove('last_connected_printer_name');
      await prefs.remove('selected_printer_device');

      state = state.copyWith(
        clearConnectedDevice: true,
        clearConnectingDeviceAddress: true,
        status: PrinterConnectionStatus.disconnected,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrinterNotifier] Disconnect error: $e');
      }
    }
  }

  Future<void> saveSettings(ReceiptCustomizationSettings newSettings) async {
    state = state.copyWith(settings: newSettings);
    try {
      final prefs = await SharedPreferences.getInstance();
      final businessId = ref.read(businessProvider.exists)
          ? ref.read(businessProvider).activeBusinessId
          : prefs.getInt('active_business_id');
      await prefs.setString(
        _printerSettingsKeyFor(businessId),
        json.encode(newSettings.toJson()),
      );
      await prefs.setInt(
        _kPrefPaperWidth,
        newSettings.paperWidth == ReceiptPaperWidth.mm80 ? 80 : 58,
      );
      await prefs.setInt(_kPrefExtraFeedLines, newSettings.extraFeedLines);
      await prefs.setBool(_kPrefUseRasterQr, newSettings.useRasterQr);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrinterNotifier] Save settings error: $e');
      }
    }
  }

  Future<void> setPaperWidth(ReceiptPaperWidth width) async {
    final updated = state.settings.copyWith(paperWidth: width);
    await saveSettings(updated);
  }

  Future<void> setPrintMode(PrintMode mode) async {
    final updated = state.settings.copyWith(printMode: mode);
    await saveSettings(updated);
  }

  Future<void> setExtraFeedLines(int lines) async {
    final updated = state.settings.copyWith(extraFeedLines: lines.clamp(0, 15));
    await saveSettings(updated);
  }

  Future<void> setUseRasterQr(bool enabled) async {
    final updated = state.settings.copyWith(useRasterQr: enabled);
    await saveSettings(updated);
  }

  Future<bool> _runPrintJob({
    required Future<bool> Function() execute,
    required String noDeviceMessage,
    required String defaultFailureMessage,
    required String exceptionPrefix,
    String? Function()? buildEchoLog,
  }) async {
    if (state.isPrinting) return false;
    state = state.copyWith(isPrinting: true, clearError: true);
    try {
      final ThermalPrinterDevice? target =
          state.connectedDevice ??
          _service.connectedDevice ??
          await _service.loadSavedDeviceFromPrefs();
      if (target != null && _service.connectedDevice == null) {
        _service.setConnectedDevice(target);
      }

      if (target == null || target.address.trim().isEmpty) {
        state = state.copyWith(
          isPrinting: false,
          errorMessage: noDeviceMessage,
        );
        return false;
      }

      final success = await execute();
      if (!success) {
        final err = _service.lastError ?? defaultFailureMessage;
        state = state.copyWith(
          isPrinting: false,
          connectedDevice:
              _service.connectedDevice ?? target.copyWith(isConnected: false),
          status: PrinterConnectionStatus.disconnected,
          errorMessage: err,
        );
        return false;
      }

      state = state.copyWith(
        isPrinting: false,
        status: PrinterConnectionStatus.connected,
        connectedDevice: (_service.connectedDevice ?? target).copyWith(
          isConnected: true,
        ),
        lastEchoLog: buildEchoLog?.call(),
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isPrinting: false,
        errorMessage: '$exceptionPrefix: $e',
      );
      return false;
    }
  }

  /// Ensures [_service.connectedDevice] is populated from state or SharedPreferences
  /// and sends [bytes] via [_service.sendPrintJob] (which silently auto-reconnects if disconnected).
  Future<bool> sendRawBytes(Uint8List bytes) {
    return _runPrintJob(
      execute: () => _service.sendPrintJob(bytes, state.settings.printMode),
      noDeviceMessage:
          'Belum ada printer yang dipilih. Silakan hubungkan printer dari daftar.',
      defaultFailureMessage: 'Gagal mencetak. Periksa koneksi printer.',
      exceptionPrefix: 'Gagal mengirim data ke printer',
    );
  }

  Future<bool> printTestReceipt() {
    return _runPrintJob(
      execute: () {
        final Uint8List bytes;
        if (state.settings.printMode == PrintMode.echo) {
          final biz = ref.read(businessProvider.exists)
              ? ref.read(businessProvider)
              : const BusinessState();
          final sampleDoc = ReceiptDocumentData.sample(
            biz,
            settings: state.settings,
            modeOverride: PrintMode.echo,
          );
          bytes = _service.buildReceiptBytes(sampleDoc);
        } else {
          bytes = _service.buildTestSlipBytes(state.settings);
        }
        return _service.sendPrintJob(bytes, state.settings.printMode);
      },
      noDeviceMessage:
          'Belum ada printer yang dipilih. Silakan hubungkan printer dari daftar.',
      defaultFailureMessage:
          'Gagal mengirim test print. Periksa koneksi printer.',
      exceptionPrefix: 'Gagal mengirim test print',
      buildEchoLog: () => state.settings.printMode == PrintMode.echo
          ? '[ECHO CETAK BERHASIL]\n'
              'Waktu: ${DateTime.now().toString().substring(0, 19)}\n'
              'Ukuran: ${state.settings.paperWidth.label}\n'
              'Status: Sukses Dicetak (Format Kompak)'
          : null,
    );
  }

  /// Unified print pipeline accepting [ReceiptDocumentData] directly.
  /// Used by Checkout, Dashboard Queue Reprint, Transaction Detail Reprint, and Preview screens.
  Future<bool> printReceiptDocument(ReceiptDocumentData data) {
    return _runPrintJob(
      execute: () => _service.printReceipt(data),
      noDeviceMessage: 'Belum ada printer yang dipilih atau terhubung.',
      defaultFailureMessage:
          'Gagal mencetak struk transaksi. Periksa koneksi printer.',
      exceptionPrefix: 'Gagal mencetak struk',
      buildEchoLog: () => data.printMode == PrintMode.echo
          ? '[ECHO STRUK]\n'
              'Judul: ${data.title}\n'
              'Ref: ${data.transactionCode}\n'
              'Total: Rp ${data.totalAmount.toInt()}\n'
              'Status: Sukses Dicetak (Format Kompak)'
          : null,
    );
  }

  void reset() {
    _service.setConnectedDevice(null);
    state = const PrinterState();
    _purgeLegacyBrandingFields();
  }

  /// Removes tenant branding that older builds saved in the unscoped key so the
  /// next user at this device never sees the previous store's receipt header.
  Future<void> _purgeLegacyBrandingFields() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kPrinterSettingsKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = json.decode(raw);
      if (decoded is! Map) return;
      final present = _kStoreBrandingFields.where(
        (key) => decoded[key]?.toString().trim().isNotEmpty == true,
      );
      if (present.isEmpty) return;
      final cleaned = Map<String, dynamic>.from(decoded);
      for (final key in present) {
        cleaned[key] = '';
      }
      await prefs.setString(_kPrinterSettingsKey, json.encode(cleaned));
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrinterNotifier] purge legacy branding error: $e');
      }
    }
  }
}
