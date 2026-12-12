import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unfo/src/models/file_kind.dart';
import 'package:unfo/src/models/file_node.dart';
import 'package:unfo/src/platform/host_actions.dart';
import 'package:unfo/src/state/scan_controller.dart';
import 'package:unfo/src/theme.dart';
import 'package:unfo/src/ui/home_page.dart';
import 'package:unfo/src/ui/stamp.dart';
import 'package:unfo/src/ui/treemap_view.dart';
import 'package:unfo/src/ui/unfo_app.dart';
import 'package:unfo/src/ui/window_chrome.dart';

void main() {
  testWidgets('welcome offers a folder scan', (tester) async {
    await tester.pumpWidget(const UnfoApp());
    expect(find.text('Unfo'), findsWidgets);
    expect(find.text('Choose a folder'), findsOneWidget);
    expect(find.textContaining('Names stay on the blocks'), findsOneWidget);
  });

  testWidgets('a finished scan lists what is inside the folder', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('unfo_ui_');
    File('${root.path}/movie.mp4').writeAsBytesSync(List<int>.filled(8000, 7));
    File('${root.path}/note.txt').writeAsStringSync('hello');
    final movies = Directory('${root.path}/Movies')..createSync();
    File('${movies.path}/clip.mp4').writeAsBytesSync(List<int>.filled(9000, 1));
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    final controller = ScanController();
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(1280, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildUnfoTheme(),
        home: HomePage(controller: controller),
      ),
    );
    await tester.runAsync(() => controller.scan(root.path));
    await tester.pump();

    expect(controller.error, isNull);
    expect(controller.root!.fileCount, 3);
    expect(
      controller.root!.children.map((node) => node.name),
      containsAll(['movie.mp4', 'note.txt', 'Movies']),
    );
    expect(find.text(controller.root!.name), findsWidgets);
    expect(find.byType(TreemapView), findsOneWidget);
    expect(find.text(revealLabel()), findsWidgets);

    final moviesNode = controller.root!.children.firstWhere(
      (node) => node.name == 'Movies',
    );
    controller.focus(moviesNode);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(controller.current!.name, 'Movies');
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);

    controller.goUp();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.enterText(find.byType(TextField), 'note');
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.snapshot, isNotNull);
    expect(controller.snapshot!.shown.single.name, 'note.txt');
  });

  testWidgets('toolbar search stays put while a scan counts files', (
    tester,
  ) async {
    final controller = ScanController();
    addTearDown(controller.dispose);
    final root = FileNode(
      name: 'acm',
      path: '/Users/acm',
      isDirectory: true,
      size: 1,
      fileCount: 1,
      skipCount: 0,
      kind: FileKind.folder,
      dominantKind: FileKind.folder,
      children: [],
    );
    controller.root = root;
    controller.current = root;
    controller.stack = [root];
    controller.scanning = true;
    controller.filesSeen = 12;
    controller.bytesSeen = 4096;
    controller.statusPath = '/Users/acm/notes';
    controller.volume = const VolumeSpace(
      totalBytes: 500000000000,
      availableBytes: 150000000000,
    );

    Future<void> pumpAt(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildUnfoTheme(),
          home: HomePage(controller: controller),
        ),
      );
      await tester.pump();
    }

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final size in const [Size(1280, 840), Size(980, 640)]) {
      await pumpAt(size);
      expect(tester.takeException(), isNull);

      Rect search() => tester.getRect(find.byType(TextField));
      Rect folder() => tester.getRect(
        find.ancestor(
          of: find.byIcon(Icons.folder_open),
          matching: find.byType(IconButton),
        ),
      );
      Rect summary() => tester.getRect(find.textContaining('free'));

      final searchBefore = search();
      final folderBefore = folder();
      final summaryBefore = summary();
      expect(folderBefore.right, closeTo(size.width - 12, 0.1));
      expect(searchBefore.left - summaryBefore.right, closeTo(12, 1));
      expect(
        (searchBefore.center.dy - folderBefore.center.dy).abs(),
        lessThan(1),
      );
      final stop = tester.getRect(find.widgetWithText(TextButton, 'Stop'));
      expect(stop.right, closeTo(folderBefore.right, 0.5));
      expect(
        tester.getRect(find.text('12 files · 4.10 KB')).left,
        closeTo(tester.getTopLeft(find.byType(UnfoMark)).dx, 0.5),
      );
      if (Platform.isMacOS) {
        expect(
          tester.getTopLeft(find.byType(UnfoMark)).dy,
          greaterThan(macTrafficLightBand - 1),
        );
      }

      controller.filesSeen = 4822953;
      controller.bytesSeen = 368000000000;
      controller.notifyListeners();
      await tester.pump();

      expect(search(), searchBefore);
      expect(folder(), folderBefore);
      expect(summary().right, closeTo(summaryBefore.right, 0.1));
      expect(tester.takeException(), isNull);

      controller.volume = null;
      controller.notifyListeners();
      await tester.pump();
      expect(search(), searchBefore);
      expect(folder(), folderBefore);
      expect(tester.takeException(), isNull);

      controller.filesSeen = 12;
      controller.bytesSeen = 4096;
      controller.volume = const VolumeSpace(
        totalBytes: 500000000000,
        availableBytes: 150000000000,
      );
      controller.notifyListeners();
      await tester.pump();
    }
  });

  testWidgets('the logo asks before returning to the start', (tester) async {
    final controller = ScanController();
    addTearDown(controller.dispose);
    final root = FileNode(
      name: 'notes',
      path: '/Users/acm/notes',
      isDirectory: true,
      size: 10,
      fileCount: 1,
      skipCount: 0,
      kind: FileKind.folder,
      dominantKind: FileKind.folder,
      children: [],
    );
    controller.root = root;
    controller.current = root;
    controller.stack = [root];
    tester.view.physicalSize = const Size(1280, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildUnfoTheme(),
        home: HomePage(controller: controller),
      ),
    );
    await tester.pump();

    await tester.tap(find.byType(UnfoMark));
    await tester.pumpAndSettle();
    expect(find.text('Back to the start?'), findsOneWidget);
    expect(
      find.text('Unfo leaves this folder and returns to the start screen.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(controller.root, isNotNull);
    expect(find.byType(TreemapView), findsOneWidget);

    await tester.tap(find.byType(UnfoMark));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go to the start'));
    await tester.pumpAndSettle();
    expect(controller.root, isNull);
    expect(find.text('Choose a folder'), findsOneWidget);
  });

  testWidgets('a full trash offers to open it', (tester) async {
    final controller = ScanController();
    addTearDown(controller.dispose);
    final root = FileNode(
      name: 'notes',
      path: '/Users/acm/notes',
      isDirectory: true,
      size: 10,
      fileCount: 1,
      skipCount: 0,
      kind: FileKind.folder,
      dominantKind: FileKind.folder,
      children: [],
    );
    controller.root = root;
    controller.current = root;
    controller.stack = [root];
    controller.trashHolding = 4200000000;
    tester.view.physicalSize = const Size(1280, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildUnfoTheme(),
        home: HomePage(controller: controller),
      ),
    );
    await tester.pump();

    expect(find.textContaining('is holding'), findsOneWidget);
    expect(find.textContaining('Emptying it is what frees'), findsOneWidget);
    expect(find.text('Open $trashLabel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a selected picture is shown before it can be trashed', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('unfo_preview_');
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    final file = File('${directory.path}/shot.png')..writeAsBytesSync(png);
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    final picture = FileNode(
      name: 'shot.png',
      path: file.path,
      isDirectory: false,
      size: png.length,
      fileCount: 1,
      skipCount: 0,
      kind: FileKind.image,
      dominantKind: FileKind.image,
      children: [],
    );
    final root = FileNode(
      name: 'notes',
      path: directory.path,
      isDirectory: true,
      size: png.length,
      fileCount: 1,
      skipCount: 0,
      kind: FileKind.folder,
      dominantKind: FileKind.image,
      children: [picture],
    );
    final controller = ScanController();
    addTearDown(controller.dispose);
    controller.root = root;
    controller.current = root;
    controller.stack = [root];
    controller.select(picture);
    tester.view.physicalSize = const Size(1280, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildUnfoTheme(),
        home: HomePage(controller: controller),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('inline-preview')), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a finished scan lists the largest files and names junk', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('unfo_large_');
    File('${root.path}/movie.mp4').writeAsBytesSync(List<int>.filled(20000, 1));
    File('${root.path}/setup.dmg').writeAsBytesSync(const [1, 2, 3, 4]);
    final modules = Directory('${root.path}/node_modules')..createSync();
    File('${modules.path}/lib.js').writeAsStringSync('module');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    final controller = ScanController();
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(1280, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildUnfoTheme(),
        home: HomePage(controller: controller),
      ),
    );
    await tester.runAsync(() => controller.scan(root.path));
    await tester.pump();

    expect(controller.side, SideView.largest);
    expect(find.text('Biggest files in this scan'), findsOneWidget);
    expect(find.text('movie.mp4'), findsOneWidget);
    expect(
      find.text(
        'An installer. If the app is already installed, this file is only the installer.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Project packages. They can be downloaded again.'),
      findsOneWidget,
    );

    await tester.tap(find.text('movie.mp4'));
    await tester.pump();
    expect(controller.selected?.name, 'movie.mp4');
    expect(controller.side, SideView.largest);

    await tester.tap(find.text('This folder'));
    await tester.pump();
    final modulesNode = controller.root!.children.firstWhere(
      (node) => node.name == 'node_modules',
    );
    controller.select(modulesNode);
    await tester.pump();
    expect(
      find.text('Project packages. They can be downloaded again.'),
      findsOneWidget,
    );
  });

  testWidgets('a whole disk shows the space the map cannot see', (
    tester,
  ) async {
    final controller = ScanController();
    addTearDown(controller.dispose);
    final root = FileNode(
      name: 'Startup disk',
      path: '/',
      isDirectory: true,
      size: 142000000000,
      fileCount: 10,
      skipCount: 4,
      kind: FileKind.folder,
      dominantKind: FileKind.folder,
      children: [],
    );
    controller.root = root;
    controller.current = root;
    controller.stack = [root];
    controller.skippedSeen = 4;
    controller.volume = const VolumeSpace(
      totalBytes: 500000000000,
      availableBytes: 320000000000,
    );
    tester.view.physicalSize = const Size(1280, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildUnfoTheme(),
        home: HomePage(controller: controller),
      ),
    );
    await tester.pump();

    expect(
      find.textContaining('is on the disk and not in this map'),
      findsOneWidget,
    );
    expect(find.textContaining('could not be read'), findsWidgets);
    expect(find.textContaining('on disk'), findsOneWidget);
    expect(tester.takeException(), isNull);

    controller.scanning = true;
    controller.notifyListeners();
    await tester.pump();
    expect(find.textContaining('on disk'), findsNothing);
    expect(find.textContaining('free'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
