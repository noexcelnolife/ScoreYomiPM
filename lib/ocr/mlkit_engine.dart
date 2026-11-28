/// ML Kit Text Recognition v2 を使った [OcrEngine] 実装（spec.md §5.2, §7.1）。
///
/// フィールド別OCR戦略（spec.md §5.2）に対応できるよう、
/// 日本語（[MlKitScript.japanese]）と Latin（[MlKitScript.latin]）の
/// 2 スクリプトの recognizer を内部で扱える設計とする。
library;

import 'dart:typed_data';
import 'dart:ui'
    as ui
    show
        Canvas,
        Image,
        ImageByteFormat,
        Paint,
        PictureRecorder,
        Rect,
        Size,
        instantiateImageCodec;

// WHY: kDebugMode/debugPrint（フェーズ2-G の 3 区間コスト測定）のため。
// Uint8List は foundation 経由で再輸出される。
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../models/ocr_models.dart';
import 'contrast_preprocess.dart';
import 'ocr_engine.dart';

/// ML Kit で使用する認識スクリプトの指定。
///
/// - [japanese]: 日本語モデル → 曲名・ジャンル等の日本語フィールド（spec.md §5.2）
/// - [latin]: Latin モデル → スコア / 判定 / MAX COMBO / レベル等の数字フィールド（spec.md §5.2）
enum MlKitScript { japanese, latin }

/// [OcrEngine] の ML Kit 実装。
///
/// recognizer はスクリプトごとに遅延生成して再利用し、[dispose] で
/// 一括解放する（recognize のたびに生成/解放するとオーバーヘッドが大きい）。
class MlKitOcrEngine implements OcrEngine {
  /// [recognize] でスクリプトが指定されない場合に使うスクリプト。
  final MlKitScript defaultScript;

  final Map<MlKitScript, TextRecognizer> _recognizers = {};
  bool _disposed = false;

  MlKitOcrEngine({this.defaultScript = MlKitScript.japanese});

  /// [script] を明示して認識を実行する。
  ///
  /// フィールド別OCR戦略（spec.md §5.2）では、数字フィールドに Latin、
  /// 曲名に日本語を使い分けるため、パイプライン側（ST-4）から
  /// スクリプトを指定して呼び出されることを想定している。
  ///
  /// [encodedImageBytes] は PNG/JPEG エンコード済み画像バイト列。
  Future<OcrPageResult> recognizeWithScript(
    Uint8List encodedImageBytes,
    MlKitScript script,
  ) async {
    if (_disposed) {
      throw StateError('MlKitOcrEngine has already been disposed.');
    }

    final recognizer = _recognizerFor(script);
    try {
      final inputImage = await _buildInputImageFromBytes(encodedImageBytes);
      final recognized = await recognizer.processImage(inputImage);
      return _toPageResult(
        recognized,
        imageWidth: inputImage.metadata.size.width.toInt(),
        imageHeight: inputImage.metadata.size.height.toInt(),
      );
    } on Exception catch (e) {
      throw OcrEngineException(
        'ML Kit text recognition failed ($script): $e',
        cause: e,
      );
    }
  }

  @override
  Future<OcrPageResult> recognize(Uint8List encodedImageBytes) {
    return recognizeWithScript(encodedImageBytes, defaultScript);
  }

  @override
  Future<OcrPageResult> recognizeRegion(
    Uint8List encodedImageBytes,
    ui.Rect region, {
    required OcrScript script,
    double pixelScale = 1.0,
    bool contrastRetry = false,
  }) async {
    if (_disposed) {
      throw StateError('MlKitOcrEngine has already been disposed.');
    }
    if (encodedImageBytes.isEmpty) {
      throw OcrEngineException('Image bytes are empty');
    }

    final cropped = await _cropFromBytes(encodedImageBytes, region, pixelScale);
    try {
      final firstStopwatch = Stopwatch()..start();
      final first = await recognizeWithScript(
        cropped,
        _toMlKitScript(script),
      );
      firstStopwatch.stop();
      // WHY 発火条件: 二値化再試行は「0 要素」のときに限る（設計確認書
      // 18b2111 §2・リード承認）。常時前置きは成功経路のコストを増やす
      // だけでなく、r6 で前処理なし復帰済みの 23bjim/124356 等の成功入力を
      // 変える（構造的非回帰に反する）ため棄却した。
      if (!contrastRetry || first.elements.isNotEmpty) {
        return first;
      }
      // WHY: 縮退（単色等）で再試行不能な場合は 1 次結果をそのまま返す
      // （再試行は 1 次より悪くしない。結果のマージはしない＝置換のみ）。
      final retried = await _retryWithContrastBytes(
        cropped,
        script,
        first,
        firstStopwatch.elapsed,
      );
      return retried ?? first;
    } finally {
      cropped.dispose();
    }
  }

  /// 0 要素時の二値化前処理付き再 OCR（フェーズ2-G・18b2111 §3）。
  ///
  /// [croppedBytes]（PNG エンコード済み）を大津二値化して 2 回目の認識を
  /// 実行する。縮退（単色等）で [ContrastPreprocess.binarize] が null を
  /// 返した場合は再試行せず null を返し、呼び出し側が 1 次結果を返す。
  ///
  /// WHY: かつてこの直後にあった 3/4 次チェーン（4:3 パッド → 同パッド
  /// Japanese → 同パッド Latin・59670d7 設計 / ceefd5d 実装）は r8 計測
  /// （1891a04）で有効決定 0/4・コスト見積 2.74 倍・パッド後座標汚染と
  /// スプリアス照合の副作用が確認され、ST-5 改善ライン v1 打ち止め裁定
  /// （01a2036e）により剥離した。binarize 第 2 段は r7 検収裁定（着地維持・
  /// 結果ゼロ効果）どおり維持する。再開時は 59670d7 + 1891a04 + ceefd5d
  /// の履歴で復元可能。
  Future<OcrPageResult?> _retryWithContrastBytes(
    Uint8List croppedBytes,
    OcrScript script,
    OcrPageResult firstResult,
    Duration firstDuration,
  ) async {
    // WHY rawRgba: 二値化の入力は生 RGBA（1 ピクセル 4 バイト）。
    final source = await _decodeImageBytes(croppedBytes);
    try {
      final rawBytes = await source.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (rawBytes == null) {
        return null;
      }
      final rgba = rawBytes.buffer.asUint8List();
      final preprocessStopwatch = Stopwatch()..start();
      final binarized = ContrastPreprocess.binarize(
        rgba,
        source.width,
        source.height,
      );
      preprocessStopwatch.stop();
      if (binarized == null) {
        return null;
      }
      // WHY RGBA→BGRA 変換は 1 回だけ（ML Kit InputImage.fromBytes は
      // bgra8888 を想定）。toByteData(rawRgba) で得た RGBA を BGRA に並べ替える。
      final bgra = _rgbaToBgra(binarized, source.width, source.height);
      final retryStopwatch = Stopwatch()..start();
      final second = await recognizeWithScript(
        bgra,
        _toMlKitScript(script),
      );
      retryStopwatch.stop();
      // WHY: 3 区間（1次検出/前処理/2次検出）を 1 行で出す（18b2111 §6 の
      // コスト測定。kDebugMode ガードで release ではコストゼロ）。
      if (kDebugMode) {
        debugPrint(
          '[ocr] contrastRetry(first=${firstResult.elements.length} el): '
          'detect=${firstDuration.inMilliseconds}ms '
          'preprocess=${preprocessStopwatch.elapsed.inMilliseconds}ms '
          'retry=${retryStopwatch.elapsed.inMilliseconds}ms',
        );
      }
      return second;
    } finally {
      source.dispose();
    }
  }

  /// 生 RGBA バイト列を BGRA に並べ替える（1 ピクセル 4 バイト）。
  ///
  /// WHY: ML Kit の [InputImage.fromBytes] は [InputImageFormat.bgra8888] を
  /// 想定するため、[ui.Image.toByteData(rawRgba)] で得た RGBA 順を BGRA に
  /// 変換する。変換は 1 回だけ実施する（パフォーマンスのため）。
  static Uint8List _rgbaToBgra(Uint8List rgba, int width, int height) {
    final bgra = Uint8List(rgba.length);
    for (var i = 0; i < rgba.length; i += 4) {
      bgra[i] = rgba[i + 2];     // B ← R の位置 (BGRA の 0 バイト目 = R)
      bgra[i + 1] = rgba[i + 1]; // G
      bgra[i + 2] = rgba[i];     // R ← B の位置 (BGRA の 2 バイト目 = B)
      bgra[i + 3] = rgba[i + 3]; // A
    }
    return bgra;
  }

  /// [encodedImageBytes] をデコードし、[region] を [pixelScale] 倍に拡大して
  /// クロップした PNG エンコード済みバイト列を返す。
  ///
  /// WHY 拡大: 小さい白文字（判定数値）は ML Kit のテキスト検出の下限を
  /// 下回り、等倍クロップでは 1 要素も検出されないことがある（Wave 2
  /// 初回計測の知見）。拡大して文字の絶対高さを稼ぐ。
  ///
  /// WHY: ML Kit への入力は [InputImage.fromBytes]（raw バイト列 + メタデータ）
  /// 経由とする。クロップ後は toByteData(rawRgba) で生 RGBA を取得し、
  /// BGRA に変換して fromBytes へ渡す（一時ファイルを使わない）。
  Future<Uint8List> _cropFromBytes(
    Uint8List encodedImageBytes,
    ui.Rect region,
    double pixelScale,
  ) async {
    if (pixelScale <= 0) {
      throw ArgumentError.value(pixelScale, 'pixelScale', 'must be positive');
    }
    if (region.isEmpty || region.width <= 0 || region.height <= 0) {
      throw ArgumentError.value(
        region,
        'region',
        'must be a non-empty rectangle with positive size',
      );
    }
    final source = await _decodeImageBytes(encodedImageBytes);
    try {
      // WHY: ラベル bbox から算出した領域はマージン加算等で画像境界を
      // 数 px はみ出すことがある。余白を殺すよりはみ出し分を切り捨てる
      // 方が安全（toImage に負寸法を渡すと例外になるため clamp が必須）。
      final bounds = ui.Rect.fromLTWH(
        0,
        0,
        source.width.toDouble(),
        source.height.toDouble(),
      );
      final srcRect = region.intersect(bounds);
      if (srcRect.isEmpty) {
        throw ArgumentError.value(region, 'region', 'is outside the image');
      }
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        source,
        srcRect,
        ui.Rect.fromLTWH(
          0,
          0,
          srcRect.width * pixelScale,
          srcRect.height * pixelScale,
        ),
        ui.Paint(),
      );
      final picture = recorder.endRecording();
      final cropped = await picture.toImage(
        (srcRect.width * pixelScale).round(),
        (srcRect.height * pixelScale).round(),
      );
      picture.dispose();
      // WHY: toByteData(rawRgba) → BGRA 変換を 1 回だけ行い、InputImage.fromBytes
      // へ渡すためのバイト列を返す。
      final rawBytes = await cropped.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (rawBytes == null) {
        throw OcrEngineException('Failed to encode cropped image to bytes.');
      }
      final rgba = rawBytes.buffer.asUint8List();
      final bgra = _rgbaToBgra(rgba, cropped.width, cropped.height);
      cropped.dispose();
      return bgra;
    } finally {
      source.dispose();
    }
  }

  /// [encodedImageBytes] をフルデコードして [ui.Image] を返す。
  ///
  /// WHY: クロップの描画にはピクセルデータが必須のため
  /// [ui.ImageDescriptor] のヘッダ読み出しでは足りない（寸法取得と異なる）。
  Future<ui.Image> _decodeImageBytes(Uint8List encodedImageBytes) async {
    final codec = await ui.instantiateImageCodec(encodedImageBytes);
    try {
      final frame = await codec.getNextFrame();
      final image = frame.image;
      // WHY: FrameInfo.image の所有権は呼び出し側へ移る（Codec を dispose
      // しても Image の寿命には影響しないため、ここでは image を返し、
      // 解放は呼び出し側の finally に任せる）。
      return image;
    } finally {
      codec.dispose();
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    // WHY: close() は platform channel 経由の非同期解放。await せずに
    // ループ内で投げっぱなしにすると、呼び出し元（テストやパイプライン）
    // が dispose の完了を正しく把握できず、解放用 Future が未完了のまま
    // 破棄されてリソース解放の成否を検証できなくなる。そのため 1 件ずつ
    // 待ってからマップをクリアする。
    for (final recognizer in _recognizers.values) {
      try {
        await recognizer.close();
      } on Exception {
        // WHY: 解放失敗を握り潰す。dispose で例外を投げても呼び出し側に
        // 回復手段はなく、flutter test（プラグイン未初期化環境）では
        // close が常に失敗するため、ユニットテストの実行可能性のために
        // も無視する。未解放になってもリークは recognizer 数個どまりで
        // アプリ終了時に回収される。
      }
    }
    _recognizers.clear();
  }

  /// スクリプトに対応する recognizer を遅延生成して返す。
  TextRecognizer _recognizerFor(MlKitScript script) {
    return _recognizers.putIfAbsent(
      script,
      () => TextRecognizer(script: _toNativeScript(script)),
    );
  }

  static TextRecognitionScript _toNativeScript(MlKitScript script) {
    switch (script) {
      case MlKitScript.japanese:
        return TextRecognitionScript.japanese;
      case MlKitScript.latin:
        return TextRecognitionScript.latin;
    }
  }

  /// 抽象契約のスクリプト指定を ML Kit 実装のスクリプトへ変換する。
  ///
  /// WHY: [OcrScript] は engine 非依存の意図（数値列 / 曲名帯）。
  /// 実装型（[MlKitScript]）を抽象へ漏らさないための変換層（DIP）。
  static MlKitScript _toMlKitScript(OcrScript script) {
    switch (script) {
      case OcrScript.latin:
        return MlKitScript.latin;
      case OcrScript.japanese:
        return MlKitScript.japanese;
    }
  }

  /// ML Kit の結果構造（block → line → element）を共通モデルに変換する。
  ///
  /// 要素単位（≒単語）で [OcrElement] を生成する。element が空の line
  /// （日本語テキストで発生し得る）は line 全体を 1 要素として扱う。
  /// confidence は Android のみ提供されるため、取得できない場合は
  /// 親 line の値を、それも無ければ [OcrElement.confidenceUnknown] を使う。
  ///
  /// 画像寸法は engine がここで設定する（正規化座標変換の単一情報源。
  /// [OcrPageResult.imageWidth] の doc 参照）。
  static OcrPageResult _toPageResult(
    RecognizedText result, {
    required int imageWidth,
    required int imageHeight,
  }) {
    final elements = <OcrElement>[];
    for (final block in result.blocks) {
      for (final line in block.lines) {
        final lineConfidence = line.confidence;
        if (line.elements.isEmpty) {
          elements.add(
            OcrElement(
              text: line.text,
              boundingBox: line.boundingBox,
              confidence: lineConfidence ?? OcrElement.confidenceUnknown,
            ),
          );
          continue;
        }
        for (final element in line.elements) {
          elements.add(
            OcrElement(
              text: element.text,
              boundingBox: element.boundingBox,
              confidence:
                  element.confidence ??
                  lineConfidence ??
                  OcrElement.confidenceUnknown,
            ),
          );
        }
      }
    }
    return OcrPageResult(
      elements: elements,
      fullText: result.text,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
    );
  }

  /// [encodedImageBytes]（PNG/JPEG エンコード済み）から [InputImage] を構築する。
  ///
  /// WHY: Web（dart:html）では [InputImage.fromFilePath]（dart:io の File に
  /// 依存）が使えないため、デコード済みバイト列 + [InputImageMetadata] を
  /// 与える [InputImage.fromBytes] を使う。RGBA→BGRA 変換は 1 回だけ行う。
  Future<InputImage> _buildInputImageFromBytes(Uint8List encodedImageBytes) async {
    final image = await _decodeImageBytes(encodedImageBytes);
    try {
      final rawBytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rawBytes == null) {
        throw OcrEngineException('Failed to decode image bytes.');
      }
      final rgba = rawBytes.buffer.asUint8List();
      final bgra = _rgbaToBgra(rgba, image.width, image.height);
      final metadata = InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: InputImageRotation.rotation0deg,
        format: InputImageFormat.bgra8888,
        bytesPerRow: image.width * 4,
      );
      return InputImage.fromBytes(bytes: bgra, metadata: metadata);
    } finally {
      image.dispose();
    }
  }
}
