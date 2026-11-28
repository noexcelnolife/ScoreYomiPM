library;

import 'ocr_engine.dart';

/// WHY: Web（dart:js_interop）では dart:io の File / ML Kit が利用できないため、
/// プラットフォームごとに異なる OcrEngine 実装を条件付きインポートで切り替える。
///
/// io プラットフォーム → ocr_engine_io.dart（MlKitOcrEngine via createOcrEngine）
/// web プラットフォーム → ocr_engine_web.dart（UnsupportedOcrEngine via createOcrEngine）
///
/// `dart.library.js_interop` を使用する条件は、lib/ui/file_export_gateway.dart
/// と揃える（P4a との一貫性）。
export 'ocr_engine_io.dart' if (dart.library.js_interop) 'ocr_engine_web.dart';
