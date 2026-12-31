import 'package:flutter/services.dart';

class SharedIncomingPayload {
  final String type; // "image" | "text"
  final String? path;
  final String? text;

  const SharedIncomingPayload({required this.type, this.path, this.text});

  static SharedIncomingPayload? fromRaw(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final t = map['type']?.toString();
    if (t == null) return null;
    return SharedIncomingPayload(
      type: t,
      path: map['path']?.toString(),
      text: map['text']?.toString(),
    );
  }
}

/// Safe wrapper over Android's ACTION_SEND MethodChannel (no-ops cleanly on desktop/tests).
class ShareIntentService {
  static const MethodChannel _channel =
      MethodChannel('com.studyecho/share_intent');

  void listen(void Function(SharedIncomingPayload payload) onPayload) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedPayload') {
        final parsed = SharedIncomingPayload.fromRaw(call.arguments);
        if (parsed != null) onPayload(parsed);
      }
    });
  }

  Future<SharedIncomingPayload?> fetchInitial() async {
    try {
      final raw = await _channel.invokeMethod('getInitialSharedPayload');
      return SharedIncomingPayload.fromRaw(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
