// ホーム最下部のアプリ情報フッター（タスク 01a22223）。
//
// WHY(別ファイルか): home_screen.dart は 1153 行あり、表示専用の 3 行を足すために
// これ以上肥大させない。song_db_section.dart と同じく、画面から切り出した
// StatelessWidget にする。
//
// WHY(URL を SelectableText にしないか): SelectableText は自前の
// TapGestureRecognizer を持ち、ジェスチャアリーナで親の InkWell.onTap に勝つ。
// 包んでもタップ起動が発火しないため、Text を InkWell で包む構造にして回避する。
// その代わり URL 全文のコピーを長押しに割り当てる。コピーしたいのは URL 全体で
// あり部分選択は実用上不要なので、選択可能を捨ててタップ起動を取る。
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_info.dart';

/// アプリ名・バージョン・リポジトリ URL を最下部に小さく出すフッター。
class AppFooter extends StatelessWidget {
  const AppFooter({super.key, this.launcher});

  /// URL を開く関数。既定は [launchUrl]（外部アプリ）。
  ///
  /// WHY(注入可能にするか): ウィジェットテストで実際の外部アプリ起動を起こさず、
  /// 呼ばれた回数と引数を検証するため。既存の imagePickerFactory と同じ流儀。
  final Future<bool> Function(Uri uri)? launcher;

  /// URL を外部アプリで開き、失敗したときだけ利用者へ知らせる。
  static void _notifyOpenFailure(BuildContext context) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('リンクを開けませんでした')));
  }

  static void _notifyCopied(BuildContext context) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('URL をコピーしました')));
  }

  /// 既定の起動関数。ブラウザを外部アプリとして開く。
  static Future<bool> _launchExternally(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Padding(
      key: const ValueKey<String>('app-footer'),
      padding: const EdgeInsets.only(top: 24, bottom: 16, left: 16, right: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          SelectableText(
            kAppName,
            key: const ValueKey<String>('app-footer-name'),
            style: style,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          SelectableText(
            'バージョン $kAppVersion',
            key: const ValueKey<String>('app-footer-version'),
            style: style,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          _buildRepositoryLink(context, theme, style),
        ],
      ),
    );
  }

  Widget _buildRepositoryLink(
    BuildContext context,
    ThemeData theme,
    TextStyle? style,
  ) {
    return InkWell(
      key: const ValueKey<String>('app-footer-repo-url'),
      onTap: () => _open(context),
      onLongPress: () => _copyUrl(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // WHY(Flexible): 320px 幅では 45 文字の URL が 1 行に収まらず、
            // 固定幅だと overflow になる。テキストだけを可変幅にして折り返す。
            Flexible(
              child: Text(
                kRepositoryUrl,
                style: style?.copyWith(
                  color: theme.colorScheme.primary,
                  decoration: TextDecoration.underline,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.open_in_new,
              size: 12,
              color: theme.colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final Future<bool> Function(Uri) open = launcher ?? _launchExternally;
    bool opened;
    try {
      opened = await open(Uri.parse(kRepositoryUrl));
    } on Object {
      // WHY(例外も握るか): PWA をオフラインで開いていると launchUrl が
      // PlatformException を投げる。false の戻り値だけを見ていると落ちる。
      opened = false;
    }
    if (opened || !context.mounted) {
      return;
    }
    _notifyOpenFailure(context);
  }

  /// URL 全文をクリップボードへコピーする（長押し）。
  Future<void> _copyUrl(BuildContext context) async {
    await Clipboard.setData(const ClipboardData(text: kRepositoryUrl));
    if (!context.mounted) {
      return;
    }
    _notifyCopied(context);
  }
}