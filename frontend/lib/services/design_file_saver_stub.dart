import 'dart:io';

import 'package:file_picker/file_picker.dart';

Future<bool> saveDesignFile(String fileName, List<int> bytes) async {
  final path = await FilePicker.platform.saveFile(
    dialogTitle: 'Save combined design file',
    fileName: fileName,
  );
  if (path == null) return false;
  await File(path).writeAsBytes(bytes, flush: true);
  return true;
}
