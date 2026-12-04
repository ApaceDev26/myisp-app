import 'package:url_launcher/url_launcher.dart';

/// Only approved public contact/checkout links cross the native app boundary.
Future<void> openExternal(Uri uri) async {
  if (!['https', 'tel', 'mailto', 'sip'].contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      (uri.scheme == 'https' && uri.host.isEmpty) ||
      (uri.scheme == 'sip' && uri.path.isEmpty)) {
    throw ArgumentError('Unsupported link');
  }
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    throw StateError('No application can open this link');
  }
}

Uri supportUri(String kind, String value) {
  switch (kind) {
    case 'Call Support':
      return Uri(scheme: 'tel', path: value);
    case 'Email':
      return Uri(scheme: 'mailto', path: value);
    case 'WhatsApp':
      return Uri.https('wa.me', '/${value.replaceAll(RegExp(r'[^0-9]'), '')}');
    default:
      return Uri.parse(value);
  }
}
