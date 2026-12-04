import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../utils/guest/guest.dart';
import 'demo_data.dart';

/// -- The "server" of Guest mode: an HTTP client for the guest's Supabase client that never touches the network.
/// Reads (table selects and the read-only functions) are answered from [XDemoData]; anything that would save or
/// change data, call an Edge Function, or sign in is refused with the GUEST_MODE code, which the app turns into
/// "Create your account to do this". So a guest can never read or write real data.
class XGuestBackend extends http.BaseClient {
  XGuestBackend(this.data);

  final XDemoData data;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final segments = request.url.pathSegments;
    final rest = segments.indexOf('v1');
    final api = rest > 0 ? segments[rest - 1] : '';

    // Database: /rest/v1/<table> and /rest/v1/rpc/<function>
    if (api == 'rest' && rest + 1 < segments.length) {
      if (segments[rest + 1] == 'rpc' && rest + 2 < segments.length) {
        final body = request is http.Request && request.body.isNotEmpty ? jsonDecode(request.body) : null;
        final result = data.rpc(segments[rest + 2], body is Map ? body.cast<String, dynamic>() : const {});
        if (identical(result, XDemoData.notAvailable)) return _refuse(request);
        return _json(request, result);
      }
      if (request.method == 'GET' || request.method == 'HEAD') return _select(request, segments[rest + 1]);
    }
    // Writes, Edge Functions, storage, sign-in: an account is needed.
    return _refuse(request);
  }

  http.StreamedResponse _select(http.BaseRequest request, String table) {
    var rows = [...?data.tables[table]];
    final params = request.url.queryParametersAll;
    for (final entry in params.entries) {
      if (const {'select', 'order', 'limit', 'offset', 'on_conflict', 'columns'}.contains(entry.key)) continue;
      for (final condition in entry.value) {
        rows = rows.where((row) => matches(_value(row, entry.key), condition)).toList();
      }
    }
    final order = params['order']?.last;
    if (order != null) rows.sort((a, b) => compareBy(order, a, b));
    final offset = int.tryParse(params['offset']?.last ?? '') ?? 0;
    final limit = int.tryParse(params['limit']?.last ?? '');
    rows = rows.skip(offset).take(limit ?? rows.length).toList();

    // .single(): exactly one row as an object.
    if ((request.headers['Accept'] ?? '').contains('vnd.pgrst.object')) {
      if (rows.length != 1) {
        return _response(request, 406, {
          'code': 'PGRST116',
          'message': 'JSON object requested, multiple (or no) rows returned',
          'details': 'Results contain ${rows.length} rows, application/vnd.pgrst.object+json requires 1 row',
          'hint': null,
        });
      }
      return _json(request, rows.single);
    }
    return _json(request, rows, headers: {'content-range': '0-${rows.isEmpty ? 0 : rows.length - 1}/${rows.length}'});
  }

  /// "member.deleted_at" reads the embedded member row; a missing key is null.
  static Object? _value(Map<String, dynamic> row, String key) {
    Object? value = row;
    for (final part in key.split('.')) {
      value = value is Map ? value[part] : null;
    }
    return value;
  }

  /// PostgREST filters used by the app: eq, neq, is, gt, gte, lt, lte, in, and not. before any of them.
  static bool matches(Object? value, String condition) {
    if (condition.startsWith('not.')) return !matches(value, condition.substring(4));
    final dot = condition.indexOf('.');
    if (dot < 0) return true;
    final op = condition.substring(0, dot);
    final arg = condition.substring(dot + 1);
    switch (op) {
      case 'is':
        return switch (arg) {
          'null' => value == null,
          'true' => value == true,
          'false' => value == false,
          _ => true,
        };
      case 'eq':
        return value != null && '$value' == arg;
      case 'neq':
        return value == null || '$value' != arg;
      case 'in':
        final items = arg.replaceAll(RegExp(r'^\(|\)$'), '').split(',').map((s) => s.replaceAll('"', '').trim());
        return value != null && items.contains('$value');
      case 'gt' || 'gte' || 'lt' || 'lte':
        if (value == null) return false;
        final c = _compare(value, arg);
        return switch (op) {
          'gt' => c > 0,
          'gte' => c >= 0,
          'lt' => c < 0,
          _ => c <= 0,
        };
      default:
        return true; // a filter the demo does not need: keep the row
    }
  }

  /// Numbers as numbers, dates as dates, the rest as text.
  static int _compare(Object a, Object b) {
    final na = num.tryParse('$a'), nb = num.tryParse('$b');
    if (na != null && nb != null) return na.compareTo(nb);
    final da = DateTime.tryParse('$a'), db = DateTime.tryParse('$b');
    if (da != null && db != null) return da.compareTo(db);
    return '$a'.compareTo('$b');
  }

  /// "created_at.desc,name.asc" (nulls last).
  static int compareBy(String order, Map<String, dynamic> a, Map<String, dynamic> b) {
    for (final part in order.split(',')) {
      final bits = part.split('.');
      final key = bits.first;
      final desc = bits.contains('desc');
      final va = _value(a, key), vb = _value(b, key);
      if (va == null && vb == null) continue;
      if (va == null) return 1;
      if (vb == null) return -1;
      final c = _compare(va, vb);
      if (c != 0) return desc ? -c : c;
    }
    return 0;
  }

  http.StreamedResponse _refuse(http.BaseRequest request) => _response(request, 401, {
    'code': XGuest.code,
    'message': XGuest.message,
    'error': XGuest.message,
    'details': XGuest.code,
    'hint': null,
  });

  http.StreamedResponse _json(http.BaseRequest request, Object? body, {Map<String, String> headers = const {}}) =>
      _response(request, 200, body, headers: headers);

  http.StreamedResponse _response(
    http.BaseRequest request,
    int status,
    Object? body, {
    Map<String, String> headers = const {},
  }) {
    final bytes = utf8.encode(jsonEncode(body));
    return http.StreamedResponse(
      Stream.value(bytes),
      status,
      contentLength: bytes.length,
      request: request,
      headers: {'content-type': 'application/json; charset=utf-8', ...headers},
    );
  }
}
