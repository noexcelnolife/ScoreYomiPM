// 実データ（db/popn_hc_main_v1.json）に対する同名異曲の曲名検索（DUP-2・01a22277）。
//
// WHY(実 DB で見るか): 同名異曲 14 群は実データにしか現れない。フェイクの辞書では
// 「畳まない」ことしか示せず、実際に 2 行返るかは分からない。ここでは検索の入口
// （LiveSongTitleSearch.searchWide）から実際に 2 行出ることを確かめる。
//
// db/ は第三者コンテンツのため git 追跡外（.gitignore の /db/）。未生成の環境では
// 失敗ではなく skip にする（merged_song_repository_real_db_test.dart と同じ扱い）。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:scoreyomipm/ocr/in_memory_song_repository.dart';
import 'package:scoreyomipm/ocr/song_entry.dart';
import 'package:scoreyomipm/ocr/song_json_parser.dart';
import 'package:scoreyomipm/ocr/song_title_normalizer.dart';
import 'package:scoreyomipm/ui/song_title_live_search.dart';

void main() {
  final File file = File('db/popn_hc_main_v1.json');

  if (!file.existsSync()) {
    test(
      '実データの同名異曲検索',
      () {},
      skip:
          'db/popn_hc_main_v1.json 未生成。'
          '`dart run tool/generate_songdb.dart` で生成すると検証される',
    );
    return;
  }

  final List<SongEntry> entries = parseSongsJson(file.readAsStringSync());
  // WHY(InMemorySongRepository を直接渡すか): LiveSongTitleSearch は
  // ReloadableSongRepository を渡されると reload() を呼ぶ。BlobStore のローダーを
  // 持たない MergedSongRepository を渡すと、その reload() で行が空になる。
  // メモリ上の辞書をそのまま渡せば reload() の対象外で、2,100 行がそのまま使える。
  final LiveSongTitleSearch search = LiveSongTitleSearch(
    mainSongRepository: InMemorySongRepository(
      entries: entries,
      sourceName: 'downloadedMain',
    ),
  );

  /// 同じ正規化キーを持つ行だけを取り出して id 順に並べる。
  List<SongEntry> sameTitleRows(String title, List<SongEntry> results) {
    final String key = normalizeSongTitle(title);
    final List<SongEntry> rows = results
        .where((SongEntry song) => song.normalizedKey == key)
        .toList();
    rows.sort((SongEntry a, SongEntry b) => a.id.compareTo(b.id));
    return rows;
  }

  /// 代表 3 群で「2 行返り、version で見分けられる」ことを確かめる。
  Future<void> verifyGroup(String title) async {
    final List<SongEntry> results = await search.searchWide(title);
    final List<SongEntry> rows = sameTitleRows(title, results);

    // 畳んでいた頃はここが 1 行だった（DUP-2 の症状そのもの）。
    expect(rows, hasLength(2), reason: '$title は同名異曲 2 行のはず');
    expect(rows[0].id, isNot(rows[1].id));
    // 見分けの手掛かり: version とレベルが違う。
    expect(
      <String?>{rows[0].version, rows[1].version},
      hasLength(2),
      reason: '$title は version が異なるはず',
    );
    expect(
      rows[0].levels['EX'],
      isNot(rows[1].levels['EX']),
      reason: '$title は EX レベルが異なるはず',
    );
  }

  test('男々道は 2 行返り、version で見分けられる', () async {
    await verifyGroup('男々道');
  });

  test('Denpasar は 2 行返り、version で見分けられる', () async {
    await verifyGroup('Denpasar');
  });

  test('Homesick Pt.2&3 は 2 行返り、version で見分けられる', () async {
    await verifyGroup('Homesick Pt.2&3');
  });

  test('14 群すべてで 2 行返る（畳み込みの再発検出）', () async {
    final Map<String, List<SongEntry>> groups = <String, List<SongEntry>>{};
    for (final SongEntry song in entries) {
      groups.putIfAbsent(song.normalizedKey, () => <SongEntry>[]).add(song);
    }
    final List<String> duplicatedTitles = groups.values
        .where((List<SongEntry> rows) => rows.length > 1)
        .map((List<SongEntry> rows) => rows.first.title)
        .toList();
    expect(duplicatedTitles, hasLength(14));

    for (final String title in duplicatedTitles) {
      final List<SongEntry> results = await search.searchWide(title);
      expect(
        sameTitleRows(title, results),
        hasLength(groups[normalizeSongTitle(title)]!.length),
        reason: '$title の行が検索結果から消えている',
      );
    }
  });
}