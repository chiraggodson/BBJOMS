import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'main.dart';
import 'services/auth_service.dart';
import 'services/auth_session.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final AuthService _auth = AuthService();
  final _username = TextEditingController();
  final _password = TextEditingController();
  Map<String, dynamic>? _loginData;
  String? _error;
  bool _needsAdminSetup = false;
  bool _busy = false;
  bool _signedIn = false;

  @override
  void initState() {
    super.initState();
    _loadSetupStatus();
  }

  Future<void> _loadSetupStatus() async {
    try {
      final needed = await _auth.needsAdminSetup();
      if (mounted) setState(() => _needsAdminSetup = needed);
    } catch (_) {}
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await _auth.login(
        username: _username.text,
        password: _password.text,
      );
      if (!mounted) return;
      final years = data['financialYears'] as List? ?? const [];
      if (years.isEmpty) {
        AuthSession.clear();
        throw Exception(
          'There are no financial years for this company. Ask an administrator to add one before signing in.',
        );
      }
      setState(() => _loginData = data);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _selectYear(String id) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _auth.selectFinancialYear(id);
      if (mounted) setState(() => _signedIn = true);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    await _auth.logout();
    if (mounted)
      setState(() {
        _signedIn = false;
        _loginData = null;
        _password.clear();
        _error = null;
      });
  }

  @override
  Widget build(BuildContext context) {
    if (_signedIn) {
      return BBJOMSShell(
        key: ValueKey(AuthSession.user['id']),
        financialYearName: AuthSession.financialYearName ?? '',
        onLogout: _logout,
      );
    }
    final data = _loginData;
    return Scaffold(
      backgroundColor: BBTheme.canvas,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 470),
            child: Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: BBTheme.panel,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: BBTheme.border),
              ),
              child: data == null ? _loginForm() : _yearForm(data),
            ),
          ),
        ),
      ),
    );
  }

  Widget _loginForm() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Icon(Icons.factory_outlined, color: BBTheme.redLight, size: 48),
      const SizedBox(height: 12),
      const Text(
        'B&B KnitFab',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 4),
      const Text(
        'Sign in to BBJOMS',
        textAlign: TextAlign.center,
        style: TextStyle(color: BBTheme.muted),
      ),
      const SizedBox(height: 26),
      TextField(
        controller: _username,
        textInputAction: TextInputAction.next,
        autocorrect: false,
        decoration: const InputDecoration(
          labelText: 'Username',
          prefixIcon: Icon(Icons.person_outline),
        ),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _password,
        obscureText: true,
        onSubmitted: (_) => _busy ? null : _login(),
        decoration: const InputDecoration(
          labelText: 'Password',
          prefixIcon: Icon(Icons.lock_outline),
        ),
      ),
      if (_needsAdminSetup) ...[
        const SizedBox(height: 14),
        const _ErrorText(
          'Administrator setup is required. Set BOOTSTRAP_ADMIN_USERNAME and BOOTSTRAP_ADMIN_PASSWORD in backend .env, then restart the server.',
        ),
      ],
      if (_error != null) ...[const SizedBox(height: 14), _ErrorText(_error!)],
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _busy ? null : _login,
        child: _busy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Sign in'),
      ),
    ],
  );

  Widget _yearForm(Map<String, dynamic> data) {
    final years = (data['financialYears'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final user = Map<String, dynamic>.from(data['user'] as Map);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(
          Icons.calendar_month_outlined,
          color: BBTheme.redLight,
          size: 44,
        ),
        const SizedBox(height: 12),
        Text(
          'Welcome, ${user['displayName'] ?? user['username']}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Choose the financial year to open.',
          textAlign: TextAlign.center,
          style: TextStyle(color: BBTheme.muted),
        ),
        const SizedBox(height: 20),
        for (final year in years)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: OutlinedButton(
              onPressed: _busy ? null : () => _selectYear('${year['id']}'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.event_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${year['name'] ?? year['code']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${year['start_date']}  –  ${year['end_date']}',
                          style: const TextStyle(
                            color: BBTheme.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (year['is_current'] == true)
                    const Chip(
                      label: Text('Current', style: TextStyle(fontSize: 11)),
                    ),
                  if (year['is_closed'] == true)
                    const Chip(
                      label: Text('Closed', style: TextStyle(fontSize: 11)),
                    ),
                ],
              ),
            ),
          ),
        if (_error != null) ...[const SizedBox(height: 8), _ErrorText(_error!)],
        if (_busy)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: CircularProgressIndicator(),
            ),
          ),
        TextButton(
          onPressed: _busy
              ? null
              : () {
                  AuthSession.clear();
                  setState(() {
                    _loginData = null;
                    _error = null;
                  });
                },
          child: const Text('Sign in with a different account'),
        ),
      ],
    );
  }
}

class _ErrorText extends StatelessWidget {
  final String message;
  const _ErrorText(this.message);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0x24C62828),
      borderRadius: BorderRadius.circular(7),
    ),
    child: Text(message, style: const TextStyle(color: BBTheme.redLight)),
  );
}
