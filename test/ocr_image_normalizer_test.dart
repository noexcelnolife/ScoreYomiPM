import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scoreyomipm/ocr/ocr_image_normalizer.dart';

/// 単色の PNG を作る。
///
/// WHY 単色か: 縮小・再エンコードの検証に画素の中身は要らない。単色は PNG の
/// 圧縮が最も効くため、3,000×1,000 でも合成とデコードが速い。
Uint8List _solidPng(int width, int height) {
  final img.Image image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(30, 60, 90));
  return img.encodePng(image);
}

void main() {
  // WHY: ui.instantiateImageCodec / ImageDescriptor を使うため、テスト用の
  // バインディングを先に立てる（エンジン側の画像デコーダを利用する）。
  TestWidgetsFlutterBinding.ensureInitialized();

  test('長辺が上限を超える画像は長辺 2048 に縮小される', () async {
    final Uint8List source = _solidPng(3000, 1000);

    final Uint8List capped = await capForOcr(source);
    final img.Image? decoded = img.decodeImage(capped);

    expect(decoded, isNotNull);
    expect(
      math.max(decoded!.width, decoded.height),
      kOcrMaxImageSide,
      reason: '長辺が kOcrMaxImageSide に落ちる',
    );
    expect(capped, isNot(same(source)), reason: '縮小したら別のバイト列になる');
  });

  test('縦横比が維持される', () async {
    final Uint8List source = _solidPng(3000, 1000);

    final img.Image decoded = img.decodeImage(await capForOcr(source))!;

    expect(decoded.width, kOcrMaxImageSide);
    // 1000 * 2048 / 3000 = 682.67。丸め方で 682/683 のどちらにもなり得る。
    expect(decoded.height, inInclusiveRange(682, 683));
    expect(decoded.width / decoded.height, closeTo(3.0, 0.01));
  });

  test('長辺が上限内なら無加工で素通しする（再エンコードしない）', () async {
    final Uint8List source = _solidPng(800, 600);

    final Uint8List capped = await capForOcr(source);

    expect(capped.length, source.length);
    for (int i = 0; i < source.length; i++) {
      expect(capped[i], source[i], reason: 'バイト $i が変わっている');
    }
  });

  test('デコードできないバイト列は元のまま返す', () async {
    final Uint8List broken = Uint8List.fromList(<int>[0x00, 0x01, 0x02, 0x03]);

    expect(await capForOcr(broken), same(broken));
  });

  test('空のバイト列はそのまま返す', () async {
    final Uint8List empty = Uint8List(0);

    expect(await capForOcr(empty), same(empty));
  });
}
