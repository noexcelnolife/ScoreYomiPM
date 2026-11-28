library;

import 'mlkit_engine.dart';

/// WHY: Web（dart:html / dart:js_interop）では dart:io の File が使えないため、
/// ML Kit（Android/iOS のみ利用可能）を IO 側だけで提供する。
///
/// createOcrEngine() は条件付きインポート（ocr_engine_factory.dart）から呼ばれ、
/// io プラットフォームでは MlKitOcrEngine を返す。
OcrEngine createOcrEngine() => MlKitOcrEngine();
