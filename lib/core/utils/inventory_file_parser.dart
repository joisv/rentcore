import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'inventory_text_parser.dart';

export 'inventory_text_parser.dart' show BulkImportDraftItem, BulkImportTier;

/// Parses `.csv` and `.xlsx` spreadsheet files into [BulkImportDraftItem] rows,
/// mapping Indonesian and English column headers cleanly.
class InventoryFileParser {
  static const int maxImportFileBytes = 10 * 1024 * 1024; // 10 MB
  static const int maxXlsxFileBytes = maxImportFileBytes;
  static const int maxUncompressedEntryBytes = 25 * 1024 * 1024; // 25 MB
  static const int maxImportRows = 2000;
  static const int maxImportUnits = 2000;
  static const int maxImportColumns = 100;

  /// Parses a `.csv` or `.xlsx` file from raw bytes (or UTF-8 string for CSV).
  static List<BulkImportDraftItem> parseBytes({
    required Uint8List bytes,
    required String fileName,
  }) {
    if (bytes.length > maxImportFileBytes) {
      throw const FormatException(
        'Ukuran file impor melebihi batas maksimum 10 MB.',
      );
    }
    final lowerName = fileName.trim().toLowerCase();
    // Detect ZIP magic header (PK\x03\x04) or .xlsx extension
    final isZipHeader = bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;

    if (lowerName.endsWith('.xlsx') || isZipHeader) {
      return parseXlsxBytes(bytes);
    }

    final content = utf8.decode(bytes, allowMalformed: true);
    return parseCsv(content);
  }

  static String _readBoundedArchiveXml(ArchiveFile file) {
    if (file.size > maxUncompressedEntryBytes) {
      throw const FormatException(
        'Ukuran konten Excel melebihi batas maksimum yang diizinkan.',
      );
    }
    final output = _BoundedMemoryOutputStream(maxUncompressedEntryBytes);
    file.writeContent(output, freeMemory: true);
    return utf8.decode(output.toBytes(), allowMalformed: true);
  }

  /// Parses CSV text content (supporting both comma `,` and semicolon `;` delimiters)
  /// into a list of [BulkImportDraftItem].
  static List<BulkImportDraftItem> parseCsv(String csvContent) {
    final cleaned = csvContent.replaceFirst('\uFEFF', '').trim();
    if (cleaned.isEmpty) return [];

    final delimiter = _detectCsvDelimiter(cleaned);
    final rows = _parseCsvRows(cleaned, delimiter: delimiter);
    return _mapRowsToDraftItems(rows);
  }

  /// Parses an Excel `.xlsx` file from raw bytes into a list of [BulkImportDraftItem].
  static List<BulkImportDraftItem> parseXlsxBytes(Uint8List bytes) {
    if (bytes.isEmpty) return [];
    if (bytes.length > maxXlsxFileBytes) {
      throw const FormatException(
        'Ukuran file Excel melebihi batas maksimum 10 MB.',
      );
    }

    final archive = ZipDecoder().decodeBytes(bytes);
    if (archive.files.length > 500) {
      throw const FormatException(
        'File Excel mengandung terlalu banyak entri internal.',
      );
    }
    final sharedStrings = <String>[];

    // 1. Read xl/sharedStrings.xml if present
    final sharedFile = archive.findFile('xl/sharedStrings.xml');
    if (sharedFile != null) {
      final xmlStr = _readBoundedArchiveXml(sharedFile);
      final doc = XmlDocument.parse(xmlStr);
      for (final si in doc.findAllElements('si')) {
        final buffer = StringBuffer();
        for (final t in si.findAllElements('t')) {
          buffer.write(t.innerText);
        }
        sharedStrings.add(buffer.toString());
      }
    }

    // 2. Find first worksheet (xl/worksheets/sheet1.xml or any sheet*.xml)
    ArchiveFile? sheetFile = archive.findFile('xl/worksheets/sheet1.xml');
    if (sheetFile == null) {
      for (final file in archive.files) {
        if (file.isFile &&
            file.name.startsWith('xl/worksheets/sheet') &&
            file.name.endsWith('.xml')) {
          sheetFile = file;
          break;
        }
      }
    }
    if (sheetFile == null) return [];

    final sheetXml = _readBoundedArchiveXml(sheetFile);
    final sheetDoc = XmlDocument.parse(sheetXml);
    final rows = <List<String>>[];

    for (final rowEl in sheetDoc.findAllElements('row')) {
      final cellsByCol = <int, String>{};
      var maxCol = -1;
      var sequentialCol = 0;

      for (final cEl in rowEl.findElements('c')) {
        final refAttr = cEl.getAttribute('r');
        final colIndex = refAttr != null
            ? (_columnIndexFromCellRef(refAttr) ?? sequentialCol)
            : sequentialCol;
        if (colIndex > maxImportColumns) {
          throw const FormatException(
            'Jumlah kolom Excel melebihi batas maksimum 100 kolom.',
          );
        }
        sequentialCol = colIndex + 1;
        if (colIndex > maxCol) maxCol = colIndex;

        final typeAttr = cEl.getAttribute('t');
        String cellValue = '';

        if (typeAttr == 's') {
          final vText = cEl.getElement('v')?.innerText.trim() ?? '';
          final idx = int.tryParse(vText);
          if (idx != null && idx >= 0 && idx < sharedStrings.length) {
            cellValue = sharedStrings[idx];
          }
        } else if (typeAttr == 'inlineStr' || cEl.getElement('is') != null) {
          final isEl = cEl.getElement('is');
          if (isEl != null) {
            final buf = StringBuffer();
            for (final t in isEl.findAllElements('t')) {
              buf.write(t.innerText);
            }
            cellValue = buf.toString();
          }
        } else if (typeAttr == 'b') {
          final vText = cEl.getElement('v')?.innerText.trim() ?? '';
          cellValue = (vText == '1' || vText.toLowerCase() == 'true')
              ? 'Ya'
              : 'Tidak';
        } else {
          cellValue = cEl.getElement('v')?.innerText.trim() ?? '';
        }

        cellsByCol[colIndex] = cellValue.trim();
      }

      if (maxCol >= 0) {
        final rowList = List<String>.generate(
          maxCol + 1,
          (i) => cellsByCol[i] ?? '',
        );
        if (rowList.any((cell) => cell.trim().isNotEmpty)) {
          rows.add(rowList);
          if (rows.length > maxImportRows) {
            throw const FormatException(
              'Impor melebihi batas maksimum 2.000 baris. Pecah file menjadi beberapa bagian.',
            );
          }
        }
      }
    }

    return _mapRowsToDraftItems(rows);
  }

  /// Helper to build a valid minimal `.xlsx` byte payload from a 2D table of strings
  /// (useful for tests and local Excel template generation).
  static Uint8List buildSimpleXlsxBytes(List<List<String>> rows) {
    final archive = Archive();

    const contentTypesXml =
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '</Types>';

    const rootRelsXml =
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>';

    const workbookXml =
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheets><sheet name="Template" sheetId="1" r:id="rId1" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"/></sheets>'
        '</workbook>';

    const workbookRelsXml =
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>';

    final sheetBuf = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8"?>')
      ..write(
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>',
      );

    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      sheetBuf.write('<row r="${r + 1}">');
      for (var c = 0; c < row.length; c++) {
        final colLetter = _columnLetterFromIndex(c);
        final escaped = const HtmlEscape().convert(row[c]);
        sheetBuf.write(
          '<c r="$colLetter${r + 1}" t="inlineStr"><is><t>$escaped</t></is></c>',
        );
      }
      sheetBuf.write('</row>');
    }
    sheetBuf.write('</sheetData></worksheet>');

    void addXmlFile(String path, String xmlContent) {
      final data = utf8.encode(xmlContent);
      archive.addFile(ArchiveFile(path, data.length, data));
    }

    addXmlFile('[Content_Types].xml', contentTypesXml);
    addXmlFile('_rels/.rels', rootRelsXml);
    addXmlFile('xl/workbook.xml', workbookXml);
    addXmlFile('xl/_rels/workbook.xml.rels', workbookRelsXml);
    addXmlFile('xl/worksheets/sheet1.xml', sheetBuf.toString());

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  static List<BulkImportDraftItem> _mapRowsToDraftItems(
    List<List<String>> rows,
  ) {
    if (rows.isEmpty) return [];

    final headerRow = rows.first;
    final colMap = _resolveHeaderColumns(headerRow);
    final startRowIndex = colMap.hasRecognizedHeader ? 1 : 0;

    final results = <BulkImportDraftItem>[];

    for (var i = startRowIndex; i < rows.length; i++) {
      final row = rows[i];
      if (row.every((c) => c.trim().isEmpty)) continue;

      String cellAt(int? colIdx) {
        if (colIdx == null || colIdx < 0 || colIdx >= row.length) return '';
        return row[colIdx].trim();
      }

      final modelName = cellAt(colMap.modelCol);
      if (modelName.isEmpty) continue;

      final categoryName = cellAt(colMap.categoryCol);
      final rawRate = cellAt(colMap.dailyRateCol);
      final rawLateFee = cellAt(colMap.lateFeeCol);
      final rawUnitCode = cellAt(colMap.unitCodeCol);
      final rawSn = cellAt(colMap.serialNumberCol);
      final rawAddon = cellAt(colMap.addonCol);
      final rawNotes = cellAt(colMap.notesCol);
      final rawCondition = cellAt(colMap.conditionCol);
      final rawQty = cellAt(colMap.quantityCol);

      final tiersByHours = <int, BulkImportTier>{};
      if (rawRate.isNotEmpty) {
        final inlineExtracted = InventoryTextParser.extractExplicitMultiTiers(
          rawRate,
        );
        if (inlineExtracted.tiers.isNotEmpty) {
          for (final t in inlineExtracted.tiers) {
            tiersByHours[t.durationHours] = t;
          }
        } else {
          final parsedDaily = InventoryTextParser.parseCurrencyValue(rawRate);
          if (parsedDaily != null && parsedDaily > 0) {
            tiersByHours[24] = BulkImportTier(
              label: '24 Jam',
              durationHours: 24,
              price: parsedDaily,
            );
          }
        }
      }

      for (final entry in colMap.durationRateCols.entries) {
        final rawTierCell = cellAt(entry.key);
        if (rawTierCell.isEmpty) continue;
        final parsedPrice = InventoryTextParser.parseCurrencyValue(rawTierCell);
        if (parsedPrice != null && parsedPrice > 0) {
          tiersByHours[entry.value.hours] = BulkImportTier(
            label: entry.value.label,
            durationHours: entry.value.hours,
            price: parsedPrice,
          );
        }
      }

      final parsedTiers = tiersByHours.values.toList()
        ..sort((a, b) => a.durationHours.compareTo(b.durationHours));
      final dailyRate = parsedTiers.isNotEmpty
          ? InventoryTextParser.resolvePrimaryDailyRate(parsedTiers)
          : (InventoryTextParser.parseCurrencyValue(rawRate) ?? 0.0);
      final lateFee = rawLateFee.isNotEmpty
          ? InventoryTextParser.parseCurrencyValue(rawLateFee)
          : null;
      final isAddon = _parseAddonFlag(rawAddon);
      final condition = rawCondition.isNotEmpty ? rawCondition : 'good';
      final qty = _parseQuantity(rawQty);

      final expandedCount = rawUnitCode.contains(',')
          ? rawUnitCode.split(',').where((c) => c.trim().isNotEmpty).length
          : qty.clamp(1, 200);
      if (results.length + expandedCount > maxImportUnits) {
        throw const FormatException(
          'Impor melebihi batas maksimum 2.000 unit. Pecah file menjadi beberapa bagian.',
        );
      }

      if (rawUnitCode.contains(',')) {
        final codes = rawUnitCode
            .split(',')
            .map((c) => c.trim().toUpperCase())
            .where((c) => c.isNotEmpty)
            .toList();
        for (final code in codes) {
          results.add(
            BulkImportDraftItem(
              id: InventoryTextParser.nextDraftId(),
              modelName: modelName,
              categoryName: categoryName.isNotEmpty ? categoryName : null,
              dailyRate: dailyRate,
              lateFeePerHour: lateFee,
              isAddon: isAddon,
              unitCode: code,
              serialNumber: (rawSn.isNotEmpty && codes.length == 1)
                  ? rawSn.toUpperCase()
                  : null,
              condition: condition,
              tiers: List<BulkImportTier>.from(parsedTiers),
              notes: rawNotes.isNotEmpty ? rawNotes : null,
            ),
          );
        }
      } else {
        final count = qty.clamp(1, 200);
        for (var q = 0; q < count; q++) {
          results.add(
            BulkImportDraftItem(
              id: InventoryTextParser.nextDraftId(),
              modelName: modelName,
              categoryName: categoryName.isNotEmpty ? categoryName : null,
              dailyRate: dailyRate,
              lateFeePerHour: lateFee,
              isAddon: isAddon,
              unitCode: (rawUnitCode.isNotEmpty && count == 1)
                  ? rawUnitCode.toUpperCase()
                  : null,
              serialNumber:
                  (rawSn.isNotEmpty && count == 1) ? rawSn.toUpperCase() : null,
              condition: condition,
              tiers: List<BulkImportTier>.from(parsedTiers),
              notes: rawNotes.isNotEmpty ? rawNotes : null,
            ),
          );
        }
      }
    }

    return results;
  }

  static ({int hours, String label})? _parseDurationHeaderSpec(String norm) {
    if (norm.contains('denda') || norm.contains('late fee')) {
      return null;
    }
    final numUnitMatch = RegExp(
      r'\b(\d+)\s*(jam|hr|hours?|hari|days?|minggu|weeks?|bulan|months?)\b',
    ).firstMatch(norm);
    if (numUnitMatch != null) {
      final val = int.tryParse(numUnitMatch.group(1)!) ?? 0;
      final unit = numUnitMatch.group(2)!;
      if (val > 0) {
        if (unit.startsWith('hari') || unit.startsWith('day')) {
          final hours = val * 24;
          final label = val == 1 ? '24 Jam' : '$val Hari';
          return (hours: hours, label: label);
        }
        if (unit.startsWith('minggu') || unit.startsWith('week')) {
          return (hours: val * 168, label: '$val Minggu');
        }
        if (unit.startsWith('bulan') || unit.startsWith('month')) {
          return (hours: val * 720, label: '$val Bulan');
        }
        return (hours: val, label: '$val Jam');
      }
    }
    if (norm.contains('mingguan') || norm.contains('weekly')) {
      return (hours: 168, label: '1 Minggu');
    }
    if (norm.contains('bulanan') || norm.contains('monthly')) {
      return (hours: 720, label: '1 Bulan');
    }
    return null;
  }

  static _HeaderColumnMap _resolveHeaderColumns(List<String> headerRow) {
    int? modelCol;
    int? categoryCol;
    int? dailyRateCol;
    final durationRateCols = <int, ({int hours, String label})>{};
    int? lateFeeCol;
    int? unitCodeCol;
    int? serialNumberCol;
    int? addonCol;
    int? notesCol;
    int? conditionCol;
    int? quantityCol;

    for (var i = 0; i < headerRow.length; i++) {
      final raw = headerRow[i].trim().toLowerCase();
      if (raw.isEmpty) continue;
      final norm = raw
          .replaceAll(RegExp(r'[\(\)\[\]/\-_.]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      final durationSpec = _parseDurationHeaderSpec(norm);
      final isRateLike = norm.contains('tarif') ||
          norm.contains('harga') ||
          norm.contains('sewa') ||
          norm.contains('rate') ||
          norm.contains('price') ||
          norm == 'paket' ||
          RegExp(
            r'^\d+\s*(jam|hr|hours?|hari|days?|minggu|weeks?|bulan|months?)$',
          ).hasMatch(norm);

      if (modelCol == null &&
          (norm.contains('nama model') ||
              norm == 'model' ||
              norm == 'model name' ||
              norm.contains('nama barang') ||
              norm.contains('nama produk') ||
              norm == 'produk' ||
              norm == 'item')) {
        modelCol = i;
      } else if (categoryCol == null &&
          (norm.contains('kategori') || norm.contains('category'))) {
        categoryCol = i;
      } else if (lateFeeCol == null &&
          (norm.contains('denda') || norm.contains('late fee'))) {
        lateFeeCol = i;
      } else if (durationSpec != null && isRateLike) {
        durationRateCols[i] = durationSpec;
      } else if (dailyRateCol == null &&
          (norm.contains('tarif') ||
              norm.contains('harga sewa') ||
              norm == 'harga' ||
              norm.contains('daily rate') ||
              norm == 'rate' ||
              norm == 'price')) {
        dailyRateCol = i;
      } else if (unitCodeCol == null &&
          (norm.contains('kode unit') ||
              norm == 'kode' ||
              norm.contains('unit code') ||
              norm.contains('asset code') ||
              norm.contains('kode aset') ||
              norm == 'barcode')) {
        unitCodeCol = i;
      } else if (serialNumberCol == null &&
          (norm.contains('serial') ||
              norm == 'sn' ||
              norm.contains('no seri') ||
              norm.contains('nomor seri'))) {
        serialNumberCol = i;
      } else if (addonCol == null &&
          (norm.contains('add on') ||
              norm.contains('addon') ||
              norm.contains('aksesoris'))) {
        addonCol = i;
      } else if (notesCol == null &&
          (norm.contains('catatan') ||
              norm.contains('note') ||
              norm.contains('keterangan') ||
              norm.contains('deskripsi'))) {
        notesCol = i;
      } else if (conditionCol == null &&
          (norm.contains('kondisi') ||
              norm.contains('condition') ||
              norm == 'grade')) {
        conditionCol = i;
      } else if (quantityCol == null &&
          (norm == 'jumlah' ||
              norm == 'qty' ||
              norm == 'quantity' ||
              norm == 'kuantitas')) {
        quantityCol = i;
      }
    }

    final hasRecognized = modelCol != null ||
        dailyRateCol != null ||
        durationRateCols.isNotEmpty ||
        unitCodeCol != null ||
        categoryCol != null;

    return _HeaderColumnMap(
      hasRecognizedHeader: hasRecognized,
      modelCol: modelCol ?? 0,
      categoryCol: categoryCol ?? (hasRecognized ? null : 1),
      dailyRateCol: dailyRateCol ?? (hasRecognized ? null : 2),
      durationRateCols: durationRateCols,
      lateFeeCol: lateFeeCol ?? (hasRecognized ? null : 3),
      unitCodeCol: unitCodeCol ?? (hasRecognized ? null : 4),
      serialNumberCol: serialNumberCol ?? (hasRecognized ? null : 5),
      addonCol: addonCol ?? (hasRecognized ? null : 6),
      notesCol: notesCol ?? (hasRecognized ? null : 7),
      conditionCol: conditionCol,
      quantityCol: quantityCol,
    );
  }

  static int _parseQuantity(String rawQty) {
    final trimmed = rawQty.trim();
    if (trimmed.isEmpty) return 1;
    final directNum = double.tryParse(trimmed.replaceAll(',', '.'));
    if (directNum != null && directNum.isFinite) {
      return directNum.round();
    }
    final firstNumMatch = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(trimmed);
    if (firstNumMatch != null) {
      final parsed = double.tryParse(
        firstNumMatch.group(0)!.replaceAll(',', '.'),
      );
      if (parsed != null && parsed.isFinite) {
        return parsed.round();
      }
    }
    return 1;
  }

  static bool _parseAddonFlag(String raw) {
    final norm = raw.trim().toLowerCase();
    if (norm.isEmpty) return false;
    return norm == 'ya' ||
        norm == 'yes' ||
        norm == 'true' ||
        norm == '1' ||
        norm == 'y' ||
        norm == 'add-on' ||
        norm == 'addon' ||
        norm == 'aksesoris';
  }

  static String _detectCsvDelimiter(String content) {
    final nl = content.indexOf('\n');
    final cr = content.indexOf('\r');
    var end = content.length;
    if (nl >= 0 && nl < end) end = nl;
    if (cr >= 0 && cr < end) end = cr;
    final firstLine = content.substring(0, end);
    var commaCount = 0;
    var semicolonCount = 0;
    var inQuotes = false;
    for (var i = 0; i < firstLine.length; i++) {
      final ch = firstLine[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < firstLine.length && firstLine[i + 1] == '"') {
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (!inQuotes) {
        if (ch == ',') commaCount++;
        if (ch == ';') semicolonCount++;
      }
    }
    return semicolonCount > commaCount ? ';' : ',';
  }

  static List<List<String>> _parseCsvRows(
    String content, {
    required String delimiter,
  }) {
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final currentCell = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < content.length; i++) {
      final ch = content[i];

      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < content.length && content[i + 1] == '"') {
            currentCell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          currentCell.write(ch);
        }
      } else {
        if (ch == '"' && currentCell.toString().trim().isEmpty) {
          currentCell.clear();
          inQuotes = true;
        } else if (ch == delimiter) {
          currentRow.add(currentCell.toString().trim());
          if (currentRow.length > maxImportColumns) {
            throw const FormatException(
              'Jumlah kolom CSV melebihi batas maksimum 100 kolom.',
            );
          }
          currentCell.clear();
        } else if (ch == '\r' || ch == '\n') {
          if (ch == '\r' && i + 1 < content.length && content[i + 1] == '\n') {
            i++;
          }
          currentRow.add(currentCell.toString().trim());
          currentCell.clear();
          if (currentRow.any((c) => c.isNotEmpty)) {
            rows.add(currentRow);
            if (rows.length > maxImportRows) {
              throw const FormatException(
                'Impor melebihi batas maksimum 2.000 baris. Pecah file menjadi beberapa bagian.',
              );
            }
          }
          currentRow = <String>[];
        } else {
          currentCell.write(ch);
        }
      }
    }

    if (currentCell.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(currentCell.toString().trim());
      if (currentRow.any((c) => c.isNotEmpty)) {
        rows.add(currentRow);
        if (rows.length > maxImportRows) {
          throw const FormatException(
            'Impor melebihi batas maksimum 2.000 baris. Pecah file menjadi beberapa bagian.',
          );
        }
      }
    }

    return rows;
  }

  static int? _columnIndexFromCellRef(String ref) {
    final letters = RegExp(r'^[A-Za-z]+').stringMatch(ref);
    if (letters == null || letters.isEmpty) return null;
    // Reject >3-letter refs before base-26 math to prevent 64-bit int overflow.
    if (letters.length > 3) return maxImportColumns + 1;
    var index = 0;
    for (final codeUnit in letters.toUpperCase().codeUnits) {
      index = index * 26 + (codeUnit - 64);
    }
    return index - 1;
  }

  static String _columnLetterFromIndex(int index) {
    var n = index + 1;
    var result = '';
    while (n > 0) {
      final rem = (n - 1) % 26;
      result = String.fromCharCode(65 + rem) + result;
      n = (n - 1) ~/ 26;
    }
    return result;
  }
}

class _HeaderColumnMap {
  final bool hasRecognizedHeader;
  final int? modelCol;
  final int? categoryCol;
  final int? dailyRateCol;
  final Map<int, ({int hours, String label})> durationRateCols;
  final int? lateFeeCol;
  final int? unitCodeCol;
  final int? serialNumberCol;
  final int? addonCol;
  final int? notesCol;
  final int? conditionCol;
  final int? quantityCol;

  const _HeaderColumnMap({
    required this.hasRecognizedHeader,
    this.modelCol,
    this.categoryCol,
    this.dailyRateCol,
    this.durationRateCols = const {},
    this.lateFeeCol,
    this.unitCodeCol,
    this.serialNumberCol,
    this.addonCol,
    this.notesCol,
    this.conditionCol,
    this.quantityCol,
  });
}

class _BoundedMemoryOutputStream extends OutputStream {
  final int maxBytes;
  final OutputMemoryStream _inner = OutputMemoryStream();

  _BoundedMemoryOutputStream(this.maxBytes)
      : super(byteOrder: ByteOrder.littleEndian);

  @override
  int get length => _inner.length;

  void _ensureWithinLimit(int incoming) {
    if (_inner.length + incoming > maxBytes) {
      throw const FormatException(
        'Ukuran konten Excel melebihi batas maksimum yang diizinkan.',
      );
    }
  }

  @override
  void clear() => _inner.clear();

  @override
  void flush() => _inner.flush();

  @override
  void writeByte(int value) {
    _ensureWithinLimit(1);
    _inner.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final count = length ?? bytes.length;
    if (count <= 0) return;
    _ensureWithinLimit(count);
    _inner.writeBytes(bytes, length: count);
  }

  @override
  void writeStream(InputStream stream) {
    const chunkSize = 64 * 1024;
    while (!stream.isEOS) {
      final chunk = stream.readBytes(chunkSize).toUint8List();
      if (chunk.isEmpty) break;
      writeBytes(chunk);
    }
  }

  @override
  Uint8List subset(int start, [int? end]) => _inner.subset(start, end);

  Uint8List toBytes() => _inner.getBytes();
}
