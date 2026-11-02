import '../../features/auth/auth_controller.dart';

/// Links into the app look like `connectme://app/chats/<id>`. They only ever
/// open a screen; they carry no secret and do nothing by themselves.
const deepLinkScheme = 'connectme';
const _host = 'app';

final _id = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

const _tabs = {'discover', 'hotel', 'groups', 'chats', 'profile', 'safety'};
const _profilePages = {'premium', 'coins'};

/// Where an outside link may take the person, or null when it is not one we
/// open. Only a short list of screens is reachable from outside, and an id must
/// look like one, so a link cannot reach anything else or smuggle in a path.
String? deepLinkTarget(Uri uri) {
  if (uri.scheme != deepLinkScheme || uri.host != _host) return null;
  final seg = [for (final s in uri.pathSegments) if (s.isNotEmpty) s];
  if (seg.isEmpty) return '/discover';
  final first = seg.first;
  if (!_tabs.contains(first)) return null;
  if (seg.length == 1) return '/$first';
  if (seg.length == 2) {
    final second = seg[1];
    if (first == 'chats' && _id.hasMatch(second)) {
      return '/chats/$second?group=${uri.queryParameters['group'] == '1' ? 1 : 0}';
    }
    if (first == 'groups' && _id.hasMatch(second)) return '/groups/$second';
    if (first == 'profile' && _profilePages.contains(second)) return '/profile/$second';
  }
  return null;
}

/// The router's rule for links. A link opened while signed out is kept and
/// followed once the person has signed in, instead of being lost at the login page.
class LinkRedirector {
  String? _pending;

  /// A link that is waiting for sign-in.
  String? get pending => _pending;

  /// Returns where to go instead of [uri], or null to leave it alone.
  String? call(AuthStatus status, Uri uri, String? Function(AuthStatus, String) fallback) {
    if (uri.scheme == deepLinkScheme) {
      final target = deepLinkTarget(uri) ?? '/discover';
      if (status == AuthStatus.signedIn) return target;
      _pending = target;
      return status == AuthStatus.unknown ? '/' : '/login';
    }
    final r = fallback(status, uri.path);
    if (status == AuthStatus.signedIn && r == '/discover' && _pending != null) {
      final t = _pending!;
      _pending = null;
      return t;
    }
    return r;
  }
}
