import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:scoreyomipm/ocr/crop_scale.dart';

void main() {
  group('resolveCropScale', () {
    test('上限内なら入力の倍率をそのまま返す', () {
      expect(resolveCropScale(const ui.Size(100, 50), 3.0), 3.0);
      expect(resolveCropScale(const ui.Size(100, 50), 1.0), 1.0);
    });

    test('出力画素数がちょうど上限なら倍率を下げない', () {
      // 1024 * 1024 * 2.0^2 = 4,194,304 == kMaxCropPixels（境界値）
      expect(kMaxCropPixels, 4 * 1024 * 1024);
      expect(resolveCropScale(const ui.Size(1024, 1024), 2.0), 2.0);
    });

    test('上限を 1 px でも超えたら sqrt(maxPixels/(w*h)) まで下げる', () {
      const int maxPixels = 4 * 1024 * 1024 - 1;
      final double scale = resolveCropScale(
        const ui.Size(1024, 1024),
        2.0,
        maxPixels: maxPixels,
      );
      expect(scale, lessThan(2.0));
      expect(
        scale,
        closeTo(math.sqrt(maxPixels / (1024 * 1024)), 1e-12),
        reason: '上限+1px の境界では sqrt の式どおりに下がる',
      );
    });

    test('巨大領域では sqrt(maxPixels/(w*h)) まで下がる', () {
      // 1000 * 500 = 500,000 px。3.0 倍だと 4,500,000 px で上限を超える。
      final double scale = resolveCropScale(const ui.Size(1000, 500), 3.0);
      expect(scale, lessThan(3.0));
      expect(scale, closeTo(math.sqrt(kMaxCropPixels / (1000 * 500)), 1e-12));
    });

    test('等倍未満には下げない', () {
      // 4032 * 3024 = 12,192,768 px。sqrt(4194304/12192768) は約 0.586 だが
      // 等倍でクランプする。
      final double scale = resolveCropScale(const ui.Size(4032, 3024), 3.0);
      expect(scale, 1.0);
    });

    test('不正な入力は入力をそのまま返す', () {
      // 面積 0（空領域）や非正の倍率は、ここで握りつぶさず呼び出し側の
      // 既存の ArgumentError に委ねる。
      expect(resolveCropScale(const ui.Size(0, 0), 3.0), 3.0);
      expect(resolveCropScale(const ui.Size(10, 10), 0), 0);
      expect(resolveCropScale(const ui.Size(10, 10), -2), -2);
    });
  });
}
