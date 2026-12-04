import 'dart:typed_data';

import 'file_saver_io.dart' if (dart.library.js_interop) 'file_saver_web.dart' as platform;

/// -- Where a file was saved. [path] is null on the web (the browser downloaded it).
class XSavedFile {
  const XSavedFile({required this.name, this.path, this.inDownloads = false});

  final String name;
  final String? path;

  /// Saved in the phone's Downloads folder (otherwise in the app's own folder).
  final bool inDownloads;
}

/// -- Saves a file the user downloads: a normal browser download on the web; on Android the Downloads folder.
class XFileSaver {
  XFileSaver._();

  static Future<XSavedFile> save(Uint8List bytes, String name, {required String mimeType}) =>
      platform.saveFile(bytes, name, mimeType);
}
