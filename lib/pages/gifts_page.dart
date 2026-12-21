import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../session.dart';

String giftStatusLabel(String status) => const {
  'pending': 'بانتظار الدفع', 'ready': 'جاهزة للمشاركة', 'claimed': 'استلمها المستفيد',
  'failed': 'لم ينجح الدفع', 'expired': 'منتهية', 'revoked': 'ملغاة',
  'refund_pending': 'الاسترجاع قيد التحقق', 'refunded': 'تم استرجاع المبلغ',
}[status] ?? status;

class GiftsPage extends StatefulWidget {
  final String baseUrl;
  final String initialCode;
  final bool manager;
  const GiftsPage({super.key, required this.baseUrl, this.initialCode = '', this.manager = false});
  @override
  State<GiftsPage> createState() => _GiftsPageState();
}

class _GiftsPageState extends State<GiftsPage> {
  final sender = TextEditingController();
  final recipient = TextEditingController();
  final message = TextEditingController();
  final code = TextEditingController();
  final form = GlobalKey<FormState>();
  Map<String, dynamic> catalog = {};
  Map<String, dynamic>? preview;
  List<Map<String, dynamic>> sent = [];
  bool loading = true, busy = false;
  String? error;
  String kind = 'wash';
  int? selected;
  late String reference;

  static String newReference() {
    final random = Random.secure();
    final h = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  @override
  void initState() {
    super.initState();
    reference = newReference();
    code.text = widget.initialCode;
    load();
  }

  @override
  void dispose() {
    sender.dispose(); recipient.dispose(); message.dispose(); code.dispose();
    super.dispose();
  }

  Future<dynamic> request(String path, {Map<String, dynamic>? body}) async {
    final uri = Uri.parse('${widget.baseUrl}/api/$path');
    var response = body == null
        ? await http.get(uri, headers: Session.authHeaders).timeout(const Duration(seconds: 60))
        : await http.post(uri, headers: Session.authHeaders, body: jsonEncode(body)).timeout(const Duration(seconds: 60));
    if (response.statusCode == 401 && await Session.refresh()) {
      response = body == null ? await http.get(uri, headers: Session.authHeaders)
          : await http.post(uri, headers: Session.authHeaders, body: jsonEncode(body));
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(data is Map ? data['detail']?.toString() ?? 'تعذر إكمال الطلب. تحقق من البيانات وحاول مجددًا.' : 'تعذر إكمال الطلب.');
    }
    return data;
  }

  void notice(Object value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value.toString().replaceFirst('Exception: ', ''))));
  }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; error = null; });
    try {
      final values = await Future.wait([
        if (!widget.manager) request('gifts/catalog/'),
        request(widget.manager ? 'manager/gifts/' : 'gifts/'),
      ]);
      if (!mounted) return;
      setState(() {
        if (!widget.manager) catalog = Map<String, dynamic>.from(values.first);
        sent = (values.last as List).map((e) => Map<String, dynamic>.from(e)).toList();
        loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { loading = false; error = 'تعذر تحميل الإهداء. أعد المحاولة.'; });
    }
  }

  List<Map<String, dynamic>> get items => ((catalog[kind == 'wash' ? 'washes' : 'packages'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e)).toList();

  Future<void> openCheckout(String url) async {
    if (!await launchUrl(Uri.parse(url), mode: LaunchMode.platformDefault, webOnlyWindowName: '_self')) {
      notice('تعذر فتح الدفع. استخدم زر إكمال الدفع في هداياي.');
    }
  }

  Future<void> buy() async {
    if (busy || !form.currentState!.validate() || selected == null) return;
    setState(() => busy = true);
    try {
      final gift = Map<String, dynamic>.from(await request('gifts/', body: {
        'reference': reference, 'kind': kind, 'item_id': selected,
        'sender_name': sender.text.trim(), 'recipient_name': recipient.text.trim(), 'message': message.text.trim(),
      }));
      reference = newReference();
      await load();
      await openCheckout(gift['checkout_url'].toString());
    } catch (e) { notice(e); }
    finally { if (mounted) setState(() => busy = false); }
  }

  String giftCode() {
    final value = code.text.trim();
    return Uri.tryParse(value)?.queryParameters['gift'] ?? value;
  }

  Future<void> showGift() async {
    if (busy) return;
    final token = giftCode();
    if (!RegExp(r'^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$').hasMatch(token)) {
      notice('أدخل رابط الهدية أو رمزها الصحيح.'); return;
    }
    setState(() { busy = true; preview = null; });
    try {
      final data = Map<String, dynamic>.from(await request('gifts/$token/'));
      if (mounted) setState(() => preview = data);
    } catch (e) { notice(e); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> claim() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final data = await request('gifts/${giftCode()}/claim/', body: {});
      notice(data['detail']);
      if (mounted) setState(() { preview = null; code.clear(); });
      await load();
    } catch (e) { notice(e); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> refund(Map<String, dynamic> gift) async {
    if (busy) return;
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('استرجاع الهدية'),
      content: const Text('الاسترجاع خلال 7 أيام من الشراء إذا لم تُستخدم الهدية، وبعد إلغاء مواعيدها القائمة. يتوقف رصيد الهدية ويعود المبلغ لوسيلة دفع المُهدي الأصلية.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('تراجع')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد الاسترجاع'))],
    ));
    if (accepted != true || !mounted) return;
    setState(() => busy = true);
    try { final data = await request('gifts/${gift['id']}/refund/', body: {}); notice(data['detail']); await load(); }
    catch (e) { notice(e); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> share(Map<String, dynamic> gift, bool copy) async {
    final text = 'لك هدية من ${gift['sender_name']} 🎁\n${gift['name']}\n${gift['message']}\nفعّلها بحسابك في Code Care واختر موعدك:\n${gift['share_url']}';
    if (copy) { await Clipboard.setData(ClipboardData(text: text)); notice('تم نسخ رسالة الهدية.'); }
    else if (!await launchUrl(Uri.https('wa.me', '/', {'text': text}), mode: LaunchMode.externalApplication)) { notice('تعذر فتح واتساب. يمكنك نسخ الرسالة.'); }
  }

  Widget giftCard(Map<String, dynamic> gift) => Card(child: Padding(
    padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(gift['name'].toString(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      Text('${giftStatusLabel(gift['status'].toString())} • ${gift['amount']} ر.س'),
      if (gift['recipient_name'].toString().isNotEmpty) Text('إلى: ${gift['recipient_name']}'),
      if (widget.manager) Text('من: ${gift['sender_name']} • حساب المُهدي: ${gift['sender_id']}'),
      if (gift['expires_at'] != null) Text('صالحة حتى: ${gift['expires_at'].toString().split('T').first}'),
      if (!widget.manager) Wrap(spacing: 8, children: [
        if (gift['status'] == 'pending' && gift['checkout_url'].toString().isNotEmpty)
          FilledButton(onPressed: busy ? null : () => openCheckout(gift['checkout_url'].toString()), child: const Text('إكمال الدفع')),
        if (gift['status'] == 'ready') ...[
          FilledButton.icon(onPressed: busy ? null : () => share(gift, false), icon: const Icon(Icons.share), label: const Text('مشاركة بواتساب')),
          TextButton(onPressed: busy ? null : () => share(gift, true), child: const Text('نسخ الرسالة')),
        ],
        if (['ready', 'claimed', 'refund_pending'].contains(gift['status']))
          TextButton(onPressed: busy ? null : () => refund(gift), child: Text(gift['status'] == 'refund_pending' ? 'تحقق من الاسترجاع' : 'استرجاع الهدية')),
      ]),
    ]),
  ));

  @override
  Widget build(BuildContext context) {
    final options = items;
    final item = options.where((e) => e['id'] == selected).firstOrNull;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      appBar: AppBar(title: Text(widget.manager ? 'الهدايا' : 'أهدِ عناية'), actions: [IconButton(onPressed: busy ? null : load, icon: const Icon(Icons.refresh), tooltip: 'تحديث الهدايا')]),
      body: loading ? const Center(child: CircularProgressIndicator()) : error != null ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(error!), TextButton(onPressed: load, child: const Text('إعادة المحاولة'))]))
      : ListView(padding: const EdgeInsets.all(16), children: [
        if (!widget.manager) ...[
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('وصلتك هدية؟', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            TextField(controller: code, decoration: const InputDecoration(labelText: 'رابط الهدية أو رمزها'), onChanged: (_) => setState(() => preview = null)),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: busy ? null : showGift, child: const Text('عرض الهدية')),
            if (preview != null) ...[
              Text('${preview!['name']}\nمن: ${preview!['sender_name']}\n${preview!['message']}'),
              Text('صالحة حتى: ${preview!['expires_at']?.toString().split('T').first ?? '-'}'),
              FilledButton(onPressed: busy || preview!['status'] != 'ready' ? null : claim, child: Text(preview!['status'] == 'claimed' ? 'سبق تفعيل الهدية' : 'إضافة الهدية لحسابي')),
              const Text('بعد التفعيل اختر الخدمة والموعد من طلب الخدمات، وحدد رصيد الهدية عند الدفع.'),
            ],
          ]))),
          const SizedBox(height: 16),
          if (catalog['available'] != true) const Text('شراء الهدايا غير متاح حاليًا. يمكنك تفعيل هدية مدفوعة أو مراجعة هداياك السابقة.')
          else Card(child: Padding(padding: const EdgeInsets.all(16), child: Form(key: form, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('أهدِ غسلة أو باقة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const Text('ادفع ثم شارك الهدية يدويًا بواتساب. المستلم يفعّلها بحسابه ويختار موعده. الخدمة داخل نطاق عمل Code Care في عنيزة.'),
            DropdownButtonFormField<String>(initialValue: kind, decoration: const InputDecoration(labelText: 'نوع الهدية'), items: const [DropdownMenuItem(value: 'wash', child: Text('غسلة')), DropdownMenuItem(value: 'package', child: Text('باقة'))], onChanged: busy ? null : (v) => setState(() { kind = v!; selected = null; })),
            DropdownButtonFormField<int>(key: ValueKey(kind), isExpanded: true, decoration: const InputDecoration(labelText: 'اختر الهدية'), items: options.map((e) => DropdownMenuItem<int>(value: e['id'] as int, child: Text('${e['name']} • ${e['price']} ر.س', overflow: TextOverflow.ellipsis))).toList(), onChanged: busy ? null : (v) => setState(() => selected = v), validator: (v) => v == null ? 'اختر الهدية' : null),
            TextFormField(controller: sender, maxLength: 80, decoration: const InputDecoration(labelText: 'اسمك على بطاقة الهدية'), validator: (v) => (v?.trim().isEmpty ?? true) ? 'اكتب اسم المُهدي' : null),
            TextFormField(controller: recipient, maxLength: 80, decoration: const InputDecoration(labelText: 'اسم المستلم (اختياري)')),
            TextFormField(controller: message, maxLength: 300, maxLines: 3, decoration: const InputDecoration(labelText: 'رسالتك (اختياري)')),
            if (item != null) Text('${item['washes_count']} غسلة • الإجمالي ${item['price']} ر.س\nالصلاحية ${item['validity_days']} يومًا من نجاح الدفع، وتشمل فترة التفعيل والاستخدام. الإضافات مدفوعة بشكل منفصل.'),
            const Text('الرابط يُفعّل مرة واحدة؛ شاركه مع المستلم فقط. يمكن للمُهدي طلب الاسترجاع خلال 7 أيام إذا لم تُستخدم الهدية وبعد إلغاء حجوزاتها.'),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: busy || options.isEmpty ? null : buy, icon: const Icon(Icons.card_giftcard), label: const Text('المتابعة للدفع')),
          ])))),
          const SizedBox(height: 20),
        ],
        Text(widget.manager ? 'سجل الهدايا' : 'هداياي المُرسلة', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
        if (busy) const LinearProgressIndicator(),
        if (sent.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد هدايا حتى الآن.')),
        ...sent.map(giftCard),
      ]),
    ));
  }
}
