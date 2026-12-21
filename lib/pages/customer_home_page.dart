import 'package:flutter/material.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'locations_page.dart';
import 'my_bookings_page.dart';
import 'services_page.dart';
import 'vehicles_page.dart';
import 'packages_page.dart';
import 'gifts_page.dart';
import '../app_theme.dart';
import '../session.dart';
import '../widgets/legal_footer.dart';
import '../widgets/pending_payment_notice.dart';

class CustomerHomePage extends StatelessWidget {
  static const supportWhatsApp = '966539853212';
  static const supportPhoneDisplay = '0539853212';
  final String baseUrl;
  final VoidCallback onLogout;
  const CustomerHomePage({
    super.key,
    required this.baseUrl,
    required this.onLogout,
  });
  @override
  Widget build(BuildContext context) {
    final items = [
      _Item('الإهداء', 'أهدِ غسلة أو باقة', Icons.card_giftcard, AppColors.cerulean, () => _open(context, GiftsPage(baseUrl: baseUrl, initialCode: Uri.base.queryParameters['gift'] ?? ''))),
      _Item(
        'طلب الخدمات',
        'احجز خدمة جديدة',
        Icons.cleaning_services,
        AppColors.cerulean,
        () => _open(context, ServicesPage(baseUrl: baseUrl)),
      ),
      _Item(
        'الطلبات',
        'السابقة والحالية',
        Icons.receipt_long,
        AppColors.ceruleanDark,
        () => _open(context, MyBookingsPage(baseUrl: baseUrl)),
      ),
      _Item(
        'المواقع',
        'احفظ مواقع الخدمة',
        Icons.location_on,
        AppColors.sky,
        () => _open(context, LocationsPage(baseUrl: baseUrl)),
      ),
      _Item(
        'المركبات',
        'أضف وأدر مركباتك',
        Icons.directions_car,
        AppColors.navy,
        () => _open(context, VehiclesPage(baseUrl: baseUrl)),
      ),
      _Item(
        'باقات الغسيل',
        'اشترِ وتابع رصيدك',
        Icons.confirmation_number,
        AppColors.sky,
        () => _open(context, PackagesPage(baseUrl: baseUrl)),
      ),
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'الرئيسية',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              onPressed: () => _emailDialog(context),
              icon: const Icon(Icons.alternate_email),
              tooltip: 'البريد الإلكتروني واستعادة كلمة المرور',
            ),
            IconButton(
              onPressed: onLogout,
              icon: const Icon(Icons.logout),
              tooltip: 'تسجيل الخروج',
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if ((Uri.base.queryParameters['gift'] ?? '').isNotEmpty)
              Card(child: ListTile(leading: const Icon(Icons.card_giftcard), title: const Text('وصلتك هدية من Code Care'), trailing: TextButton(onPressed: () => _open(context, GiftsPage(baseUrl: baseUrl, initialCode: Uri.base.queryParameters['gift']!)), child: const Text('عرض الهدية')))),
            PendingPaymentNotice(baseUrl: baseUrl),
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    AppColors.navy,
                    AppColors.ceruleanDark,
                    AppColors.cerulean,
                  ],
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'أهلًا بك 👋',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'وش تحب نخدمك اليوم؟',
                    style: TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            LayoutBuilder(
              builder: (_, c) => GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: c.maxWidth > 650 ? 4 : 2,
                  childAspectRatio: c.maxWidth > 650 ? 1.05 : .92,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                ),
                itemCount: items.length,
                itemBuilder: (_, i) => _Card(item: items[i]),
              ),
            ),
            const SizedBox(height: 18),
            Card(
              child: ListTile(
                leading: const Icon(Icons.support_agent),
                title: const Text('الدعم الفني'),
                subtitle: const Text(supportPhoneDisplay),
                trailing: const Icon(Icons.open_in_new),
                onTap: _openSupport,
              ),
            ),
            const LegalFooter(),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Future<void> _openSupport() => launchUrl(
    Uri.parse(
      'https://wa.me/$supportWhatsApp?text=${Uri.encodeComponent('مرحبًا، أحتاج مساعدة في تطبيق Code Care')}',
    ),
    mode: LaunchMode.externalApplication,
  );

  Future<void> _emailDialog(BuildContext context) async {
    final controller = TextEditingController();
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/auth/email/'),
        headers: Session.authHeaders,
      );
      if (response.statusCode == 200) {
        controller.text = (jsonDecode(response.body)['email'] ?? '').toString();
      }
    } catch (_) {}
    if (!context.mounted) return;
    final email = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('البريد الإلكتروني'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'البريد المستخدم لاستعادة كلمة المرور',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (email == null || !email.contains('@')) return;
    final response = await http.patch(
      Uri.parse('$baseUrl/api/auth/email/'),
      headers: Session.authHeaders,
      body: jsonEncode({'email': email}),
    );
    if (!context.mounted) return;
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          response.statusCode == 200
              ? 'تم حفظ البريد الإلكتروني.'
              : (body['email']?.toString() ?? 'تعذر حفظ البريد.'),
        ),
      ),
    );
  }
}

class _Item {
  final String title, subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback tap;
  _Item(this.title, this.subtitle, this.icon, this.color, this.tap);
}

class _Card extends StatelessWidget {
  final _Item item;
  const _Card({required this.item});
  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(22),
    onTap: item.tap,
    child: Ink(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: item.color.withValues(alpha: .12),
            child: Icon(item.icon, color: item.color, size: 30),
          ),
          const Spacer(),
          Text(
            item.title,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 5),
          Text(item.subtitle, style: const TextStyle(color: AppColors.muted)),
        ],
      ),
    ),
  );
}
