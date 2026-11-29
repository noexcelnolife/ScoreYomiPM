import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

/// OCR に渡す画像の長辺上限（px）。
///
/// 12 MP の写真（4032×3024）をそのまま多重デコードすると、フルデコードだけで
/// RGBA 48 MB、クロップでさらに数百 MB を同時に確保する。Web ではタブごと
/// OOM kill されるため、取り込み時にここまで落とす（OCR-MEM の実測）。
/// 長辺 2048 なら RGBA で約 16 MB に収まる。
const int kOcrMaxImageSide = 2048;

/// 縮小後の JPEG 品質。
///
/// WHY 85 か: OCR は文字の輪郭が読めればよく、画質より容量を優先する。
/// 85 は目視で劣化が分からず、写真としても十分な水準（保存・バックアップの
/// 容量も同時に抑えたい）。
const int _kOcrJpegQuality = 85;

/// エンコード済み画像を、長辺が [maxSide] 以下になるように縮小して返す。
///
/// 長辺が [maxSide] 以下なら**無加工でそのまま返す**。上限内の画像まで
/// JPEG で再エンコードすると、往復のたびに画質が落ちるうえ CPU も無駄に使う
/// （デスクトップのスクリーンショット等はこの経路）。
///
/// デコードに失敗したら元のバイト列を返す。ここで例外を投げると、OCR 側の
/// 「画像を読み込めませんでした」より手前で失敗し、原因（壊れた画像か、
/// 縮小処理か）が分からなくなる。
///
/// WHY 縮小は dart:ui で行うか: デコードと縮小はネイティブ側の
/// `instantiateImageCodec`（targetWidth / targetHeight）が速く、
/// `package:image` で全面デコードして縮小するより中間メモリも少ない。
/// 一方 `ui.Image.toByteData` は PNG しか出せず、PNG は写真だと数 MB に
/// 膨らむ（保存・バックアップを圧迫する）。そこで「縮小は dart:ui・
/// エンコードは package:image の JPEG」に分担する。
Future<Uint8List> capForOcr(
  Uint8List encoded, {
  int maxSide = kOcrMaxImageSide,
}) async {
  if (encoded.isEmpty || maxSide <= 0) {
    return encoded;
  }
  try {
    final ui.ImmutableBuffer buffer =
        await ui.ImmutableBuffer.fromUint8List(encoded);
    try {
      // WHY ImageDescriptor を使うか: 寸法だけを知りたい。フルデコードせずに
      // ヘッダを読むので、上限内の画像に対して無駄なラスタ確保をしない。
      final ui.ImageDescriptor descriptor =
          await ui.ImageDescriptor.encoded(buffer);
      try {
        final int longSide = math.max(descriptor.width, descriptor.height);
        if (longSide <= maxSide) {
          return encoded;
        }
        final Uint8List? shrunk = await _downscaleToJpeg(
          descriptor,
          maxSide: maxSide,
          wider: descriptor.width >= descriptor.height,
        );
        return shrunk ?? encoded;
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  } on Object {
    return encoded;
  }
}

/// [descriptor] を [maxSide] に縮小し、JPEG にして返す。失敗したら null。
///
/// 長辺側の寸法だけを指定する。`instantiateCodec` は指定しなかった辺を
/// 縦横比を保って自動で決めるため、丸め誤差で比が崩れない。
///
/// WHY EXIF を気にしなくてよいか: `instantiateImageCodec` は EXIF の回転を
/// 適用済みの画素を書き出す（出力 JPEG は物理的に正立し、EXIF タグは落ちる）。
/// 回転が 90 度でも長辺と短辺が入れ替わるだけで「長辺 ≤ maxSide」は保たれる。
Future<Uint8List?> _downscaleToJpeg(
  ui.ImageDescriptor descriptor, {
  required int maxSide,
  required bool wider,
}) async {
  final ui.Codec codec = wider
      ? await descriptor.instantiateCodec(targetWidth: maxSide)
      : await descriptor.instantiateCodec(targetHeight: maxSide);
  final ui.Image scaled;
  try {
    final ui.FrameInfo frame = await codec.getNextFrame();
    // WHY: FrameInfo.image の所有権は受け取り側へ移る（Codec を dispose しても
    // Image の寿命には影響しない）。解放は下の finally が担う。
    scaled = frame.image;
  } finally {
    codec.dispose();
  }
  try {
    // WHY rawRgba か: package:image へ渡す中間形式として扱いやすい。
    // この形式は乗算済みアルファだが、ここへ来るのは写真（不透明）なので
    // 乗算は恒等であり、アルファは JPEG 化で捨てるため影響しない。
    final ByteData? raw =
        await scaled.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (raw == null) {
      return null;
    }
    final img.Image frame = img.Image.fromBytes(
      width: scaled.width,
      height: scaled.height,
      bytes: raw.buffer,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    return img.encodeJpg(frame, quality: _kOcrJpegQuality);
  } finally {
    scaled.dispose();
  }
}
