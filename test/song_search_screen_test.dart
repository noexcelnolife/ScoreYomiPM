// SongSearchScreen（曲名の全件検索画面）のウィジェットテスト（01a211d6）。
//
// 検証観点:
// - クエリ空の案内・検索中インジケータ・0 件表示・件数行・一覧描画
// - 行タップで SongEntry を返して閉じる（Navigator.pop の戻り値）
// - 世代カウンタにより、古い検索応答が新しい結果を上書きしない

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:scoreyomipm/ocr/song_entry.dart';
import 'package:scoreyomipm/ocr/song_title_normalizer.dart';
import 'package:scoreyomipm/ui/difficulty_levels.dart';
import 'package:scoreyomipm/ui/song_search_screen.dart';

SongEntry _entry(
  String id,
  String title, {
  String? genre,
  String? artist,
  String? version,
  Map<String, int> levels = const <String, int>{},
}) {
  return SongEntry(
    id: id,
    title: title,
    normalizedKey: normalizeSongTitle(title),
    genre: genre,
    artist: artist,
    version: version,
    levels: levels,
  );
}

/// 1 回だけ成功する固定検索。呼び出し回数を数えられるようにしておく。
Future<List<SongEntry>> Function(String) _fixedSearch(List<SongEntry> results) {
  return (String query) async => results;
}

const ValueKey<String> _fieldKey = ValueKey<String>('song-search-field');
const ValueKey<String> _emptyKey = ValueKey<String>('song-search-empty');
const ValueKey<String> _countKey = ValueKey<String>('song-search-count');
const ValueKey<String> _listKey = ValueKey<String>('song-search-list');

void main() {
  testWidgets('初期描画ではクエリ空の案内を出す', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SongSearchScreen(search: _fixedSearch(const <SongEntry>[])),
      ),
    );

    expect(find.text('曲名を入力してください'), findsOneWidget);
    expect(find.text('漢字・かな・英字など、覚えている表記で検索できます'), findsOneWidget);
    expect(find.byKey(_listKey), findsNothing);
    expect(find.byKey(_emptyKey), findsNothing);
  });

  testWidgets('入力すると結果一覧と件数が出る', (WidgetTester tester) async {
    final List<SongEntry> results = <SongEntry>[
      _entry(
        'a',
        'テスト曲あ',
        genre: 'ポップス',
        artist: 'アーティストA',
        levels: const <String, int>{'EX': 42},
      ),
      _entry('i', 'テスト曲い'),
    ];
    await tester.pumpWidget(
      MaterialApp(home: SongSearchScreen(search: _fixedSearch(results))),
    );

    await tester.enterText(find.byKey(_fieldKey), 'テスト');
    await tester.pumpAndSettle();

    expect(find.byKey(_countKey), findsOneWidget);
    expect(find.text('2 件'), findsOneWidget);
    expect(find.byKey(_listKey), findsOneWidget);
    expect(find.text('テスト曲あ'), findsOneWidget);
    expect(find.text('テスト曲い'), findsOneWidget);
    // 副題は 2 行: 1 行目が genre/artist、2 行目がレベル（4 難易度すべて）。
    expect(find.text('ポップス・アーティストA'), findsOneWidget);
    expect(find.text('Lv.EX 42'), findsOneWidget);
  });

  testWidgets('副題の 2 行目に 4 難易度すべてを低→高の順で出す', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SongSearchScreen(
          search: _fixedSearch(<SongEntry>[
            _entry(
              'a',
              'テスト曲あ',
              genre: 'ポップス',
              artist: 'アーティストA',
              // 入力順をわざと崩し、表示順が実装側で決まることを確かめる。
              levels: const <String, int>{
                'EX': 31,
                'LIGHT': 6,
                'NORMAL': 21,
                'HYPER': 29,
              },
            ),
          ]),
        ),
      ),
    );

    await tester.enterText(find.byKey(_fieldKey), 'テスト');
    await tester.pumpAndSettle();

    expect(
      find.text('Lv.LIGHT 6・Lv.NORMAL 21・Lv.HYPER 29・Lv.EX 31'),
      findsOneWidget,
    );
  });

  testWidgets('存在する難易度だけを出す（欠けている EX は出さない）', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SongSearchScreen(
          search: _fixedSearch(<SongEntry>[
            _entry(
              'a',
              'テスト曲あ',
              levels: const <String, int>{'NORMAL': 21, 'HYPER': 29},
            ),
          ]),
        ),
      ),
    );

    await tester.enterText(find.byKey(_fieldKey), 'テスト');
    await tester.pumpAndSettle();

    expect(find.text('Lv.NORMAL 21・Lv.HYPER 29'), findsOneWidget);
    expect(find.textContaining('Lv.EX '), findsNothing);
    expect(find.textContaining('Lv.LIGHT '), findsNothing);
  });

  testWidgets('levels が空なら副題は genre/artist のみ', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SongSearchScreen(
          search: _fixedSearch(<SongEntry>[
            _entry('a', 'テスト曲あ', genre: 'ポップス', artist: 'アーティストA'),
          ]),
        ),
      ),
    );

    await tester.enterText(find.byKey(_fieldKey), 'テスト');
    await tester.pumpAndSettle();

    expect(find.text('ポップス・アーティストA'), findsOneWidget);
    expect(find.textContaining('Lv.'), findsNothing);
  });

  testWidgets('genre/artist/levels がすべて空でも落ちない', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SongSearchScreen(
          search: _fixedSearch(<SongEntry>[_entry('a', 'テスト曲あ')]),
        ),
      ),
    );

    await tester.enterText(find.byKey(_fieldKey), 'テスト');
    await tester.pumpAndSettle();

    expect(find.text('テスト曲あ'), findsOneWidget);
    // 副題が無い ListTile で isThreeLine を立てると assertion になるため、
    // ここが null でないことが「クラッシュしない」の確認になる。
    expect(tester.takeException(), isNull);
  });

  testWidgets('0 件なら該当なしの案内を出す', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SongSearchScreen(search: _fixedSearch(const <SongEntry>[])),
      ),
    );

    await tester.enterText(find.byKey(_fieldKey), 'ぬぬぬ');
    await tester.pumpAndSettle();

    expect(find.byKey(_emptyKey), findsOneWidget);
    expect(find.byKey(_listKey), findsNothing);
  });

  testWidgets('検索中はインジケータを出す', (WidgetTester tester) async {
    final Completer<List<SongEntry>> completer = Completer<List<SongEntry>>();
    await tester.pumpWidget(
      MaterialApp(
        home: SongSearchScreen(search: (String query) => completer.future),
      ),
    );

    await tester.enterText(find.byKey(_fieldKey), 'テスト');
    await tester.pump();

    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    completer.complete(const <SongEntry>[]);
    await tester.pumpAndSettle();

    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('行をタップすると SongEntry を返して閉じる', (WidgetTester tester) async {
    final SongEntry song = _entry('a', 'テスト曲あ');
    SongEntry? returned;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) {
            return TextButton(
              onPressed: () async {
                returned = await Navigator.of(context).push(
                  SongSearchScreen.route(
                    search: _fixedSearch(<SongEntry>[song]),
                  ),
                );
              },
              child: const Text('開く'),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(_fieldKey), 'テスト');
    await tester.pumpAndSettle();
    await tester.tap(find.text('テスト曲あ'));
    await tester.pumpAndSettle();

    expect(returned, isNotNull);
    expect(returned?.id, 'a');
    expect(find.byKey(_fieldKey), findsNothing);
  });

  testWidgets('選択中の曲には check アイコンを出す', (WidgetTester tester) async {
    final SongEntry song = _entry('a', 'テスト曲あ');
    await tester.pumpWidget(
      MaterialApp(
        home: SongSearchScreen(
          search: _fixedSearch(<SongEntry>[song]),
          initialSong: _entry('a', 'テスト曲あ'),
        ),
      ),
    );

    await tester.enterText(find.byKey(_fieldKey), 'テスト');
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('古い応答が後着しても新しい結果を上書きしない', (WidgetTester tester) async {
    final Map<String, Completer<List<SongEntry>>> pending =
        <String, Completer<List<SongEntry>>>{};
    Future<List<SongEntry>> search(String query) {
      final Completer<List<SongEntry>> completer = Completer<List<SongEntry>>();
      pending[query] = completer;
      return completer.future;
    }

    await tester.pumpWidget(
      MaterialApp(home: SongSearchScreen(search: search)),
    );

    await tester.enterText(find.byKey(_fieldKey), '旧');
    await tester.pump();
    await tester.enterText(find.byKey(_fieldKey), '新');
    await tester.pump();

    // 新しいクエリが先に返る。
    pending['新']!.complete(<SongEntry>[_entry('new', '新しい曲')]);
    await tester.pumpAndSettle();
    // その後に古いクエリが返る（世代カウンタで破棄されるべき）。
    pending['旧']!.complete(<SongEntry>[_entry('old', '古い曲')]);
    await tester.pumpAndSettle();

    expect(find.text('新しい曲'), findsOneWidget);
    expect(find.text('古い曲'), findsNothing);
  });

  // ---- 同名異曲（DUP-2・01a22277）--------------------------------------
  //
  // 曲名検索は正規化キーでの畳み込みを撤去したため、同名異曲は 2 行出る。
  // 曲名だけでは見分けられないので、結果内で同名が複数あるときだけ
  // 副題の先頭に version を添える（常時出すと 2,100 行の見た目が変わる）。

  testWidgets('同名異曲は 2 行出て、副題の version で見分けられる', (
    WidgetTester tester,
  ) async {
    final List<SongEntry> results = <SongEntry>[
      _entry(
        'popn-9',
        '男々道',
        version: "pop'nmusic9",
        levels: const <String, int>{'EX': 47},
      ),
      _entry(
        'popn-peace',
        '男々道',
        version: 'popnpeace',
        levels: const <String, int>{'EX': 45},
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(home: SongSearchScreen(search: _fixedSearch(results))),
    );

    await tester.enterText(find.byKey(_fieldKey), '男々道');
    await tester.pumpAndSettle();

    // WHY(ListTile 配下に限るか): 入力欄（TextField）にも同じ文字列が入るため、
    // 画面全体の find.text では 3 件当たる。行そのものを見る。
    final Finder rows = find.descendant(
      of: find.byType(ListTile),
      matching: find.text('男々道'),
    );
    expect(rows, findsNWidgets(2));
    expect(find.text("pop'nmusic9"), findsOneWidget);
    expect(find.text('popnpeace'), findsOneWidget);
    // レベルも行ごとに違う（畳むと片方のレベルが見えなくなる）。
    expect(find.text('Lv.EX 47'), findsOneWidget);
    expect(find.text('Lv.EX 45'), findsOneWidget);
  });

  testWidgets('同名が 1 件だけのときは version を出さない（従来の見た目）', (
    WidgetTester tester,
  ) async {
    final List<SongEntry> results = <SongEntry>[
      _entry(
        'a',
        'テスト曲あ',
        genre: 'ポップス',
        artist: 'アーティストA',
        version: "pop'nmusic9",
        levels: const <String, int>{'EX': 42},
      ),
      _entry(
        'i',
        'テスト曲い',
        genre: 'ロック',
        artist: 'アーティストB',
        version: 'popnpeace',
        levels: const <String, int>{'EX': 41},
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(home: SongSearchScreen(search: _fixedSearch(results))),
    );

    await tester.enterText(find.byKey(_fieldKey), 'テスト');
    await tester.pumpAndSettle();

    expect(find.text('ポップス・アーティストA'), findsOneWidget);
    expect(find.text('ロック・アーティストB'), findsOneWidget);
    expect(find.textContaining("pop'nmusic9"), findsNothing);
    expect(find.textContaining('popnpeace'), findsNothing);
  });

  testWidgets('同名異曲のハイライトは 1 行だけ（id で比較する）', (
    WidgetTester tester,
  ) async {
    // WHY(この検証が要るか): normalizedKey で比べていた頃は、同名異曲の 2 行が
    // 同時にハイライトされた。リンク済みなのは 1 曲なので、片方だけであること。
    final SongEntry linked = _entry(
      'popn-9',
      '男々道',
      version: "pop'nmusic9",
      levels: const <String, int>{'EX': 47},
    );
    final List<SongEntry> results = <SongEntry>[
      linked,
      _entry('popn-peace', '男々道', version: 'popnpeace'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: SongSearchScreen(
          search: _fixedSearch(results),
          initialSong: linked,
        ),
      ),
    );

    await tester.enterText(find.byKey(_fieldKey), '男々道');
    await tester.pumpAndSettle();

    // 入力欄にも同じ文字列が入るので、行だけを数える（上のテストと同じ理由）。
    expect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.text('男々道'),
      ),
      findsNWidgets(2),
    );
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  group('formatLevels', () {
    test('表示順（LIGHT→NORMAL→HYPER→EX）に並べ、未知キーは無視する', () {
      // UPPER は現行の DB・enum に存在しないキー。順序が未定義なので出さない。
      expect(
        formatLevels(<String, int>{'EX': 31, 'UPPER': 50, 'LIGHT': 6}),
        'Lv.LIGHT 6・Lv.EX 31',
      );
    });

    test('該当する難易度が無ければ null', () {
      expect(formatLevels(const <String, int>{}), isNull);
      expect(formatLevels(const <String, int>{'UPPER': 50}), isNull);
    });
  });
}
