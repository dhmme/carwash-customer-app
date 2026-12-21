import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../session.dart';
import '../pages/gifts_page.dart';

class GiftInboxNotice extends StatefulWidget {
  final String baseUrl, token;
  const GiftInboxNotice({super.key, required this.baseUrl, this.token = ''});
  @override
  State<GiftInboxNotice> createState() => _GiftInboxNoticeState();
}

class _GiftInboxNoticeState extends State<GiftInboxNotice> {
  bool loading = true;
  String? error;
  int count = 0;
  @override
  void initState() { super.initState(); load(); }

  Future<dynamic> request(String path, {bool post = false}) async {
    final uri = Uri.parse('${widget.baseUrl}/api/$path');
    Future<http.Response> send() => (post
        ? http.post(uri, headers: Session.authHeaders, body: '{}')
        : http.get(uri, headers: Session.authHeaders)).timeout(const Duration(seconds: 60));
    var response = await send();
    if (response.statusCode == 401 && await Session.refresh()) response = await send();
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) throw Exception(data is Map ? data['detail'] ?? 'تعذر عرض الهدية.' : 'تعذر عرض الهدية.');
    return data;
  }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = null; });
    try {
      if (widget.token.isNotEmpty) {
        if (!RegExp(r'^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$').hasMatch(widget.token)) throw Exception('رابط الهدية غير صحيح.');
        await request('gifts/${widget.token}/claim/', post: true);
      }
      final rows = await request('gifts/received/') as List;
      if (mounted) setState(() { count = rows.length; loading = false; });
    } catch (e) {
      if (mounted) setState(() { loading = false; if (widget.token.isNotEmpty) error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading && widget.token.isNotEmpty) return const Card(child: ListTile(leading: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)), title: Text('جاري إضافة هديتك لحسابك...')));
    if (error != null) return Card(child: ListTile(leading: const Icon(Icons.card_giftcard), title: Text(error!), trailing: TextButton(onPressed: load, child: const Text('إعادة المحاولة'))));
    if (loading || count == 0) return const SizedBox.shrink();
    return Card(child: ListTile(leading: const Icon(Icons.card_giftcard), title: const Text('عندك هدية في حسابك 🎁'), subtitle: const Text('رصيدها جاهز؛ اختر موعدك من طلب الخدمات.'), trailing: TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => GiftsPage(baseUrl: widget.baseUrl))), child: const Text('هداياي'))));
  }
}
