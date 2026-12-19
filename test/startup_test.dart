import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:carwash_app/main.dart';
import 'package:carwash_app/session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    Session.accessToken = null;
    Session.refreshToken = null;
  });
  tearDown(() async {
    await Session.clear();
    Session.onUnauthorized = null;
  });

  void savedSession() => FlutterSecureStorage.setMockInitialValues({
    'access_token': 'old-access',
    'refresh_token': 'old-refresh',
  });

  test(
    'temporary startup failure preserves saved credentials for retry',
    () async {
      savedSession();
      var fail = true;
      await http.runWithClient(
        () async {
          await expectLater(
            Session.restore(retryOnTemporaryFailure: true),
            throwsA(isA<SessionRestoreException>()),
          );
          expect(Session.refreshToken, 'old-refresh');
          expect(
            await const FlutterSecureStorage().read(key: 'refresh_token'),
            'old-refresh',
          );
          fail = false;
          await Session.restore(retryOnTemporaryFailure: true);
          expect(Session.accessToken, 'renewed-access');
          expect(Session.refreshToken, 'renewed-refresh');
        },
        () => MockClient(
          (request) async => fail
              ? http.Response('', 503)
              : http.Response(
                  jsonEncode({
                    'access': 'renewed-access',
                    'refresh': 'renewed-refresh',
                  }),
                  200,
                ),
        ),
      );
    },
  );

  test(
    'expired refresh token returns to login and clears only session keys',
    () async {
      savedSession();
      await const FlutterSecureStorage().write(
        key: 'unrelated-setting',
        value: 'keep',
      );
      await http.runWithClient(
        () => Session.restore(retryOnTemporaryFailure: true),
        () => MockClient((request) async => http.Response('', 401)),
      );
      expect(Session.isAuthenticated, isFalse);
      expect(Session.refreshToken, isNull);
      expect(
        await const FlutterSecureStorage().read(key: 'refresh_token'),
        isNull,
      );
      expect(
        await const FlutterSecureStorage().read(key: 'unrelated-setting'),
        'keep',
      );
    },
  );

  test(
    'refresh timeout is bounded and single-flight requests stay shared',
    () async {
      Session.refreshToken = 'saved-refresh';
      var calls = 0;
      await http.runWithClient(
        () async {
          final first = Session.refresh(
            timeout: const Duration(milliseconds: 10),
          );
          final second = Session.refresh(
            timeout: const Duration(milliseconds: 10),
          );
          expect(await first, isFalse);
          expect(await second, isFalse);
          expect(calls, 1);
          expect(Session.refreshToken, 'saved-refresh');
        },
        () => MockClient((request) {
          calls++;
          return Completer<http.Response>().future;
        }),
      );
    },
  );

  testWidgets('signed-out startup opens login without requesting home data', (
    tester,
  ) async {
    final requests = <String>[];
    await http.runWithClient(
      () async {
        await tester.pumpWidget(const CustomerApp());
        await tester.pumpAndSettle();
        expect(find.text('تسجيل الدخول'), findsOneWidget);
        expect(find.text('الرئيسية'), findsNothing);
        expect(requests, isEmpty);
        await tester.pumpWidget(const SizedBox());
      },
      () => MockClient((request) async {
        requests.add(request.url.path);
        return http.Response('[]', 200);
      }),
    );
  });

  testWidgets(
    'restored session opens deferred home and logout returns to login',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      savedSession();
      var refreshCalls = 0;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(const CustomerApp());
          await tester.pumpAndSettle();
          expect(find.text('الرئيسية'), findsOneWidget);
          expect(refreshCalls, 1);
          await tester.tap(find.byTooltip('تسجيل الخروج'));
          await tester.pumpAndSettle();
          expect(find.text('تسجيل الدخول'), findsOneWidget);
          expect(Session.isAuthenticated, isFalse);
          await tester.pumpWidget(const SizedBox());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/refresh/')) {
            refreshCalls++;
            return http.Response(
              jsonEncode({
                'access': 'renewed-access',
                'refresh': 'renewed-refresh',
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/logout/')) {
            return http.Response('', 204);
          }
          return http.Response('[]', 200);
        }),
      );
    },
  );

  testWidgets(
    'slow session restore draws a frame and offers retry on failure',
    (tester) async {
      savedSession();
      final response = Completer<http.Response>();
      await http.runWithClient(() async {
        await tester.pumpWidget(const CustomerApp());
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.text('الرئيسية'), findsNothing);
        response.complete(http.Response('', 503));
        await tester.pumpAndSettle();
        expect(find.text('إعادة المحاولة'), findsOneWidget);
        expect(Session.refreshToken, 'old-refresh');
        await tester.pumpWidget(const SizedBox());
      }, () => MockClient((request) => response.future));
    },
  );

  testWidgets('saved session survives a response slower than eight seconds', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    savedSession();
    final response = Completer<http.Response>();
    await http.runWithClient(() async {
      await tester.pumpWidget(const CustomerApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      expect(find.text('إعادة المحاولة'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      response.complete(http.Response(jsonEncode({'access': 'renewed-access', 'refresh': 'renewed-refresh'}), 200));
      await tester.pumpAndSettle();
      expect(find.text('الرئيسية'), findsOneWidget);
      expect(Session.refreshToken, 'renewed-refresh');
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) => request.url.path.endsWith('/refresh/') ? response.future : Future.value(http.Response('[]', 200))));
  });

  testWidgets('startup retry recovers after a temporary error', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    savedSession();
    var attempts = 0;
    await http.runWithClient(() async {
      await tester.pumpWidget(const CustomerApp());
      await tester.pumpAndSettle();
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(Session.refreshToken, 'old-refresh');
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pumpAndSettle();
      expect(find.text('الرئيسية'), findsOneWidget);
      expect(attempts, 2);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) async {
      if (!request.url.path.endsWith('/refresh/')) return http.Response('[]', 200);
      attempts++;
      if (attempts == 1) return http.Response('', 503);
      return http.Response(jsonEncode({'access': 'renewed-access', 'refresh': 'renewed-refresh'}), 200);
    }));
  });


  testWidgets('failed startup can return to login without deleting other settings', (tester) async {
    savedSession();
    await const FlutterSecureStorage().write(key: 'unrelated-setting', value: 'keep');
    await http.runWithClient(() async {
      await tester.pumpWidget(const CustomerApp());
      await tester.pumpAndSettle();
      expect(find.text('تسجيل الدخول مجددًا'), findsOneWidget);
      await tester.tap(find.text('تسجيل الدخول مجددًا'));
      await tester.pumpAndSettle();
      expect(Session.refreshToken, isNull);
      expect(find.text('تسجيل الدخول'), findsOneWidget);
      expect(Session.isAuthenticated, isFalse);
      expect(await const FlutterSecureStorage().read(key: 'refresh_token'), isNull);
      expect(await const FlutterSecureStorage().read(key: 'unrelated-setting'), 'keep');
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) async => http.Response('', 503)));
  });

}
