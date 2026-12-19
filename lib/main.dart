import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'pages/auth_page.dart';
import 'pages/customer_home_page.dart' deferred as home;
import 'session.dart';
import 'app_theme.dart';
import 'app_config.dart';

const String baseUrl = AppConfig.apiBaseUrl;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CustomerApp());
}

class CustomerApp extends StatefulWidget {
  const CustomerApp({super.key});
  @override
  State<CustomerApp> createState() => _CustomerAppState();
}

class _CustomerAppState extends State<CustomerApp> {
  late Future<void> _sessionLoad;
  Future<void>? _homeLibraryLoad;

  @override
  void initState() {
    super.initState();
    _sessionLoad = Session.restore(retryOnTemporaryFailure: true);
    Session.onUnauthorized = () async {
      if (mounted) setState(() {});
    };
  }

  @override
  void dispose() {
    Session.onUnauthorized = null;
    super.dispose();
  }

  Future<void> _logout() async {
    try {
      await http
          .post(
            Uri.parse('$baseUrl/api/auth/logout/'),
            headers: Session.authHeaders,
            body: Session.logoutBody,
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
    await Session.clear();
    if (mounted) setState(() {});
  }

  Future<void> _restartSignIn(BuildContext context) async {
    try {
      // Remove only this device's authentication keys, never account data.
      await Session.clear();
      if (mounted) setState(() => _sessionLoad = Future<void>.value());
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر إعادة تسجيل الدخول. تحقق من السماح بتخزين بيانات الموقع.')),
        );
      }
    }
  }

  Widget _loading({
    String? error,
    VoidCallback? retry,
    VoidCallback? signIn,
  }) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (error == null)
              const CircularProgressIndicator()
            else ...[
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: retry,
                child: const Text('إعادة المحاولة'),
              ),
              if (signIn != null)
                TextButton(
                  onPressed: signIn,
                  child: const Text('تسجيل الدخول مجددًا'),
                ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _authenticatedHome() => FutureBuilder<void>(
    // Cache the Future so rebuilds don't restart the loading transition.
    future: _homeLibraryLoad ??= home.loadLibrary(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _loading(
          error: 'تعذر تحميل الصفحة. تحقق من الاتصال وحاول مجددًا.',
          retry: () => setState(() => _homeLibraryLoad = home.loadLibrary()),
        );
      }
      if (snapshot.connectionState != ConnectionState.done) return _loading();
      return home.CustomerHomePage(baseUrl: baseUrl, onLogout: _logout);
    },
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Code Care',
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    home: FutureBuilder<void>(
      future: _sessionLoad,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _loading(
            error: 'تعذر استعادة تسجيل الدخول. أعد المحاولة، أو سجّل الدخول مجددًا.',
            signIn: () => _restartSignIn(context),
            retry: () => setState(() {
              _sessionLoad = Session.restore(retryOnTemporaryFailure: true);
            }),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) return _loading();
        return Session.isAuthenticated
            ? _authenticatedHome()
            : AuthPage(
                baseUrl: baseUrl,
                onAuthenticated: () => setState(() {}),
              );
      },
    ),
  );
}
