import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:carwash_app/pages/gifts_page.dart';

http.Response jsonResponse(Object data) => http.Response(jsonEncode(data), 200, headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  final token = '12345678-1234-1234-1234-123456789012';
  Map<String, dynamic> gift(String status) => {
    'id': 7, 'kind': 'wash', 'name': 'هدية غسلة كاملة', 'sender_name': 'محمد',
    'recipient_name': 'راشد', 'message': 'تستاهل', 'amount': '34.00',
    'status': status, 'expires_at': '2027-02-21T12:00:00Z',
    'share_url': status == 'ready' ? 'https://www.codecare.sa/?gift=$token' : '',
    'checkout_url': 'https://www.codecare.sa/pay/$token/checkout/',
  };
  testWidgets('pending gifts offer checkout and cannot be shared', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: GiftsPage(baseUrl: 'https://example.com')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('إكمال الدفع'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('إكمال الدفع'), findsOneWidget);
      expect(find.text('مشاركة بواتساب'), findsNothing);
      expect(find.text('نسخ الرسالة'), findsNothing);
    }, () => MockClient((req) async => jsonResponse(req.url.path.endsWith('/catalog/') ? {'available': false} : [gift('pending')])));
  });
  testWidgets('paid gift offers manual sharing', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: GiftsPage(baseUrl: 'https://example.com')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('مشاركة بواتساب'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('مشاركة بواتساب'), findsOneWidget);
      expect(find.text('نسخ الرسالة'), findsOneWidget);
      expect(find.text('إكمال الدفع'), findsNothing);
    }, () => MockClient((req) async => jsonResponse(req.url.path.endsWith('/catalog/') ? {'available': false} : [gift('ready')])));
  });
  testWidgets('gift link requires explicit preview and claim, with no automatic booking', (tester) async {
    final posts = <String>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: GiftsPage(baseUrl: 'https://example.com', initialCode: token)));
      await tester.pumpAndSettle();
      expect(posts, isEmpty);
      await tester.tap(find.text('عرض الهدية'));
      await tester.pumpAndSettle();
      expect(posts, isEmpty);
      await tester.tap(find.text('إضافة الهدية لحسابي'));
      await tester.pumpAndSettle();
      expect(posts, ['/api/gifts/$token/claim/']);
      expect(find.text('إضافة الهدية لحسابي'), findsNothing);
    }, () => MockClient((req) async {
      if (req.method == 'POST') {
        posts.add(req.url.path);
        return http.Response(jsonEncode({'detail': 'تم تفعيل الهدية'}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }
      if (req.url.path.endsWith('/catalog/')) return http.Response('{"available":false}', 200);
      if (req.url.path.endsWith('/$token/')) return jsonResponse(gift('ready'));
      return http.Response('[]', 200);
    }));
  });
}
