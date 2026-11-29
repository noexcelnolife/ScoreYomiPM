import 'dart:math' as math;
import 'dart:ui' as ui;

/// クロップ（拡大描画）後の画素数上限。RGBA 4 バイト/px で約 16 MB。
///
/// 12 MP の写真（4032×3024）を pixelScale 3.0 で切り出すと
/// 12096×9072 = 約 1.1 億 px（RGBA で約 440 MB）になり、Web では
/// タブごと OOM kill される（OCR-MEM の実測）。
const int kMaxCropPixels = 4 * 1024 * 1024;

/// クロップに実際に使う拡大率を返す。
///
/// 出力画素数 `w * h * pixelScale^2` が [maxPixels] を超えるときだけ
/// `sqrt(maxPixels / (w * h))` まで下げる。超えなければ [pixelScale] を
/// そのまま返す（等倍指定も 3.0 指定も無加工で通る）。
///
/// WHY 長辺上限ではなく画素数上限か: [pixelScale] は小さい白文字の絶対高さを
/// 稼ぐための仕組み（判定数値などは等倍だと検出下限を下回る）。長辺で縛ると
/// 横長の小領域でも拡大率が落ちる。画素数で縛れば「小領域は 3.0 のまま・
/// 巨大領域だけ抑制」が両立する。
///
/// WHY 下限 1.0 でクランプするか: 等倍未満への縮小は、認識に必要な解像度を
/// こちらから捨てることになる。画素数上限を超える巨大領域でも、等倍までは
/// 必ず残す（その代わりメモリは領域サイズに比例して増えるが、上限の
/// 1.1 億 px を 1200 万 px 級へ落とすだけで実害は消える）。
double resolveCropScale(
  ui.Size sourceSize,
  double pixelScale, {
  int maxPixels = kMaxCropPixels,
}) {
  if (pixelScale <= 0 || maxPixels <= 0) {
    return pixelScale;
  }
  final double sourcePixels = sourceSize.width * sourceSize.height;
  if (sourcePixels <= 0) {
    return pixelScale;
  }
  final double outputPixels = sourcePixels * pixelScale * pixelScale;
  if (outputPixels <= maxPixels) {
    return pixelScale;
  }
  final double clamped = math.sqrt(maxPixels / sourcePixels);
  return clamped < 1.0 ? 1.0 : clamped;
}
