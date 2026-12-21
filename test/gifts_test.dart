import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:carwash_app/pages/gifts_page.dart';
import 'package:carwash_app/widgets/gift_inbox_notice.dart';

http.Response jsonResponse(Object data, [int status = 200]) => http.Response(jsonEncode(data), status, headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  const token = '12345678-1234-1234-1234-123456789012';
  Map<String, dynamic> gift(String status) => {
    'id': 7, 'kind': 'wash', 'name': 'هدية غسلة كاملة', 'sender_name': 'محمد',
    'recipient_name': 'راشد', 'recipient_phone': '0551000002', 'message': 'تستاهل', 'amount': '34.00',
    'remaining_washes': 1, 'status': status, 'expires_at': '2027-02-21T12:00:00Z',
    'share_url': ['ready', 'claimed'].contains(status) ? 'https://www.codecare.sa/?gift=$token' : '',
    'checkout_url': 'https://www.codecare.sa/pay/$token/checkout/',
  };
  MockClient client({bool available = false, List<dynamic> sent = const [], List<dynamic> received = const []}) => MockClient((req) async {
    if (req.url.path.endsWith('/catalog/')) return jsonResponse({'available': available, 'washes': [{'id': 2, 'name': 'غسيل كامل', 'price': '34.00', 'washes_count': 1, 'validity_days': 60}], 'packages': []});
    if (req.url.path.endsWith('/received/')) return jsonResponse(received);
    return jsonResponse(sent);
  });

  test('Saudi recipient phone formats normalize consistently', () {
    for (final number in ['0551000002', '+966551000002', '٠٥٥١٠٠٠٠٠٢', '055 100 0002', '00966551000002']) {
      expect(normalizeGiftPhoneInput(number), '0551000002');
    }
    for (final number in ['1234', '+971551000002', '055abc0002']) {
      expect(normalizeGiftPhoneInput(number), isNull);
    }
  });

  testWidgets('purchase asks for recipient phone with no refund or activation instructions', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: GiftsPage(baseUrl: 'https://example.com')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('جوال المستلم'), 250, scrollable: find.byType(Scrollable).first);
      expect(find.text('جوال المستلم'), findsOneWidget);
      expect(find.textContaining('استرجاع'), findsNothing);
      expect(find.textContaining('رمز الهدية'), findsNothing);
      expect(find.text('إضافة الهدية لحسابي'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, () => client(available: true));
  });

  testWidgets('pending gift cannot be shared', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: GiftsPage(baseUrl: 'https://example.com')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('إكمال الدفع'), 250, scrollable: find.byType(Scrollable).first);
      expect(find.text('إكمال الدفع'), findsOneWidget);
      expect(find.text('مشاركة بواتساب'), findsNothing);
      expect(find.textContaining('استرجاع'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, () => client(sent: [gift('pending')]));
  });

  testWidgets('automatically delivered gift remains shareable without refund controls', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: GiftsPage(baseUrl: 'https://example.com')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('مشاركة بواتساب'), 250, scrollable: find.byType(Scrollable).first);
      expect(find.text('مشاركة بواتساب'), findsOneWidget);
      expect(find.text('نسخ الرسالة'), findsOneWidget);
      expect(find.textContaining('استرجاع'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, () => client(sent: [gift('claimed')]));
  });

  testWidgets('opening gift link after login applies it automatically once', (tester) async {
    final posts = <String>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GiftInboxNotice(baseUrl: 'https://example.com', token: token))));
      await tester.pumpAndSettle();
      expect(posts, ['/api/gifts/$token/claim/']);
      expect(find.text('وصلتك هدية من محمد 🎁'), findsOneWidget);
      expect(find.text('إضافة الهدية لحسابي'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((req) async {
      if (req.method == 'POST') { posts.add(req.url.path); return jsonResponse({'detail': 'الهدية موجودة في حسابك'}); }
      return jsonResponse([gift('claimed')]);
    }));
  });

  testWidgets('wrong recipient account displays error without claiming another balance', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GiftInboxNotice(baseUrl: 'https://example.com', token: token))));
      await tester.pumpAndSettle();
      expect(find.text('ادخل بحساب رقم الجوال الذي أُرسلت له الهدية.'), findsOneWidget);
      expect(find.text('وصلتك هدية من محمد 🎁'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((req) async => jsonResponse({'detail': 'ادخل بحساب رقم الجوال الذي أُرسلت له الهدية.'}, 403)));
  });

  testWidgets('received gifts appear ready to book without codes', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: GiftsPage(baseUrl: 'https://example.com')));
      await tester.pumpAndSettle();
      expect(find.text('هداياي الواردة'), findsOneWidget);
      expect(find.textContaining('متبقي 1 غسلات'), findsOneWidget);
      expect(find.text('عرض الهدية'), findsNothing);
      expect(find.text('إضافة الهدية لحسابي'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, () => client(received: [gift('claimed')]));
  });
}
