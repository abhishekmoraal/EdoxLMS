import 'dart:convert';
import 'dart:io';

import 'package:edoxlms/common/widgets/images/logo.dart';
import 'package:edoxlms/common/widgets/loaders/animation_view.dart';
import 'package:edoxlms/utils/assets/app_assets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';

void main() {
  test('every XAssets path is a file in a folder registered in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final path in XAssets.all) {
      expect(File(path).existsSync(), isTrue, reason: '$path is missing');
      final folder = path.substring(0, path.lastIndexOf('/') + 1);
      expect(pubspec, contains('- $folder'), reason: '$folder is not in pubspec.yaml');
    }
    expect(pubspec, contains('image_path: "${XAssets.appIcon}"'));
  });

  test('no hard-coded asset paths in the app code (only in XAssets)', () {
    final hits = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.replaceAll(r'\', '/').endsWith('utils/assets/app_assets.dart')) {
        continue;
      }
      if (file.readAsStringSync().contains(RegExp(r"'assets/"))) hits.add(file.path);
    }
    expect(hits, isEmpty);
  });

  test('every Lottie file is a valid animation', () async {
    for (final path in XAssets.all.where((p) => p.endsWith('.json'))) {
      final bytes = File(path).readAsBytesSync();
      expect(jsonDecode(utf8.decode(bytes)), isA<Map>(), reason: path);
      final composition = await LottieComposition.fromBytes(bytes);
      expect(composition.duration, greaterThan(Duration.zero), reason: path);
    }
  });

  testWidgets('the logo and animations load from the bundle', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Column(children: [XLogo(size: 40), XAnimation(XAssets.lottieSuccess, size: 60)])),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final logo = await rootBundle.load(XAssets.logo);
    expect(logo.lengthInBytes, greaterThan(100));
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(LottieBuilder), findsOneWidget);
  });
}
