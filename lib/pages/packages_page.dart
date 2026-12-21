import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../session.dart';

class PackagesPage extends StatefulWidget {
  final String baseUrl;
  const PackagesPage({super.key, required this.baseUrl});
  @override
  State<PackagesPage> createState() => _PackagesPageState();
}

class _PackagesPageState extends State<PackagesPage> {
  bool loading = true;
  List<Map<String, dynamic>> plans = [], owned = [], methods = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    final values = await Future.wait([
      http.get(Uri.parse('${widget.baseUrl}/api/packages/')),
      http.get(
        Uri.parse('${widget.baseUrl}/api/customer-packages/'),
        headers: Session.authHeaders,
      ),
      http.get(Uri.parse('${widget.baseUrl}/api/payment-config/')),
    ]);
    if (!mounted) return;
    setState(() {
      plans = values[0].statusCode == 200
          ? (jsonDecode(values[0].body) as List)
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : [];
      owned = values[1].statusCode == 200
          ? (jsonDecode(values[1].body) as List)
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : [];
      final config = values[2].statusCode == 200
          ? jsonDecode(values[2].body)
          : {};
      methods = (config['methods'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (methods.isEmpty) {
        methods = [
          {'code': 'cash', 'name': 'كاش'},
        ];
      }
      loading = false;
    });
  }

  Future<void> buy(Map<String, dynamic> plan) async {
    String method = methods.isEmpty
        ? 'bank_transfer'
        : methods.first['code'].toString();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('شراء ${plan['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${plan['washes_count']} غسلات كاملة • ${plan['price']} ر.س',
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                value: method,
                decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                items: methods
                    .map(
                      (m) => DropdownMenuItem(
                        value: m['code'].toString(),
                        child: Text(m['name'].toString()),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setLocal(() => method = v!),
              ),
              if (methods.any(
                (m) =>
                    m['code'] == method &&
                    (m['instructions']?.toString() ?? '').isNotEmpty,
              ))
                ListTile(
                  title: Text(
                    methods
                        .firstWhere((m) => m['code'] == method)['instructions']
                        .toString(),
                  ),
                  trailing: TextButton.icon(
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('نسخ'),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(
                          text: methods
                              .firstWhere(
                                (m) => m['code'] == method,
                              )['instructions']
                              .toString(),
                        ),
                      );
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('تم نسخ بيانات التحويل'),
                          ),
                        );
                      }
                    },
                  ),
                ),
              const SizedBox(height: 8),
              Text(method == 'online'
                  ? 'تُفعّل الباقة تلقائيًا بعد نجاح الدفع.'
                  : 'يُفعّل الرصيد بعد مراجعة الإدارة للدفع.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إرسال الطلب'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true) return;
    final response = await http.post(
      Uri.parse('${widget.baseUrl}/api/customer-packages/'),
      headers: Session.authHeaders,
      body: jsonEncode({'plan': plan['id'], 'payment_method': method}),
    );
    if (!mounted) return;
    if (response.statusCode == 201 && method == 'online') {
      final purchase = jsonDecode(response.body) as Map<String, dynamic>;
      final url = purchase['payment_checkout_url']?.toString() ?? '';
      await load();
      if (url.isNotEmpty) await openCheckout(url);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          response.statusCode == 201
              ? 'تم إرسال طلب الباقة للإدارة'
              : 'تعذر إرسال الطلب',
        ),
      ),
    );
    if (response.statusCode == 201) load();
  }

  Future<void> refundPackage(Map<String, dynamic> package) async {
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('استرجاع الباقة'),
      content: const Text('يمكن استرجاع الباقة خلال 7 أيام من الشراء إذا لم تُستخدم أي غسلة. ألغِ مواعيدها القائمة أولًا. سيعود المبلغ لوسيلة الدفع الأصلية ويتوقف رصيد الباقة.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('تراجع')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد الاسترجاع'))],
    ));
    if (confirmed != true) return;
    try {
      final response = await http.post(Uri.parse('${widget.baseUrl}/api/customer-packages/${package['id']}/refund/'), headers: Session.authHeaders);
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(data['detail']?.toString() ?? 'تعذر إتمام الطلب')));
      await load();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر معرفة النتيجة. حدّث الصفحة أو تواصل مع الدعم.')));
    }
  }

  Future<void> openCheckout(String url) async {
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.platformDefault,
      webOnlyWindowName: '_self',
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح الدفع. حاول من باقاتي.')),
      );
    }
  }

  List<Map<String, dynamic>> get activeOwned => owned.where((p) =>
      p['status'] == 'active' && p['effective_status'] == 'active' &&
      (int.tryParse('${p['remaining_washes']}') ?? 0) > 0).toList();

  List<Map<String, dynamic>> get pendingOwned => owned.where((p) =>
      p['status'] == 'pending' &&
      !['failed', 'expired', 'refunded'].contains(p['payment_status'])).toList();

  List<Map<String, dynamic>> get refundingOwned => owned.where((p) =>
      p['status'] == 'refund_pending').toList();

  Widget ownedPackageCard(Map<String, dynamic> p) => Card(
    child: ListTile(
      leading: Icon(p['is_gift'] == true ? Icons.card_giftcard : Icons.confirmation_number),
      trailing: (p['payment_checkout_url']?.toString() ?? '').isNotEmpty
          ? TextButton(onPressed: () => openCheckout(p['payment_checkout_url'].toString()), child: const Text('إكمال الدفع'))
          : p['is_gift'] != true && p['payment_method'] == 'online' && ['active', 'refund_pending'].contains(p['status'])
              ? TextButton(onPressed: () => refundPackage(p), child: Text(p['status'] == 'refund_pending' ? 'تحقق من الاسترجاع' : 'استرجاع الباقة'))
              : null,
      title: Text(p['plan_name'].toString()),
      subtitle: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (p['is_gift'] == true) Text((p['gift_sender_name']?.toString() ?? '').isEmpty ? 'هدية' : 'هدية من ${p['gift_sender_name']}'),
        Text(p['status'] == 'pending'
          ? (p['payment_method'] == 'online' ? 'بانتظار إكمال الدفع؛ لم تتفعّل الباقة بعد' : 'طلب الباقة بانتظار الاعتماد')
          : p['status'] == 'refund_pending'
              ? 'طلب الاسترجاع قيد التحقق؛ الباقة غير متاحة للاستخدام حاليًا'
              : 'متبقي ${p['remaining_washes']} غسلات\nصالحة حتى: ${p['expires_at']?.toString().split('T').first ?? '-'}'),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('باقات الغسيل')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'باقاتي السارية',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  if (activeOwned.isEmpty)
                    const Card(child: Padding(
                      padding: EdgeInsets.all(18),
                      child: Text('لا توجد باقات سارية حاليًا'),
                    )),
                  ...activeOwned.map(ownedPackageCard),
                  if (pendingOwned.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text('طلبات الباقات بانتظار الإكمال', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ...pendingOwned.map(ownedPackageCard),
                  ],
                  if (refundingOwned.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text('متابعة الاسترجاع', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ...refundingOwned.map(ownedPackageCard),
                  ],
                  const SizedBox(height: 20),
                  const Text(
                    'الباقات المتاحة',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  ...plans.map(
                    (p) => Card(
                      child: ListTile(
                        leading: const Icon(Icons.local_car_wash),
                        title: Text(p['name'].toString()),
                        subtitle: Text(
                          '${p['washes_count']} غسلات كاملة • صالحة ${p['validity_days']} يومًا\nتشمل: ${p['included_service_name']}',
                        ),
                        trailing: FilledButton(
                          onPressed: () => buy(p),
                          child: Text('${p['price']} ر.س'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    ),
  );
}
