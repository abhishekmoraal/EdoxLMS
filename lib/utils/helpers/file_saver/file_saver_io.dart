import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../../logging/logger.dart';
import 'file_saver.dart';

/// Android: the public Downloads folder; if that is not allowed (old Android), the app's own folder.
/// iOS and desktop: the Downloads folder when there is one, else the app's documents folder.
Future<XSavedFile> saveFile(Uint8List bytes, String name, String mimeType) async {
  if (Platform.isAndroid) {
    try {
      final downloads = Directory('/storage/emulated/0/Download');
      if (await downloads.exists()) {
        final file = await _write(downloads, name, bytes);
        return XSavedFile(name: name, path: file.path, inDownloads: true);
      }
    } catch (e) {
      XLoggerHelper.warning('Could not save to Downloads, using the app folder: $e');
    }
  }
  Directory? folder;
  if (!Platform.isAndroid && !Platform.isIOS) {
    try {
      folder = await getDownloadsDirectory();
    } catch (_) {}
  }
  folder ??= await getApplicationDocumentsDirectory();
  final file = await _write(folder, name, bytes);
  return XSavedFile(name: name, path: file.path, inDownloads: folder.path.toLowerCase().contains('download'));
}

/// Writes [name], or "name (1).ext" ... when a file with that name is already there.
Future<File> _write(Directory folder, String name, Uint8List bytes) async {
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final extension = dot > 0 ? name.substring(dot) : '';
  var file = File('${folder.path}/$name');
  for (var i = 1; await file.exists(); i++) {
    file = File('${folder.path}/$base ($i)$extension');
  }
  return file.writeAsBytes(bytes, flush: true);
}
