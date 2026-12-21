import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:carwash_app/pages/packages_page.dart';
import 'package:carwash_app/widgets/gift_inbox_notice.dart';

http.Response jsonResponse(Object data) => http.Response(jsonEncode(data), 200, headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  Map<String, dynamic> received({bool isNew = true}) => {
    'id': 5, 'name': 'باقة 4 غسلات', 'sender_name': 'محمد', 'message': 'تستاهل',
    'remaining_washes': 4, 'expires_at': '2027-02-21T12:00:00Z', 'is_new': isNew,
  };
  Map<String, dynamic> package({int id = 9, bool gift = true, String state = 'active'}) => {
    'id': id, 'plan_name': gift ? 'الباقة المُهداة' : 'الباقة المشتراة',
    'status': state, 'effective_status': state, 'is_gift': gift,
    'gift_sender_name': gift ? 'محمد' : '', 'remaining_washes': gift ? 4 : 2,
    'expires_at': '2027-02-21T12:00:00Z', 'payment_method': 'bank_transfer',
    'payment_status': 'paid', 'payment_checkout_url': '',
  };

  testWidgets('new gift announces sender on account opening and read receipt prevents repeat', (tester) async {
    var seen = false;
    final receipts = <List<dynamic>>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GiftInboxNotice(baseUrl: 'https://example.com'))));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('وصلتك هدية من محمد 🎁')), findsOneWidget);
      expect(find.text('تستاهل'), findsOneWidget);
      await tester.tap(find.text('تمام'));
      await tester.pumpAndSettle();
      expect(receipts, [[5]]);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GiftInboxNotice(baseUrl: 'https://example.com'))));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('وصلتك هدية من محمد 🎁'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((req) async {
      if (req.method == 'POST') {
        receipts.add(jsonDecode(req.body)['gift_ids'] as List);
        seen = true;
        return jsonResponse({'seen': true});
      }
      return jsonResponse([received(isNew: !seen)]);
    }));
  });

  testWidgets('gift notification opens the gifted package in active packages', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GiftInboxNotice(baseUrl: 'https://example.com'))));
      await tester.pumpAndSettle();
      await tester.tap(find.text('عرض باقاتي'));
      await tester.pumpAndSettle();
      expect(find.byType(PackagesPage), findsOneWidget);
      expect(find.text('باقاتي السارية'), findsOneWidget);
      expect(find.text('الباقة المُهداة'), findsOneWidget);
      expect(find.text('هدية من محمد'), findsOneWidget);
      expect(find.textContaining('متبقي 4 غسلات'), findsOneWidget);
      expect(find.text('استرجاع الباقة'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((req) async {
      if (req.method == 'POST') return jsonResponse({'seen': true});
      if (req.url.path.endsWith('/received/')) return jsonResponse([received()]);
      if (req.url.path.endsWith('/customer-packages/')) return jsonResponse([package()]);
      if (req.url.path.endsWith('/payment-config/')) return jsonResponse({'methods': []});
      return jsonResponse([]);
    }));
  });

  testWidgets('gift and purchased packages coexist while expired gift stays hidden on mobile', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: PackagesPage(baseUrl: 'https://example.com')));
      await tester.pumpAndSettle();
      expect(find.text('الباقة المُهداة'), findsOneWidget);
      expect(find.text('الباقة المشتراة'), findsOneWidget);
      expect(find.text('هدية من محمد'), findsOneWidget);
      expect(find.text('هدية منتهية'), findsNothing);
      expect(find.textContaining('متبقي 4 غسلات'), findsOneWidget);
      expect(find.textContaining('متبقي 2 غسلات'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((req) async {
      if (req.url.path.endsWith('/customer-packages/')) return jsonResponse([
        package(), package(id: 10, gift: false), {...package(id: 11, state: 'expired'), 'plan_name': 'هدية منتهية'},
      ]);
      if (req.url.path.endsWith('/payment-config/')) return jsonResponse({'methods': []});
      return jsonResponse([]);
    }));
  });
}
