import 'api_service.dart';

/// `POST /api/ws/ticket`: a 30-second, single-use ticket for opening a live WebSocket. The socket URL then carries `?ticket=`
/// instead of the bearer token itself, which proxies and access logs would otherwise keep. Asked for right before every
/// (re)connect, with the app's normal authenticated request.
Future<String> requestWsTicket({bool background = false}) async {
  final Map<String, dynamic> data = background
      ? await apiService.postBackground<Map<String, dynamic>>('/api/ws/ticket')
      : await apiService.post<Map<String, dynamic>>('/api/ws/ticket');
  return data['ticket'] as String;
}
