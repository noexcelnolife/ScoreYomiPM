library;

import 'ocr_engine.dart';

/// WHY: Web（dart:js_interop）では ML Kit / 端末カメラなどのネイティブ OCR
/// エンジンが利用できない。Web では非対応エンジンを用意し、呼び出し側は
/// `on OcrEngineException catch (_)` で未確認保存へフォールバックする。
///
/// UnimplementedError を投げない理由：OcrEngineContract は失敗時に
/// OcrEngineException を投げることと規定しており、呼び出し側の
/// catch 節と整合させるため。
class UnsupportedOcrEngine implements OcrEngine {
  @override
  Future<OcrPageResult> recognize(Uint8List encodedImageBytes) async {
    throw OcrEngineException('OCR engine is not supported on web.');
  }

  @override
  Future<List<OcrLineResult>> recognizeRegion(
    Uint8List encodedImageBytes,
    Rect region, {
    required OcrScript script,
    double pixelScale = 1.0,
    bool contrastRetry = false,
  }) async {
    throw OcrEngineException('OCR engine is not supported on web.');
  }

  @override
  void dispose() {}
}

/// WHY: Web では ML Kit を使えないため、常に非対応エンジンを返す。
/// 呼び出し側は `on OcrEngineException` でフォールバック処理を行う。
OcrEngine createOcrEngine() => UnsupportedOcrEngine();
