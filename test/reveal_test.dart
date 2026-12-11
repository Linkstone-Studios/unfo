import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/platform/host_actions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('macOS reveal asks Finder to select the item', () async {
    final file = File('${Directory.systemTemp.path}/unfo_reveal_probe.txt')
      ..writeAsStringSync('probe');
    addTearDown(() {
      if (file.existsSync()) file.deleteSync();
    });
    final calls = <MethodCall>[];
    const channel = MethodChannel('com.unfo/host');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    await revealInFileManager(file.path);

    expect(calls, hasLength(1));
    expect(calls.single.method, 'reveal');
    expect(calls.single.arguments, file.path);
  }, skip: Platform.isMacOS ? false : 'Finder reveal is a macOS channel');

  test('preview asks the host to show the item', () async {
    final file = File('${Directory.systemTemp.path}/unfo_preview_probe.png')
      ..writeAsBytesSync(const [1, 2, 3]);
    addTearDown(() {
      if (file.existsSync()) file.deleteSync();
    });
    final calls = <MethodCall>[];
    const channel = MethodChannel('com.unfo/host');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    expect(showsInlinePreview('shot.PNG'), isTrue);
    expect(showsInlinePreview('clip.mp4'), isFalse);
    await previewItem(file.path);

    expect(calls.single.method, 'preview');
    expect(calls.single.arguments, file.path);
  }, skip: Platform.isMacOS ? false : 'Quick Look is a macOS channel');
}
