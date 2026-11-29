// アプリのバージョン表記（タスク 01a20c14）。
//
// WHY: バックアップ manifest に「どの版で作ったか」を記録したいが、そのためだけに
// package_info_plus を足すとプラットフォームチャネル依存が増える。リリース手順を
// 増やさない方針（リード裁定 2026-11-24）で定数を持つ。
//
// WHY(テストで突合): 定数は手動同期なのでリリース時に更新し忘れる。pubspec.yaml の
// version と一致することを test/app_info_test.dart が検証し、ずれたら落ちる。
// ずれても復元は壊れない（データ層はこの値を検証に使わない・表示専用）。
//
// WHY(kAppVersion): リードの呼称が kAppVersion だったため、この名前で公開する
// （バックアップ manifest の appVersion フィールドとは別物）。
const String kAppVersion = '1.0.5+6';

// アプリ名とリポジトリ URL（タスク 01a22223・ホーム最下部のフッター）。
//
// WHY(定数で持つか): ホーム最下部のフッター（アプリ名・バージョン・URL）は
// 画面とテストの両方が同じ文字列を参照する。直書きすると二重管理になり、
// 片方だけ直して食い違う。kAppVersion と同じく、表示専用の定数として持つ。
//
// WHY(kAppName を AppBar から流用しないか): AppBar の既存タイトルは
// home_screen.dart 側の表示文字列で、画面ごとに表記が変わりうる。フッターは
// 「アプリ名そのもの」を出す場なので、表示から切り離した定数を唯一の出所にする。
const String kAppName = 'スコアヨミPM';

/// 公開リポジトリの URL。フッターのリンク先。
const String kRepositoryUrl = 'https://github.com/noexcelnolife/ScoreYomiPM';
