/// Pure push payload handling: parsing, sanitisation, routing and duplicate
/// suppression. No Firebase or network types live here so the rules are
/// unit-testable offline.
library;

/// Data-only keys the backend currently sends (`FcmDispatcher` in
/// `web/backend/src/providers.ts` sends `event_id`). Additional routable keys
/// are accepted only from this allowlist; unknown values fall back to the
/// notification inbox.
const pushRouteKeys = {'route', 'destination'};
const pushRouteAllowlist = {'notifications', 'billing', 'payments', 'support'};

class PushMessage {
  const PushMessage({
    required this.id,
    required this.title,
    required this.body,
    required this.destination,
    this.entityId,
    this.receivedAt,
  });

  /// Stable identity for duplicate suppression: the backend event id, the FCM
  /// message id, or a deterministic digest of the visible content.
  final String id;
  final String title;
  final String body;
  final String destination;
  final String? entityId;
  final DateTime? receivedAt;

  bool get isEmpty => title.isEmpty && body.isEmpty;
}

/// One bounded, insertion-ordered set. Push delivery is at-least-once, so the
/// same event can arrive both as a foreground message and as a tap.
class PushDeduplicator {
  PushDeduplicator({this.capacity = 100});
  final int capacity;
  final Set<String> _seen = <String>{};

  /// Returns true the first time [key] is seen; false for a duplicate.
  bool first(String key) {
    if (key.isEmpty) return true;
    if (_seen.contains(key)) return false;
    _seen.add(key);
    while (_seen.length > capacity) {
      _seen.remove(_seen.first);
    }
    return true;
  }
}

class PushPayloadParser {
  const PushPayloadParser();

  static const _maxTitle = 120;
  static const _maxBody = 500;
  static const _maxId = 200;

  /// Builds a [PushMessage] from FCM notification/data maps.
  ///
  /// Control characters are stripped, lengths capped and no token, session or
  /// raw payload is retained. Malformed payloads produce an empty message that
  /// callers must ignore rather than display.
  PushMessage parse({
    String? messageId,
    Map<String, dynamic>? notification,
    Map<String, dynamic>? data,
  }) {
    final dataMap = data ?? const <String, dynamic>{};
    final notificationMap = notification ?? const <String, dynamic>{};
    final title = _clean(
      notificationMap['title'] ?? dataMap['title'],
      _maxTitle,
    );
    final body = _clean(notificationMap['body'] ?? dataMap['body'], _maxBody);
    final eventId = _clean(
      dataMap['event_id'] ?? dataMap['eventId'] ?? messageId,
      _maxId,
    );
    final explicitRoute = _firstRoute(dataMap);
    final destination = pushRouteAllowlist.contains(explicitRoute)
        ? explicitRoute!
        : 'notifications';
    final entity = _clean(
      dataMap['entity_id'] ?? dataMap['entityId'] ?? dataMap['id'],
      _maxId,
    );
    return PushMessage(
      id: eventId.isNotEmpty
          ? eventId
          : _clean('$title|$body', _maxId).hashCode.toString(),
      title: title,
      body: body,
      destination: destination,
      entityId: entity.isEmpty ? null : entity,
    );
  }

  static String? _firstRoute(Map<String, dynamic> data) {
    for (final key in pushRouteKeys) {
      final value = _clean(data[key], 32).toLowerCase();
      if (value.isNotEmpty) return value;
    }
    return null;
  }

  static String _clean(Object? raw, int max) {
    final text =
        raw
            ?.toString()
            .replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim() ??
        '';
    if (text.isEmpty) return '';
    return text.length <= max ? text : text.substring(0, max);
  }
}
