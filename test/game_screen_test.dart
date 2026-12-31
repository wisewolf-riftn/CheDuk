import 'dart:io';
import 'dart:ui' as ui;

import 'package:cheduk/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> tap(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> setupGame(WidgetTester tester) async {
  await tap(tester, 'cell-F4');
  await tap(tester, 'confirm-embassy');
  expect(find.text('비공개 선택 완료'), findsOneWidget);
  await tap(tester, 'handoff-ready');
  await tap(tester, 'cell-D6');
  await tap(tester, 'confirm-embassy');
  await tap(tester, 'choose-first');
  for (final cell in ['C8', 'G4', 'D8', 'F3', 'E8', 'D1', 'E2']) {
    await tap(tester, 'cell-$cell');
  }
}

void main() {
  testWidgets('private setup, placement, moves, agreed draw and restart', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();
    expect(find.text('레드 대사관 선택'), findsOneWidget);
    await setupGame(tester);
    expect(find.text('레드의 차례'), findsOneWidget);
    await tap(tester, 'cell-G4');
    await tap(tester, 'cell-F5');
    expect(find.text('블루의 차례'), findsOneWidget);
    await tap(tester, 'cell-C8');
    await tap(tester, 'cell-C7');
    expect(find.text('레드의 차례'), findsOneWidget);
    await tester.ensureVisible(find.text('무승부 제안'));
    await tester.tap(find.text('무승부 제안'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('동의 · 무승부'));
    await tester.pumpAndSettle();
    expect(find.text('무승부'), findsOneWidget);
    await tester.tap(find.text('새 게임 시작'));
    await tester.pumpAndSettle();
    expect(find.text('레드 대사관 선택'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow phone layout and private handoff have no overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tap(tester, 'cell-F4');
    await tap(tester, 'confirm-embassy');
    expect(tester.takeException(), isNull);
    await tap(tester, 'handoff-ready');
    expect(find.text('블루 대사관 선택'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closer embassy may take the second move on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();
    await tap(tester, 'cell-F4');
    await tap(tester, 'confirm-embassy');
    await tap(tester, 'handoff-ready');
    await tap(tester, 'cell-D6');
    await tap(tester, 'confirm-embassy');
    expect(find.text('레드 선후공 선택'), findsOneWidget);
    expect(find.text('선후공 선택권'), findsOneWidget);
    expect(find.text('레드 대사관이 기준점에 더 가까워 선후공을 결정합니다.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, 'choose-second');
    expect(find.text('레드 첩자 배치'), findsOneWidget);
    for (final cell in ['G4', 'C8', 'F3', 'D8', 'D1', 'E8', 'E2']) {
      await tap(tester, 'cell-$cell');
    }
    expect(find.text('블루의 차례'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('embassy draft shows spies reduced to the free cells', (
    tester,
  ) async {
    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();
    await tap(tester, 'cell-F1');
    expect(find.text('F1 선택 · 거리 3 · 영역 4칸 · 첩자 1개'), findsOneWidget);
  });

  testWidgets('equal distances are announced as a tie', (tester) async {
    await tester.pumpWidget(const MainApp());
    await tester.pumpAndSettle();
    await tap(tester, 'cell-F4');
    await tap(tester, 'confirm-embassy');
    await tap(tester, 'handoff-ready');
    await tap(tester, 'cell-D5');
    await tap(tester, 'confirm-embassy');
    expect(find.text('거리 동률'), findsOneWidget);
    expect(
      find.text('대사관의 거리가 같습니다. 무작위로 선택권을 얻은 진영이 선후공을 결정합니다.'),
      findsOneWidget,
    );
  });

  testWidgets('render a playable board for visual QA', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // Use a real Korean font for local screenshots when available. Tests remain portable.
    final fontFile = File('C:/Windows/Fonts/malgun.ttf');
    if (Platform.isWindows && fontFile.existsSync()) {
      final font = FontLoader('Malgun Gothic')
        ..addFont(
          Future.value(ByteData.sublistView(fontFile.readAsBytesSync())),
        );
      await tester.runAsync(font.load);
    }
    await tester.runAsync(() async {
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    });
    const key = ValueKey('qa-board');
    await tester.pumpWidget(const RepaintBoundary(key: key, child: MainApp()));
    await tester.pumpAndSettle();
    await setupGame(tester);
    await tap(tester, 'cell-G4');
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/qa/cheduk-playing.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
    expect(tester.takeException(), isNull);
  });
}
