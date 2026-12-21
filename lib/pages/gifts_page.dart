import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../session.dart';

String giftStatusLabel(String status) => const {
  'pending': 'بانتظار الدفع', 'ready': 'بانتظار دخول المستلم', 'claimed': 'وصلت لحساب المستلم',
  'failed': 'لم ينجح الدفع', 'expired': 'منتهية', 'revoked': 'ملغاة',
  'refund_pending': 'الاسترجاع قيد التحقق', 'refunded': 'تم استرجاع المبلغ',
}[status] ?? status;

String? normalizeGiftPhoneInput(String input) {
  var value = input.runes.map((c) {
    if (c >= 0x0660 && c <= 0x0669) return String.fromCharCode(48 + c - 0x0660);
    if (c >= 0x06f0 && c <= 0x06f9) return String.fromCharCode(48 + c - 0x06f0);
    return String.fromCharCode(c);
  }).join().replaceAll(RegExp(r'[\s()\-]'), '');
  if (value.startsWith('+966')) {
    value = '0${value.substring(4)}';
  } else if (value.startsWith('00966')) {
    value = '0${value.substring(5)}';
  } else if (value.startsWith('966')) {
    value = '0${value.substring(3)}';
  } else if (RegExp(r'^5[0-9]{8}$').hasMatch(value)) {
    value = '0$value';
  }
  return RegExp(r'^05[0-9]{8}$').hasMatch(value) ? value : null;
}

class GiftsPage extends StatefulWidget {
  final String baseUrl;
  final bool manager;
  const GiftsPage({super.key, required this.baseUrl, this.manager = false});
  @override
  State<GiftsPage> createState() => _GiftsPageState();
}

class _GiftsPageState extends State<GiftsPage> {
  final sender = TextEditingController();
  final recipient = TextEditingController();
  final message = TextEditingController();
  final phone = TextEditingController();
  final form = GlobalKey<FormState>();
  Map<String, dynamic> catalog = {};
  List<Map<String, dynamic>> sent = [], received = [];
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
    load();
  }

  @override
  void dispose() {
    sender.dispose(); recipient.dispose(); message.dispose(); phone.dispose();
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
        if (!widget.manager) request('gifts/received/'),
        request(widget.manager ? 'manager/gifts/' : 'gifts/'),
      ]);
      if (!mounted) return;
      setState(() {
        if (!widget.manager) {
          catalog = Map<String, dynamic>.from(values.first);
          received = (values[1] as List).map((e) => Map<String, dynamic>.from(e)).toList();
        }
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
        'sender_name': sender.text.trim(), 'recipient_name': recipient.text.trim(), 'recipient_phone': normalizeGiftPhoneInput(phone.text) ?? phone.text.trim(), 'message': message.text.trim(),
      }));
      reference = newReference();
      await load();
      await openCheckout(gift['checkout_url'].toString());
    } catch (e) { notice(e); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> share(Map<String, dynamic> gift, bool copy) async {
    final text = 'لك هدية من ${gift['sender_name']} 🎁\n${gift['name']}\n${gift['message']}\nافتح Code Care وادخل بنفس رقم جوالك؛ هديتك تظهر في حسابك وتقدر تختار موعدك:\n${gift['share_url']}';
    if (copy) { await Clipboard.setData(ClipboardData(text: text)); notice('تم نسخ رسالة الهدية.'); }
    else if (!await launchUrl(Uri.https('wa.me', (gift['recipient_phone']?.toString() ?? '').isEmpty ? '/' : '/966${gift['recipient_phone'].toString().substring(1)}', {'text': text}), mode: LaunchMode.externalApplication)) { notice('تعذر فتح واتساب. يمكنك نسخ الرسالة.'); }
  }

  Widget giftCard(Map<String, dynamic> gift) => Card(child: Padding(
    padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(gift['name'].toString(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      Text('${giftStatusLabel(gift['status'].toString())} • ${gift['amount']} ر.س'),
      if (gift['recipient_name'].toString().isNotEmpty) Text('إلى: ${gift['recipient_name']}'),
      if ((gift['recipient_phone']?.toString() ?? '').isNotEmpty) Text('جوال المستلم: ${gift['recipient_phone']}'),
      if (widget.manager) Text('من: ${gift['sender_name']} • حساب المُهدي: ${gift['sender_id']}'),
      if (gift['expires_at'] != null) Text('صالحة حتى: ${gift['expires_at'].toString().split('T').first}'),
      if (!widget.manager) Wrap(spacing: 8, children: [
        if (gift['status'] == 'pending' && gift['checkout_url'].toString().isNotEmpty)
          FilledButton(onPressed: busy ? null : () => openCheckout(gift['checkout_url'].toString()), child: const Text('إكمال الدفع')),
        if (['ready', 'claimed'].contains(gift['status']) && (gift['share_url']?.toString() ?? '').isNotEmpty) ...[
          FilledButton.icon(onPressed: busy ? null : () => share(gift, false), icon: const Icon(Icons.share), label: const Text('مشاركة بواتساب')),
          TextButton(onPressed: busy ? null : () => share(gift, true), child: const Text('نسخ الرسالة')),
        ],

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
          if (received.isNotEmpty) ...[
            const Text('هداياي الواردة', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
            ...received.map((g) => Card(child: ListTile(
              leading: const Icon(Icons.card_giftcard),
              title: Text(g['name'].toString()),
              subtitle: Text('من: ${g['sender_name']}\n${g['message']}\nمتبقي ${g['remaining_washes']} غسلات • حتى ${g['expires_at']?.toString().split('T').first ?? '-'}'),
            ))),
            const Text('اختر موعدك من طلب الخدمات، وحدد رصيد الهدية عند الدفع.'),
            const SizedBox(height: 20),
          ],
          if (catalog['available'] != true) const Text('شراء الهدايا غير متاح حاليًا. هداياك السابقة محفوظة في حسابك.')
          else Card(child: Padding(padding: const EdgeInsets.all(16), child: Form(key: form, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('أهدِ غسلة أو باقة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const Text('اكتب جوال المستلم وادفع، ثم شارك الهدية بواتساب. تظهر له في حسابه ويختار موعده. الخدمة داخل نطاق عمل Code Care في عنيزة.'),
            DropdownButtonFormField<String>(initialValue: kind, decoration: const InputDecoration(labelText: 'نوع الهدية'), items: const [DropdownMenuItem(value: 'wash', child: Text('غسلة')), DropdownMenuItem(value: 'package', child: Text('باقة'))], onChanged: busy ? null : (v) => setState(() { kind = v!; selected = null; })),
            DropdownButtonFormField<int>(key: ValueKey(kind), isExpanded: true, decoration: const InputDecoration(labelText: 'اختر الهدية'), items: options.map((e) => DropdownMenuItem<int>(value: e['id'] as int, child: Text('${e['name']} • ${e['price']} ر.س', overflow: TextOverflow.ellipsis))).toList(), onChanged: busy ? null : (v) => setState(() => selected = v), validator: (v) => v == null ? 'اختر الهدية' : null),
            TextFormField(controller: sender, maxLength: 80, decoration: const InputDecoration(labelText: 'اسمك على بطاقة الهدية'), validator: (v) => (v?.trim().isEmpty ?? true) ? 'اكتب اسم المُهدي' : null),
            TextFormField(controller: phone, keyboardType: TextInputType.phone, maxLength: 20, decoration: const InputDecoration(labelText: 'جوال المستلم', hintText: '05xxxxxxxx'), validator: (v) => normalizeGiftPhoneInput(v ?? '') == null ? 'أدخل جوال المستلم بشكل صحيح' : null),
            TextFormField(controller: recipient, maxLength: 80, decoration: const InputDecoration(labelText: 'اسم المستلم (اختياري)')),
            TextFormField(controller: message, maxLength: 300, maxLines: 3, decoration: const InputDecoration(labelText: 'رسالتك (اختياري)')),
            if (item != null) Text('${item['washes_count']} غسلة • الإجمالي ${item['price']} ر.س\nالصلاحية ${item['validity_days']} يومًا من نجاح الدفع. الإضافات مدفوعة بشكل منفصل.'),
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
