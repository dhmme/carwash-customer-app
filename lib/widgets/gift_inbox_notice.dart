import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../session.dart';
import '../pages/packages_page.dart';

class GiftInboxNotice extends StatefulWidget {
  final String baseUrl, token;
  const GiftInboxNotice({super.key, required this.baseUrl, this.token = ''});
  @override
  State<GiftInboxNotice> createState() => _GiftInboxNoticeState();
}

class _GiftInboxNoticeState extends State<GiftInboxNotice> {
  bool loading = true, announcing = false;
  String? error;
  List<Map<String, dynamic>> gifts = [];
  final locallySeen = <int>{};
  @override
  void initState() { super.initState(); load(); }

  Future<dynamic> request(String path, {bool post = false, Map<String, dynamic>? body}) async {
    final uri = Uri.parse('${widget.baseUrl}/api/$path');
    Future<http.Response> send() => (post
        ? http.post(uri, headers: Session.authHeaders, body: jsonEncode(body ?? {}))
        : http.get(uri, headers: Session.authHeaders)).timeout(const Duration(seconds: 60));
    var response = await send();
    if (response.statusCode == 401 && await Session.refresh()) response = await send();
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) throw Exception(data is Map ? data['detail'] ?? 'تعذر عرض الهدية.' : 'تعذر عرض الهدية.');
    return data;
  }

  String titleFor(List<Map<String, dynamic>> rows) {
    final names = rows.map((g) => g['sender_name']?.toString().trim() ?? '').where((n) => n.isNotEmpty).toSet().toList();
    if (names.isEmpty) return rows.length == 1 ? 'وصلتك هدية 🎁' : 'وصلتك هدايا جديدة 🎁';
    return '${rows.length == 1 ? 'وصلتك هدية' : 'وصلتك هدايا'} من ${names.take(2).join('، ')}${names.length > 2 ? ' وغيرهم' : ''} 🎁';
  }

  void openPackages() => Navigator.push(context, MaterialPageRoute(builder: (_) => PackagesPage(baseUrl: widget.baseUrl)));

  Future<void> markSeen(List<int> ids) async {
    try {
      await request('gifts/seen/', post: true, body: {'gift_ids': ids});
    } catch (_) {
      // A failed receipt may be retried on the next visit. It never affects credit.
    }
  }

  void announceNewGifts() {
    final fresh = gifts.where((g) => g['is_new'] == true && g['id'] is int && !locallySeen.contains(g['id'])).toList();
    if (fresh.isEmpty || announcing) return;
    announcing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final showPackages = await showDialog<bool>(context: context, barrierDismissible: false, builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(fresh.length == 1 ? titleFor(fresh) : 'وصلتك هدايا جديدة 🎁', maxLines: 3, overflow: TextOverflow.ellipsis),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final gift in fresh) Padding(padding: const EdgeInsets.only(bottom: 14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('من: ${gift['sender_name']}'),
              Text(gift['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
              if ((gift['message']?.toString() ?? '').isNotEmpty) Text(gift['message'].toString()),
              Text('متبقي ${gift['remaining_washes']} غسلات • صالحة حتى ${gift['expires_at']?.toString().split('T').first ?? '-'}'),
            ])),
            const Text('تلقى رصيد الهدية ضمن باقاتك السارية، وتقدر تختار موعدك من طلب الخدمات.'),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('تمام')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('عرض باقاتي')),
          ],
        ),
      ));
      if (!mounted) return;
      final ids = fresh.map((g) => g['id'] as int).toList();
      locallySeen.addAll(ids);
      announcing = false;
      unawaited(markSeen(ids));
      if (showPackages == true) openPackages();
    });
  }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = null; });
    try {
      if (widget.token.isNotEmpty) {
        if (!RegExp(r'^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$').hasMatch(widget.token)) throw Exception('رابط الهدية غير صحيح.');
        await request('gifts/${widget.token}/claim/', post: true);
      }
      final rows = await request('gifts/received/') as List;
      if (!mounted) return;
      setState(() { gifts = rows.map((g) => Map<String, dynamic>.from(g)).toList(); loading = false; });
      announceNewGifts();
    } catch (e) {
      if (mounted) setState(() { loading = false; if (widget.token.isNotEmpty) error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading && widget.token.isNotEmpty) return const Card(child: ListTile(leading: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)), title: Text('جاري إضافة هديتك لحسابك...')));
    if (error != null) return Card(child: ListTile(leading: const Icon(Icons.card_giftcard), title: Text(error!), trailing: TextButton(onPressed: load, child: const Text('إعادة المحاولة'))));
    if (loading || gifts.isEmpty) return const SizedBox.shrink();
    return Card(child: ListTile(leading: const Icon(Icons.card_giftcard), title: Text(titleFor(gifts), maxLines: 2, overflow: TextOverflow.ellipsis), subtitle: const Text('رصيد الهدية ضمن باقاتك السارية.'), trailing: TextButton(onPressed: openPackages, child: const Text('باقاتي'))));
  }
}
