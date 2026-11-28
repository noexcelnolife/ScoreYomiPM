// ホーム最下部のフッター（タスク 01a22223）のテスト。
//
// 検証対象:
// (1) 3 要素（アプリ名・バージョン・リポジトリ URL）が定数どおり出る
// (2) アプリ名とバージョンは SelectableText（コピー可能）、URL は InkWell
// (3) URL タップで launcher が kRepositoryUrl の Uri で 1 回だけ呼ばれる
// (4) launcher が false を返す／例外を投げる、のどちらでも落ちず SnackBar が出る
// (5) 長押しで Clipboard.setData が URL 全文を受ける
// (6) 320px 幅でも overflow しない
// (7) ホームの最下部にある（スクロール後の dy が他セクションより大きい）
//
// WHY(URL を SelectableText にしないことを型で確かめるか): SelectableText は
// 自前の TapGestureRecognizer を持ち、ジェスチャアリーナで親の InkWell.onTap に
// 勝つ。実装が誤って SelectableText に戻るとタップ起動が黙って死ぬため、
// 「URL の行に SelectableText が無い」ことを構造として固定する。
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:scoreyomipm/app_info.dart';
import 'package:scoreyomipm/models/ocr_models.dart';
import 'package:scoreyomipm/platform/web_capabilities.dart';
import 'package:scoreyomipm/songdb/song_database_service.dart';
import 'package:scoreyomipm/ui/app_footer.dart';
import 'package:scoreyomipm/ui/home_screen.dart';

import 'fake_ocr_engine.dart';
import 'fake_play_record_repository.dart';
import 'root_bundle_warmup.dart';

class _FakeSongDatabaseService extends SongDatabaseService {
  @override
  Future<String> loadDistributionUrl() async => '';

  @override
  Future<void> saveDistributionUrl(String url) async {}

  @override
  Future<SongDbUpdateResult> updateFromConfiguredUrl() async =>
      const SongDbUpdateResult(status: SongDbUpdateStatus.skippedNoUrl);

  @override
  Future<SongDbUpdateResult> updateFromUrl(String url) async =>
      const SongDbUpdateResult(status: SongDbUpdateStatus.skippedNoUrl);

  @override
  Future<SongImportResult> importAdditionalJson(
    Uint8List bytes, {
    required String fileName,
    int? declaredLength,
  }) async => const SongImportResult(success: false);

  @override
  Future<SongDatabaseStatus> loadStatus() async => const SongDatabaseStatus(
    distributionUrl: '',
    main: SongDbSourceStatus(exists: false),
    additional: SongDbSourceStatus(exists: false),
  );
}

/// フッター単体を Scaffold に載せる（SnackBar に ScaffoldMessenger が要る）。
Future<void> _pumpFooter(
  WidgetTester tester, {
  Future<bool> Function(Uri uri)? launcher,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: AppFooter(launcher: launcher),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// ホーム画面ごと組み立てる（(7) 最下部の担保用）。
Future<void> _pumpHome(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(
        capabilities: const WebCapabilities(),
        ocrEngine: FakeOcrEngine(
          onRecognize: (_) async => const OcrPageResult.empty(),
        ),
        songDatabaseService: _FakeSongDatabaseService(),
        playRecordRepository: FakePlayRecordRepository(),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(warmRootBundleAssets);

  testWidgets('アプリ名・バージョン・URL が定数どおり表示される', (WidgetTester tester) async {
    await _pumpFooter(tester);

    expect(
      tester.widget<SelectableText>(
        find.byKey(const ValueKey<String>('app-footer-name')),
      ).data,
      kAppName,
    );
    expect(
      tester.widget<SelectableText>(
        find.byKey(const ValueKey<String>('app-footer-version')),
      ).data,
      'バージョン $kAppVersion',
    );
    expect(find.text(kRepositoryUrl), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('app-footer-repo-url')),
      findsOneWidget,
    );
  });

  testWidgets('アプリ名とバージョンだけが SelectableText（URL は違う）', (
    WidgetTester tester,
  ) async {
    await _pumpFooter(tester);

    expect(find.byType(SelectableText), findsNWidgets(2));
    // WHY: URL 行に SelectableText を戻すとタップ起動が死ぬ（冒頭のコメント）。
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('app-footer-repo-url')),
        matching: find.byType(SelectableText),
      ),
      findsNothing,
    );
    expect(
      tester.widget<Widget>(
        find.byKey(const ValueKey<String>('app-footer-repo-url')),
      ),
      isA<InkWell>(),
    );
  });

  testWidgets('URL タップで launcher が URL の Uri で 1 回呼ばれる', (WidgetTester tester) async {
    final List<Uri> calls = <Uri>[];
    await _pumpFooter(
      tester,
      launcher: (Uri uri) async {
        calls.add(uri);
        return true;
      },
    );

    await tester.tap(find.byKey(const ValueKey<String>('app-footer-repo-url')));
    await tester.pumpAndSettle();

    expect(calls, <Uri>[Uri.parse(kRepositoryUrl)]);
    expect(find.text('リンクを開けませんでした'), findsNothing);
  });

  testWidgets('launcher が false を返すと SnackBar が出る', (WidgetTester tester) async {
    await _pumpFooter(tester, launcher: (Uri uri) async => false);

    await tester.tap(find.byKey(const ValueKey<String>('app-footer-repo-url')));
    await tester.pumpAndSettle();

    expect(find.text('リンクを開けませんでした'), findsOneWidget);
  });

  testWidgets('launcher が例外を投げても落ちず SnackBar が出る', (WidgetTester tester) async {
    // WHY(PlatformException でなく StateError か): 実装は `on Object` で
    // あらゆる例外を握る。特定型だけを握る実装に退行していないことを、
    // プラグイン由来でない例外で確かめる。
    await _pumpFooter(
      tester,
      launcher: (Uri uri) async => throw StateError('offline'),
    );

    await tester.tap(find.byKey(const ValueKey<String>('app-footer-repo-url')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('リンクを開けませんでした'), findsOneWidget);
  });

  testWidgets('長押しで URL 全文がクリップボードへ入る', (WidgetTester tester) async {
    final List<MethodCall> platformCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        platformCalls.add(call);
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await _pumpFooter(tester);
    await tester.longPress(
      find.byKey(const ValueKey<String>('app-footer-repo-url')),
    );
    await tester.pumpAndSettle();

    final MethodCall copyCall = platformCalls.firstWhere(
      (MethodCall call) => call.method == 'Clipboard.setData',
    );
    expect((copyCall.arguments as Map<Object?, Object?>)['text'], kRepositoryUrl);
    expect(find.text('URL をコピーしました'), findsOneWidget);
  });

  testWidgets('320px 幅でも overflow しない', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await _pumpFooter(tester);

    expect(tester.takeException(), isNull);
    expect(find.text(kRepositoryUrl), findsOneWidget);
  });

  testWidgets('ホームの最下部にあり、スクロールで到達できる', (WidgetTester tester) async {
    await _pumpHome(tester);

    final Finder footer = find.byKey(const ValueKey<String>('app-footer'));
    final Finder backupSection = find.byKey(
      const ValueKey<String>('home-backup-section'),
    );
    expect(backupSection, findsOneWidget);

    await tester.scrollUntilVisible(
      footer,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    // 端まで送りきって、最下部に置かれていることを見る。
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
    await tester.pumpAndSettle();

    final double footerTop = tester.getTopLeft(footer).dy;
    // WHY(バックアップ節と比べるか): ホームの実セクションのうち最下部のもの。
    // その下に居ることを見れば「末尾に置いた」ことが実測で示せる。
    expect(footerTop, greaterThan(tester.getTopLeft(backupSection).dy));
    // 到達できること（画面内に収まっている）。
    expect(
      tester.getBottomLeft(footer).dy,
      lessThanOrEqualTo(tester.getSize(find.byType(Scaffold)).height + 1),
    );
  });
}