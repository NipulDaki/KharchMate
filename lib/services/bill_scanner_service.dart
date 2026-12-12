import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/scanned_bill_data.dart';
import 'package:kharch_mate/services/bill_parser_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

enum BillScanSource { camera, gallery, pdf }

/// On-device bill and receipt scanner supporting camera photos, gallery images,
/// and PDF invoices/payslips. All OCR processing runs locally with zero cloud upload.
class BillScannerService {
  final ImagePicker _imagePicker;
  final BillParserService _parser;

  BillScannerService({
    ImagePicker? imagePicker,
    BillParserService? parser,
  })  : _imagePicker = imagePicker ?? ImagePicker(),
        _parser = parser ?? const BillParserService();

  /// Opens camera, gallery, or PDF file picker, runs on-device OCR, and returns
  /// parsed bill data. Returns `null` if the user cancels selection.
  Future<ScannedBillData?> scanBill(BillScanSource source) async {
    if (source == BillScanSource.pdf) {
      return _scanPdfBill();
    }

    final pickedFile = await _imagePicker.pickImage(
      source: source == BillScanSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      imageQuality: 90,
      maxWidth: 2048,
      maxHeight: 2048,
    );

    if (pickedFile == null) {
      return null;
    }

    final savedImagePath = await _persistReceiptCopy(pickedFile.path);
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(savedImagePath);
      final recognized = await recognizer.processImage(inputImage);
      return _parser.parse(recognized.text, imagePath: savedImagePath);
    } finally {
      await recognizer.close();
    }
  }

  Future<ScannedBillData?> _scanPdfBill() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );

    if (files.isEmpty) {
      return null;
    }

    final picked = files.first;
    final bytes = await picked.xFile.readAsBytes();
    if (bytes.isEmpty) {
      return null;
    }

    final receiptsDir = await _ensureReceiptsDir();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final textBuffer = StringBuffer();
    String? firstPageImagePath;
    final tempPagePaths = <String>[];

    try {
      var pageIndex = 0;
      await for (final raster in Printing.raster(bytes, dpi: 200)) {
        if (pageIndex >= 2) break;
        final pngBytes = await raster.toPng();
        final pagePath = p.join(
          receiptsDir.path,
          'bill_${timestamp}_p${pageIndex + 1}.png',
        );
        await File(pagePath).writeAsBytes(pngBytes, flush: true);

        if (pageIndex == 0) {
          firstPageImagePath = pagePath;
        } else {
          tempPagePaths.add(pagePath);
        }

        final inputImage = InputImage.fromFilePath(pagePath);
        final recognized = await recognizer.processImage(inputImage);
        if (recognized.text.trim().isNotEmpty) {
          textBuffer.writeln(recognized.text);
        }
        pageIndex++;
      }

      return _parser.parse(
        textBuffer.toString(),
        imagePath: firstPageImagePath,
      );
    } finally {
      await recognizer.close();
      for (final tempPath in tempPagePaths) {
        try {
          final file = File(tempPath);
          if (await file.exists()) {
            await file.delete();
          }
        } catch (_) {}
      }
    }
  }

  /// Matches scanned bill data strictly against the user's existing categories.
  /// Returns `null` if no matching category is present.
  CategoryModel? matchCategory(
    ScannedBillData billData,
    List<CategoryModel> availableCategories,
  ) {
    return _parser.matchCategory(billData, availableCategories);
  }

  Future<Directory> _ensureReceiptsDir() async {
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final receiptsDir = Directory(p.join(docsDir.path, 'receipts'));
      if (!await receiptsDir.exists()) {
        await receiptsDir.create(recursive: true);
      }
      return receiptsDir;
    } catch (_) {
      final tempDir = Directory.systemTemp;
      final receiptsDir = Directory(p.join(tempDir.path, 'kharchmate_receipts'));
      if (!await receiptsDir.exists()) {
        await receiptsDir.create(recursive: true);
      }
      return receiptsDir;
    }
  }

  Future<String> _persistReceiptCopy(String sourcePath) async {
    try {
      final receiptsDir = await _ensureReceiptsDir();
      final ext = p.extension(sourcePath).isNotEmpty
          ? p.extension(sourcePath)
          : '.jpg';
      final fileName = 'bill_${DateTime.now().millisecondsSinceEpoch}$ext';
      final targetPath = p.join(receiptsDir.path, fileName);
      final copied = await File(sourcePath).copy(targetPath);
      return copied.path;
    } catch (_) {
      return sourcePath;
    }
  }
}
