import 'currency_formatter.dart';

class BulkImportTier {
  final String label;
  final int durationHours;
  final double price;

  const BulkImportTier({
    required this.label,
    required this.durationHours,
    required this.price,
  });

  BulkImportTier copyWith({
    String? label,
    int? durationHours,
    double? price,
  }) {
    return BulkImportTier(
      label: label ?? this.label,
      durationHours: durationHours ?? this.durationHours,
      price: price ?? this.price,
    );
  }

  Map<String, dynamic> toApiJson() => {
        'label': label.trim(),
        'duration_hours': durationHours,
        'price': price,
      };

  factory BulkImportTier.fromJson(Map<String, dynamic> json) {
    final hours =
        int.tryParse('${json['duration_hours'] ?? json['hours'] ?? 24}') ?? 24;
    final rawLabel = json['label']?.toString().trim() ?? '';
    final price = double.tryParse('${json['price'] ?? 0}') ?? 0.0;
    return BulkImportTier(
      label: rawLabel.isNotEmpty ? rawLabel : '$hours Jam',
      durationHours: hours,
      price: price,
    );
  }
}

class BulkImportDraftItem {
  final String id;
  final String modelName;
  final String? categoryName;
  final String? description;
  final double dailyRate;
  final double? lateFeePerHour;
  final bool isAddon;
  final String? unitCode;
  final String? serialNumber;
  final String condition;
  final String initialStatus;
  final String? imageBase64;
  final String? imageUrl;
  final List<BulkImportTier> tiers;
  final String? notes;

  const BulkImportDraftItem({
    required this.id,
    required this.modelName,
    this.categoryName,
    this.description,
    required this.dailyRate,
    this.lateFeePerHour,
    this.isAddon = false,
    this.unitCode,
    this.serialNumber,
    this.condition = 'good',
    this.initialStatus = 'ready',
    this.imageBase64,
    this.imageUrl,
    this.tiers = const [],
    this.notes,
  });

  List<BulkImportTier> get effectiveTiers {
    if (tiers.isNotEmpty) return tiers;
    return [
      BulkImportTier(
        label: '24 Jam',
        durationHours: 24,
        price: dailyRate,
      ),
    ];
  }

  BulkImportDraftItem copyWith({
    String? id,
    String? modelName,
    String? categoryName,
    bool clearCategoryName = false,
    String? description,
    bool clearDescription = false,
    double? dailyRate,
    double? lateFeePerHour,
    bool clearLateFeePerHour = false,
    bool? isAddon,
    String? unitCode,
    bool clearUnitCode = false,
    String? serialNumber,
    bool clearSerialNumber = false,
    String? condition,
    String? initialStatus,
    String? imageBase64,
    bool clearImageBase64 = false,
    String? imageUrl,
    bool clearImageUrl = false,
    List<BulkImportTier>? tiers,
    String? notes,
    bool clearNotes = false,
  }) {
    return BulkImportDraftItem(
      id: id ?? this.id,
      modelName: modelName ?? this.modelName,
      categoryName:
          clearCategoryName ? null : (categoryName ?? this.categoryName),
      description:
          clearDescription ? null : (description ?? this.description),
      dailyRate: dailyRate ?? this.dailyRate,
      lateFeePerHour:
          clearLateFeePerHour ? null : (lateFeePerHour ?? this.lateFeePerHour),
      isAddon: isAddon ?? this.isAddon,
      unitCode: clearUnitCode ? null : (unitCode ?? this.unitCode),
      serialNumber:
          clearSerialNumber ? null : (serialNumber ?? this.serialNumber),
      condition: condition ?? this.condition,
      initialStatus: initialStatus ?? this.initialStatus,
      imageBase64: clearImageBase64 ? null : (imageBase64 ?? this.imageBase64),
      imageUrl: clearImageUrl ? null : (imageUrl ?? this.imageUrl),
      tiers: tiers ?? this.tiers,
      notes: clearNotes ? null : (notes ?? this.notes),
    );
  }

  Map<String, dynamic> toApiJson() {
    final cleanCode = unitCode?.trim();
    final cleanSn = serialNumber?.trim();
    final cleanCat = categoryName?.trim();
    final cleanDesc = description?.trim();
    final cleanNotes = notes?.trim();
    final cleanImage = imageBase64?.trim();
    final cleanImageUrl = imageUrl?.trim();
    final resolvedTiers = effectiveTiers;

    return {
      'model_name': modelName.trim(),
      if (cleanCat != null && cleanCat.isNotEmpty) 'category_name': cleanCat,
      if (cleanDesc != null && cleanDesc.isNotEmpty) 'description': cleanDesc,
      'daily_rate': dailyRate,
      if (lateFeePerHour != null) 'late_fee_per_hour': lateFeePerHour,
      'is_addon': isAddon,
      if (cleanCode != null && cleanCode.isNotEmpty)
        'unit_code': cleanCode.toUpperCase(),
      if (cleanSn != null && cleanSn.isNotEmpty)
        'serial_number': cleanSn.toUpperCase(),
      'condition': condition,
      'initial_status': initialStatus,
      if (cleanImage != null && cleanImage.isNotEmpty)
        'image_base64': cleanImage,
      if (cleanImageUrl != null && cleanImageUrl.isNotEmpty)
        'image_url': cleanImageUrl,
      'tiers': resolvedTiers.map((t) => t.toApiJson()).toList(),
      if (cleanNotes != null && cleanNotes.isNotEmpty) 'notes': cleanNotes,
    };
  }

  /// Expands a backend-extracted item map (`{model_name, quantity, tiers, image_url, ...}`)
  /// into individual [BulkImportDraftItem] unit rows.
  static List<BulkImportDraftItem> fromExtractedMap(Map<String, dynamic> map) {
    final modelName =
        (map['model_name'] ?? map['name'] ?? '').toString().trim();
    if (modelName.isEmpty) return [];

    final categoryName =
        (map['category_name'] ?? map['category_hint'])?.toString().trim();
    final description = map['description']?.toString().trim();
    final imageUrl = map['image_url']?.toString().trim();
    final isAddon = map['is_addon'] == true ||
        map['is_addon'] == 1 ||
        map['is_addon']?.toString().toLowerCase() == 'true';
    final quantity =
        (int.tryParse('${map['quantity'] ?? 1}') ?? 1).clamp(1, 200);

    final tiers = <BulkImportTier>[];
    final rawTiers = map['tiers'];
    if (rawTiers is List) {
      for (final t in rawTiers.whereType<Map>()) {
        tiers.add(BulkImportTier.fromJson(Map<String, dynamic>.from(t)));
      }
    }

    double dailyRate = double.tryParse('${map['daily_rate'] ?? ''}') ?? 0.0;
    if (dailyRate <= 0 && tiers.isNotEmpty) {
      final tier24 = tiers.where((t) => t.durationHours == 24).firstOrNull;
      dailyRate = (tier24 ?? tiers.first).price;
    }
    if (tiers.isEmpty) {
      tiers.add(
        BulkImportTier(label: '24 Jam', durationHours: 24, price: dailyRate),
      );
    }

    return List<BulkImportDraftItem>.generate(
      quantity,
      (_) => BulkImportDraftItem(
        id: InventoryTextParser.nextDraftId(),
        modelName: modelName,
        categoryName:
            (categoryName != null && categoryName.isNotEmpty) ? categoryName : null,
        description:
            (description != null && description.isNotEmpty) ? description : null,
        dailyRate: dailyRate,
        isAddon: isAddon,
        imageUrl: (imageUrl != null && imageUrl.isNotEmpty) ? imageUrl : null,
        tiers: List<BulkImportTier>.from(tiers),
      ),
    );
  }
}

/// Smart parser that turns pasted WhatsApp / Notes inventory lists (single-line,
/// multi-tier package lines like "Ready PS4 Slim: 6 Jam 30rb, 12 Jam 50rb, 24 Jam 75rb",
/// and multi-line emoji-heavy WhatsApp Business broadcast catalogs) into structured
/// [BulkImportDraftItem] rows.
class InventoryTextParser {
  static int _idCounter = 0;

  static String nextDraftId() {
    _idCounter++;
    return 'draft_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
  }

  /// Strips emojis, variation selectors, zero-width joiners, and decorative symbols.
  static String stripEmojisAndDecorations(String input) {
    final emojiRegex = RegExp(
      r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2300}-\u{23FF}\u{2B00}-\u{2BFF}\u{200D}\u{FE0E}\u{FE0F}\u{20E3}]',
      unicode: true,
    );
    return input.replaceAll(emojiRegex, ' ');
  }

  /// Parses a currency shorthand token such as `150.000`, `150,000`, `150000`,
  /// `150rb`, `150k`, `1.5jt`, `Rp 150.000`, or `150rb / 24 jam` into a numeric [double].
  static double? parseCurrencyValue(String raw) {
    var s = stripEmojisAndDecorations(raw).trim().toLowerCase();
    if (s.isEmpty) return null;

    // Reject Indonesian phone numbers (e.g. 0812-3456-7890, +628123456789)
    if (RegExp(r'^(?:\+62|62|0)8\d[\d\-\s]{6,}$').hasMatch(s)) {
      return null;
    }

    // Strip optional label prefixes ("harga:", "tarif:", "sewa:", "rate:")
    s = s.replaceFirst(
      RegExp(
        r'^(?:harga(?:\s+sewa)?|tarif(?:\s+sewa)?|sewa|rate)\s*[:=\-]?\s*',
        caseSensitive: false,
      ),
      '',
    );

    // Strip leading currency prefix and trailing duration suffixes ("/ 24 jam", "/ hari", "per 24 jam")
    s = s
        .replaceAll(RegExp(r'^(rp\.?\s*|idr\s*)', caseSensitive: false), '')
        .replaceAll(
          RegExp(
            r'\s*(?:/|per\b)\s*(?:\d+\s*)?(?:hari|hr|day|jam|hour|minggu|bulan)s?\b.*$',
            caseSensitive: false,
          ),
          '',
        )
        .trim();

    if (s.isEmpty) return null;

    // Handle juta (jt / juta)
    final jtMatch = RegExp(
      r'^(\d+(?:[.,]\d+)?)\s*(jt|juta)$',
      caseSensitive: false,
    ).firstMatch(s);
    if (jtMatch != null) {
      final numStr = jtMatch.group(1)!.replaceAll(',', '.');
      final val = double.tryParse(numStr);
      return val != null ? (val * 1000000).roundToDouble() : null;
    }

    // Handle ribu (rb / ribu / k)
    final rbMatch = RegExp(
      r'^(\d+(?:[.,]\d+)?)\s*(rb|ribu|k)$',
      caseSensitive: false,
    ).firstMatch(s);
    if (rbMatch != null) {
      final numStr = rbMatch.group(1)!.replaceAll(',', '.');
      final val = double.tryParse(numStr);
      return val != null ? (val * 1000).roundToDouble() : null;
    }

    // Handle formatted thousands / decimals (Indonesian & English) via CurrencyFormatter.parse
    if (RegExp(r'^\d{1,3}(\.\d{3})+(,\d{1,2})?$').hasMatch(s) ||
        RegExp(r'^\d{1,3}(,\d{3})+(\.\d{1,2})?$').hasMatch(s) ||
        RegExp(r'^\d+([.,]\d+)?$').hasMatch(s)) {
      return CurrencyFormatter.parse(s);
    }

    return null;
  }

  /// Resolves the primary display/daily rate from a list of [BulkImportTier]s,
  /// preferring the 24-hour tier if present, otherwise the longest duration tier.
  static double resolvePrimaryDailyRate(List<BulkImportTier> tiers) {
    if (tiers.isEmpty) return 0.0;
    final tier24 = tiers.where((t) => t.durationHours == 24).firstOrNull;
    if (tier24 != null) return tier24.price;
    final longest = tiers.reduce(
      (a, b) => a.durationHours >= b.durationHours ? a : b,
    );
    return longest.price;
  }

  /// Extracts multi-duration pricing tiers from a line such as
  /// `"Ready PS4 Slim: 6 Jam 30rb, 12 Jam 50rb, 24 Jam 75rb"` or
  /// `"iPhone 13 (2 unit): 12 Jam 100k | 24 Jam 150k"`.
  static ({List<BulkImportTier> tiers, String remainingText})
      extractExplicitMultiTiers(String line) {
    var working = line;
    final tiers = <BulkImportTier>[];

    // Pattern: "<N> <Jam|Hari|Minggu|Bulan> [:=-]? <Price>" (plus optional trailing comma separator)
    final durationFirstRegex = RegExp(
      r'\b(\d+)\s*(jam|j|hr|hours?|hari|days?|minggu|weeks?|bulan|months?)\b\s*[:=\-]?\s*(rp\.?\s*\d+(?:[.,]\d+)*\s*(?:rb|ribu|k|jt|juta)?|\d+(?:[.,]\d+)*\s*(?:rb|ribu|k|jt|juta)|\d{1,3}(?:[.,]\d{3})+|\d{4,})\b\s*,?',
      caseSensitive: false,
    );

    final matches = durationFirstRegex.allMatches(working).toList();
    if (matches.isNotEmpty) {
      for (final m in matches.reversed) {
        final val = int.tryParse(m.group(1)!) ?? 0;
        final unitRaw = m.group(2)!.toLowerCase();
        final price = parseCurrencyValue(m.group(3)!);
        if (val > 0 && price != null) {
          final (hours, label) = _normalizeDurationHoursAndLabel(val, unitRaw);
          tiers.insert(
            0,
            BulkImportTier(
              label: label,
              durationHours: hours,
              price: price,
            ),
          );
          working = working.replaceRange(m.start, m.end, ' ');
        }
      }
    }

    working = working
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return (tiers: tiers, remainingText: working);
  }

  static (int, String) _normalizeDurationHoursAndLabel(
    int value,
    String unitRaw,
  ) {
    if (unitRaw.startsWith('hari') || unitRaw.startsWith('day')) {
      final hours = value * 24;
      final label = value == 1 ? '24 Jam' : '$value Hari';
      return (hours, label);
    }
    if (unitRaw.startsWith('minggu') || unitRaw.startsWith('week')) {
      return (value * 168, '$value Minggu');
    }
    if (unitRaw.startsWith('bulan') || unitRaw.startsWith('month')) {
      return (value * 720, '$value Bulan');
    }
    return (value, '$value Jam');
  }

  static const int maxImportUnits = 2000;

  /// Parses single-line, multi-tier, or multi-line WhatsApp / Notes text into [BulkImportDraftItem] rows.
  static List<BulkImportDraftItem> parse(String rawText) {
    if (rawText.trim().isEmpty) return [];

    final rawLines = rawText.split(RegExp(r'\r?\n'));
    final results = <BulkImportDraftItem>[];
    var pending = _PendingItemBlock();

    void flushPending() {
      if (!pending.isValidItem) {
        pending = _PendingItemBlock();
        return;
      }
      final remaining = maxImportUnits - results.length;
      if (remaining > 0) {
        final nextItems = pending.toDraftItems();
        if (nextItems.length <= remaining) {
          results.addAll(nextItems);
        } else {
          results.addAll(nextItems.take(remaining));
        }
      }
      pending = _PendingItemBlock();
    }

    for (final rawLine in rawLines) {
      if (results.length >= maxImportUnits) break;
      if (rawLine.trim().isEmpty) {
        if (pending.isValidItem) {
          flushPending();
        } else {
          pending = _PendingItemBlock();
        }
        continue;
      }

      var line = stripEmojisAndDecorations(rawLine).trim();
      if (line.isEmpty) continue;

      if (_isDividerOrBannerLine(line)) {
        if (pending.isValidItem) flushPending();
        continue;
      }

      line = line
          .replaceAll(RegExp(r'[*~_]+'), ' ')
          .replaceFirst(
            RegExp(r'^(?:[•▪▫▸▹►➢➤✓✔\-\*\+]+\s*|\(?\d+[\.\)]\s*)'),
            '',
          )
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (line.isEmpty) continue;

      final extracted = _analyzeSingleLine(line);
      if (extracted.isEmpty) continue;

      if (!extracted.hasPrice &&
          !extracted.hasQuantity &&
          extracted.explicitCodes.isEmpty &&
          extracted.tiers.isEmpty &&
          _isMarketingOrTermsNoiseLine(line)) {
        continue;
      }

      // Case A: Pure attribute line (e.g. "150rb / 24 jam", "6 Jam 30rb", "3 unit", "PS4-01, PS4-02")
      if (!extracted.hasModelName) {
        pending.mergeAttributesFrom(extracted);
        continue;
      }

      // Case B: Complete single-line item (has model + multi-tiers, OR model + price + qty/codes)
      if (extracted.hasModelName &&
          (extracted.tiers.length > 1 ||
              (extracted.hasPrice &&
                  (extracted.hasQuantity ||
                      extracted.explicitCodes.isNotEmpty)))) {
        if (pending.isValidItem) {
          flushPending();
        } else {
          pending = _PendingItemBlock();
        }
        pending.mergeAllFrom(extracted);
        flushPending();
        continue;
      }

      // Case C: Multi-line or 2-segment item
      if (pending.hasModelName) {
        if (pending.isValidItem) {
          flushPending();
        } else {
          pending = _PendingItemBlock();
        }
      }
      pending.mergeAllFrom(extracted);
    }

    if (pending.isValidItem) {
      flushPending();
    }

    return results;
  }

  static bool _isDividerOrBannerLine(String line) {
    final trimmed = line.trim();
    if (RegExp(r'^[=\-\*_~#]{3,}$').hasMatch(trimmed)) {
      return true;
    }
    if (RegExp(r'^[=\-]{2,}.*[=\-]{2,}$').hasMatch(trimmed)) {
      return true;
    }
    return false;
  }

  static bool _isMarketingOrTermsNoiseLine(String line) {
    final lower = line.toLowerCase().trim();
    if (lower.isEmpty) return true;

    if (RegExp(r'(?:\+62|62|0)8\d[\d\-\s]{6,}').hasMatch(lower)) {
      return true;
    }

    if (RegExp(
      r'^(?:ready(?:\s+stok|\s+stock|\s+sewa|\s+hari\s+ini)?|daftar\s+harga|price\s*list|katalog\s+sewa|update\s+stok|list\s+unit|unit\s+ready)\s*[!:\-]*$',
      caseSensitive: false,
    ).hasMatch(lower)) {
      return true;
    }

    const noiseKeywords = <String>[
      'syarat',
      'ketentuan',
      'ktp',
      'jaminan',
      'booking wa',
      'hubungi',
      'whatsapp',
      'lokasi',
      'alamat',
      'free ongkir',
      'antar jemput',
      'jam operasional',
      'buka setiap',
      'terima kasih',
      'minimal sewa',
      'wajib',
      'domisili',
    ];

    for (final kw in noiseKeywords) {
      if (lower.contains(kw)) {
        return true;
      }
    }

    if (lower.startsWith('ready ') && !RegExp(r'\d').hasMatch(lower)) {
      return true;
    }

    return false;
  }

  static _LineAnalysis _analyzeSingleLine(String rawLine) {
    var line = rawLine.trim();

    // Detect and strip add-on markers
    var isAddon = false;
    final addonTruePattern = RegExp(
      r'(\(\s*add[\-\s]?on\s*\)|\[\s*add[\-\s]?on\s*\]|\[\s*aksesoris\s*\]|\(\s*aksesoris\s*\)|add[\-\s]?on\s*:\s*(ya|yes|true|1))',
      caseSensitive: false,
    );
    final addonFalsePattern = RegExp(
      r'add[\-\s]?on\s*:\s*(tidak|no|false|0)',
      caseSensitive: false,
    );

    if (addonTruePattern.hasMatch(line)) {
      isAddon = true;
      line = line.replaceAll(addonTruePattern, ' ').trim();
    } else if (addonFalsePattern.hasMatch(line)) {
      isAddon = false;
      line = line.replaceAll(addonFalsePattern, ' ').trim();
    }

    // Extract optional late fee if explicitly tagged
    double? lateFeePerHour;
    final lateFeePattern = RegExp(
      r'\b(?:denda(?:\s*/\s*jam|\s+per\s+jam)?)\s*[:=]?\s*(rp\.?\s*\d[\d.,]*\s*(?:rb|ribu|k|jt)?|\d[\d.,]*\s*(?:rb|ribu|k|jt)?)',
      caseSensitive: false,
    );
    final lateFeeMatch = lateFeePattern.firstMatch(line);
    if (lateFeeMatch != null) {
      lateFeePerHour = parseCurrencyValue(lateFeeMatch.group(1)!);
      line = line.replaceRange(lateFeeMatch.start, lateFeeMatch.end, ' ').trim();
    }

    // Check for explicit multi-duration tier expressions (e.g. "6 Jam 30rb, 12 Jam 50rb, 24 Jam 75rb")
    final tierExtraction = extractExplicitMultiTiers(line);
    final extractedTiers = tierExtraction.tiers;
    if (extractedTiers.isNotEmpty) {
      line = tierExtraction.remainingText;
    }

    final segments = _splitIntoSegments(line);

    String? modelName;
    double? dailyRate;
    int? quantity;
    final explicitCodes = <String>[];
    String? categoryName;
    String? serialNumber;
    final extraNotes = <String>[];
    final unclassifiedSegments = <String>[];

    if (extractedTiers.isNotEmpty) {
      dailyRate = resolvePrimaryDailyRate(extractedTiers);
    }

    for (final seg in segments) {
      final cleanedSeg = seg.trim();
      if (cleanedSeg.isEmpty) continue;

      final kvMatch = RegExp(
        r'^(kategori|category|sn|serial(?:\s*number)?|kode(?:\s*unit)?|catatan|notes?|harga(?:\s*sewa)?|tarif(?:\s*sewa)?|sewa|stok|stock|jumlah|qty|unit)\s*[:=]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(cleanedSeg);
      if (kvMatch != null) {
        final key = kvMatch.group(1)!.toLowerCase();
        final val = kvMatch.group(2)!.trim();
        if (key.startsWith('kat') ||
            (key.startsWith('cat') && key != 'catatan')) {
          categoryName = val;
          continue;
        } else if (key == 'sn' || key.startsWith('serial')) {
          serialNumber = val.toUpperCase();
          continue;
        } else if (key.startsWith('kode') || key == 'unit') {
          final codes = _extractUnitCodes(val);
          final qtyFromUnit = _parsePureQuantitySegment(val);
          if (qtyFromUnit != null &&
              codes.length <= 1 &&
              !_unitCodeTokenRegex.hasMatch(val)) {
            quantity ??= qtyFromUnit;
          } else {
            explicitCodes.addAll(codes);
          }
          continue;
        } else if (key.startsWith('harga') ||
            key.startsWith('tarif') ||
            key == 'sewa') {
          final p = _parsePriceSegment(val);
          if (p != null) {
            dailyRate ??= p;
            continue;
          }
        } else if (key == 'stok' ||
            key == 'stock' ||
            key == 'jumlah' ||
            key == 'qty') {
          final q = _parsePureQuantitySegment(val);
          if (q != null) {
            quantity ??= q;
            continue;
          }
          final codes = _extractMultiUnitCodesSegment(val);
          if (codes.isNotEmpty) {
            explicitCodes.addAll(codes);
            continue;
          }
        } else {
          extraNotes.add(val);
          continue;
        }
      }

      final multiCodes = _extractMultiUnitCodesSegment(cleanedSeg);
      if (multiCodes.isNotEmpty) {
        explicitCodes.addAll(multiCodes);
        continue;
      }

      final qtyVal = _parsePureQuantitySegment(cleanedSeg);
      if (qtyVal != null && quantity == null) {
        quantity = qtyVal;
        continue;
      }

      final priceVal = _parsePriceSegment(cleanedSeg);
      if (priceVal != null && dailyRate == null) {
        dailyRate = priceVal;
        continue;
      }

      unclassifiedSegments.add(cleanedSeg);
    }

    final modelCandidateSegments = <String>[];
    for (final seg in unclassifiedSegments) {
      final singleCode = _extractSingleUnitCodeSegment(seg);
      final hasOtherDescriptiveSegment = unclassifiedSegments.any(
        (other) => other != seg && _extractSingleUnitCodeSegment(other) == null,
      );
      if (singleCode != null &&
          (hasOtherDescriptiveSegment || segments.length == 1)) {
        explicitCodes.add(singleCode);
      } else {
        modelCandidateSegments.add(seg);
      }
    }

    for (final seg in modelCandidateSegments) {
      if (modelName == null) {
        final inlineExtracted = _extractInlineTokensFromModelSegment(
          seg,
          needPrice: dailyRate == null,
        );
        if (inlineExtracted.modelName.isNotEmpty) {
          modelName = inlineExtracted.modelName;
        }
        if (dailyRate == null && inlineExtracted.dailyRate != null) {
          dailyRate = inlineExtracted.dailyRate;
        }
        if (quantity == null && inlineExtracted.quantity != null) {
          quantity = inlineExtracted.quantity;
        }
        if (inlineExtracted.unitCodes.isNotEmpty) {
          explicitCodes.addAll(inlineExtracted.unitCodes);
        }
      } else {
        final inlineExtracted = _extractInlineTokensFromModelSegment(
          seg,
          needPrice: dailyRate == null,
        );
        if (dailyRate == null && inlineExtracted.dailyRate != null) {
          dailyRate = inlineExtracted.dailyRate;
          if (quantity == null && inlineExtracted.quantity != null) {
            quantity = inlineExtracted.quantity;
          }
          if (inlineExtracted.unitCodes.isNotEmpty) {
            explicitCodes.addAll(inlineExtracted.unitCodes);
          }
          if (inlineExtracted.modelName.isNotEmpty) {
            extraNotes.add(inlineExtracted.modelName);
          }
        } else {
          extraNotes.add(seg);
        }
      }
    }

    var cleanModel = (modelName ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    // Strip conversational prefix like "Ready " when followed by a product name (e.g. "Ready PS4 Slim")
    cleanModel = cleanModel
        .replaceFirst(
          RegExp(r'^(?:ready(?:\s+stok|\s+stock|\s+sewa)?)\s+',
              caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'^[\-:;,|]+|[\-:;,|]+$'), '')
        .trim();

    return _LineAnalysis(
      modelName: cleanModel.isNotEmpty ? cleanModel : null,
      dailyRate: dailyRate,
      lateFeePerHour: lateFeePerHour,
      quantity: quantity,
      explicitCodes: explicitCodes,
      isAddon: isAddon,
      categoryName: categoryName,
      serialNumber: serialNumber,
      tiers: extractedTiers,
      extraNotes: extraNotes,
    );
  }

  static List<String> _splitIntoSegments(String line) {
    var normalized = line.replaceAll(RegExp(r'[\t|;]'), ' ||| ');
    normalized = normalized.replaceAll(RegExp(r'\s+[\-–—]\s+'), ' ||| ');
    normalized = normalized.replaceAllMapped(
      RegExp(
        r'(?<!\b(?:kategori|category|sn|serial|kode|catatan|note|notes|denda|add-on|addon|harga|tarif|sewa|stok|stock|jumlah|qty|unit))\s*:\s+',
        caseSensitive: false,
      ),
      (_) => ' ||| ',
    );

    return normalized
        .split('|||')
        .map((s) => s.trim().replaceFirst(RegExp(r'^[\-–—]+\s*'), ''))
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static int? _parsePureQuantitySegment(String seg) {
    var cleaned = seg
        .replaceAll(RegExp(r'^[\(\[\{]+|[\)\]\}]+$'), '')
        .trim();
    cleaned = cleaned
        .replaceFirst(
          RegExp(
            r'^(?:stok|stock|jumlah|qty|tersedia|ready)\s*[:=\-]?\s*',
            caseSensitive: false,
          ),
          '',
        )
        .trim();

    final m1 = RegExp(
      r'^(\d+)\s*(unit|pcs|buah|bh|set|item)s?(?:\s+ready)?$',
      caseSensitive: false,
    ).firstMatch(cleaned);
    if (m1 != null) {
      return int.tryParse(m1.group(1)!);
    }

    final m2 = RegExp(
      r'^(?:x\s*(\d+)|(\d+)\s*x)$',
      caseSensitive: false,
    ).firstMatch(cleaned);
    if (m2 != null) {
      return int.tryParse(m2.group(1) ?? m2.group(2)!);
    }

    if (RegExp(r'^\d+$').hasMatch(cleaned)) {
      final n = int.tryParse(cleaned);
      if (n != null && n >= 1 && n <= 500) {
        return n;
      }
    }

    return null;
  }

  static List<String> _extractUnitCodes(String raw) {
    return raw
        .split(RegExp(r'[,/]+'))
        .map((s) => s.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static final RegExp _unitCodeTokenRegex = RegExp(
    r'^[A-Za-z][A-Za-z0-9]{0,14}[\-_][A-Za-z0-9\-_]{1,15}$',
  );

  static List<String> _extractMultiUnitCodesSegment(String seg) {
    final cleaned = seg
        .replaceAll(RegExp(r'^[\(\[\{]+|[\)\]\}]+$'), '')
        .trim();
    final parts = cleaned
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length > 1 && parts.every((p) => _unitCodeTokenRegex.hasMatch(p))) {
      return parts.map((p) => p.toUpperCase()).toList();
    }
    return [];
  }

  static String? _extractSingleUnitCodeSegment(String seg) {
    final cleaned = seg
        .replaceAll(RegExp(r'^[\(\[\{]+|[\)\]\}]+$'), '')
        .trim();
    if (_unitCodeTokenRegex.hasMatch(cleaned) &&
        RegExp(r'\d').hasMatch(cleaned)) {
      return cleaned.toUpperCase();
    }
    return null;
  }

  static double? _parsePriceSegment(String seg) {
    final cleaned = seg
        .replaceAll(RegExp(r'^[\(\[\{]+|[\)\]\}]+$'), '')
        .trim();
    final withoutDuration = cleaned.replaceAll(
      RegExp(
        r'\s*(?:/|per\b)\s*(?:\d+\s*)?(?:hari|hr|day|jam|hour|minggu|bulan)s?\b.*$',
        caseSensitive: false,
      ),
      '',
    );

    if (RegExp(
      r'\d+\s*(gb|tb|mah|mp|mm|hz|watt|unit|pcs|buah|bh)\b',
      caseSensitive: false,
    ).hasMatch(withoutDuration)) {
      return null;
    }

    final val = parseCurrencyValue(cleaned);
    if (val == null) return null;

    final hasCurrencyMarker = RegExp(
      r'(rp|idr|rb|ribu|k|jt|juta|[.,]\d{3}|/\s*(?:\d+\s*)?(?:hari|jam))',
      caseSensitive: false,
    ).hasMatch(cleaned);
    if (hasCurrencyMarker || val >= 1000 || val == 0) {
      return val;
    }
    return null;
  }

  static _InlineExtraction _extractInlineTokensFromModelSegment(
    String rawSegment, {
    required bool needPrice,
  }) {
    var working = rawSegment;
    double? foundRate;
    int? foundQty;
    final foundCodes = <String>[];

    final parenCodesPattern = RegExp(
      r'[\(\[]\s*([A-Za-z][A-Za-z0-9]{0,14}[\-_][A-Za-z0-9\-_]+(?:\s*,\s*[A-Za-z][A-Za-z0-9]{0,14}[\-_][A-Za-z0-9\-_]+)*)\s*[\)\]]',
    );
    final parenCodesMatch = parenCodesPattern.firstMatch(working);
    if (parenCodesMatch != null) {
      foundCodes.addAll(_extractUnitCodes(parenCodesMatch.group(1)!));
      working = working
          .replaceRange(parenCodesMatch.start, parenCodesMatch.end, ' ')
          .trim();
    }

    final inlineQtyPattern = RegExp(
      r'(?:[\(\[]\s*(\d+)\s*(?:unit|pcs|buah|bh|set)s?\s*[\)\]]|[\(\[]\s*x(\d+)\s*[\)\]]|\b(\d+)\s*(?:unit|pcs|buah|bh)\b|\bx(\d+)\b)',
      caseSensitive: false,
    );
    final qtyMatch = inlineQtyPattern.firstMatch(working);
    if (qtyMatch != null) {
      final qStr = qtyMatch.group(1) ??
          qtyMatch.group(2) ??
          qtyMatch.group(3) ??
          qtyMatch.group(4);
      foundQty = int.tryParse(qStr ?? '');
      working = working.replaceRange(qtyMatch.start, qtyMatch.end, ' ').trim();
    }

    if (needPrice) {
      final inlinePricePattern = RegExp(
        r'(?:\b(?:rp\.?\s*)\d[\d.,]*\s*(?:rb|ribu|k|jt|juta)?|\b\d+(?:[.,]\d+)?\s*(?:rb|ribu|k|jt|juta)\b|\b\d{1,3}(?:[.,]\d{3})+\b)(?:\s*(?:/|per\b)\s*(?:\d+\s*)?(?:hari|hr|day|jam|hour))?',
        caseSensitive: false,
      );
      final matches = inlinePricePattern.allMatches(working).toList();
      if (matches.isNotEmpty) {
        final lastMatch = matches.last;
        final parsed = parseCurrencyValue(lastMatch.group(0)!);
        if (parsed != null) {
          foundRate = parsed;
          working = working
              .replaceRange(lastMatch.start, lastMatch.end, ' ')
              .trim();
        }
      }
    }

    working = working
        .replaceAll(RegExp(r'[\(\[\]\)]'), ' ')
        .replaceAll(RegExp(r'[\-:;|]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return _InlineExtraction(
      modelName: working,
      dailyRate: foundRate,
      quantity: foundQty,
      unitCodes: foundCodes,
    );
  }
}

class _LineAnalysis {
  final String? modelName;
  final double? dailyRate;
  final double? lateFeePerHour;
  final int? quantity;
  final List<String> explicitCodes;
  final bool isAddon;
  final String? categoryName;
  final String? serialNumber;
  final List<BulkImportTier> tiers;
  final List<String> extraNotes;

  const _LineAnalysis({
    this.modelName,
    this.dailyRate,
    this.lateFeePerHour,
    this.quantity,
    this.explicitCodes = const [],
    this.isAddon = false,
    this.categoryName,
    this.serialNumber,
    this.tiers = const [],
    this.extraNotes = const [],
  });

  bool get hasModelName => modelName != null && modelName!.isNotEmpty;
  bool get hasPrice => dailyRate != null || tiers.isNotEmpty;
  bool get hasQuantity => quantity != null;
  bool get isEmpty =>
      !hasModelName &&
      !hasPrice &&
      !hasQuantity &&
      explicitCodes.isEmpty &&
      tiers.isEmpty;
}

class _PendingItemBlock {
  String? modelName;
  double? dailyRate;
  double? lateFeePerHour;
  int? quantity;
  final List<String> explicitCodes = [];
  bool isAddon = false;
  String? categoryName;
  String? serialNumber;
  final List<BulkImportTier> tiers = [];
  final List<String> extraNotes = [];

  bool get hasModelName => modelName != null && modelName!.isNotEmpty;

  bool get isValidItem =>
      hasModelName &&
      (dailyRate != null ||
          quantity != null ||
          explicitCodes.isNotEmpty ||
          tiers.isNotEmpty);

  void mergeAttributesFrom(_LineAnalysis other) {
    if (other.dailyRate != null && dailyRate == null) {
      dailyRate = other.dailyRate;
    }
    if (other.lateFeePerHour != null && lateFeePerHour == null) {
      lateFeePerHour = other.lateFeePerHour;
    }
    if (other.quantity != null && quantity == null) {
      quantity = other.quantity;
    }
    if (other.explicitCodes.isNotEmpty) {
      explicitCodes.addAll(other.explicitCodes);
    }
    if (other.tiers.isNotEmpty) {
      tiers.addAll(other.tiers);
      dailyRate = InventoryTextParser.resolvePrimaryDailyRate(tiers);
    }
    if (other.isAddon) {
      isAddon = true;
    }
    if (other.categoryName != null && categoryName == null) {
      categoryName = other.categoryName;
    }
    if (other.serialNumber != null && serialNumber == null) {
      serialNumber = other.serialNumber;
    }
    if (other.extraNotes.isNotEmpty) {
      extraNotes.addAll(other.extraNotes);
    }
  }

  void mergeAllFrom(_LineAnalysis other) {
    if (other.hasModelName) {
      modelName = other.modelName;
    }
    mergeAttributesFrom(other);
  }

  List<BulkImportDraftItem> toDraftItems() {
    final cleanModel = (modelName ?? '').trim();
    if (cleanModel.isEmpty) return [];

    final resolvedTiers = tiers.isNotEmpty
        ? List<BulkImportTier>.from(tiers)
        : <BulkImportTier>[
            BulkImportTier(
              label: '24 Jam',
              durationHours: 24,
              price: dailyRate ?? 0.0,
            ),
          ];

    final resolvedRate =
        dailyRate ?? InventoryTextParser.resolvePrimaryDailyRate(resolvedTiers);
    final resolvedNotes = extraNotes.isEmpty ? null : extraNotes.join(' • ');
    final items = <BulkImportDraftItem>[];

    if (explicitCodes.isNotEmpty) {
      for (final code in explicitCodes) {
        items.add(
          BulkImportDraftItem(
            id: InventoryTextParser.nextDraftId(),
            modelName: cleanModel,
            categoryName: categoryName,
            dailyRate: resolvedRate,
            lateFeePerHour: lateFeePerHour,
            isAddon: isAddon,
            unitCode: code.toUpperCase(),
            serialNumber: explicitCodes.length == 1 ? serialNumber : null,
            tiers: resolvedTiers,
            notes: resolvedNotes,
          ),
        );
      }
    } else {
      final count = (quantity ?? 1).clamp(1, 200);
      for (var i = 0; i < count; i++) {
        items.add(
          BulkImportDraftItem(
            id: InventoryTextParser.nextDraftId(),
            modelName: cleanModel,
            categoryName: categoryName,
            dailyRate: resolvedRate,
            lateFeePerHour: lateFeePerHour,
            isAddon: isAddon,
            unitCode: null,
            serialNumber: count == 1 ? serialNumber : null,
            tiers: resolvedTiers,
            notes: resolvedNotes,
          ),
        );
      }
    }
    return items;
  }
}

class _InlineExtraction {
  final String modelName;
  final double? dailyRate;
  final int? quantity;
  final List<String> unitCodes;

  const _InlineExtraction({
    required this.modelName,
    this.dailyRate,
    this.quantity,
    this.unitCodes = const [],
  });
}
