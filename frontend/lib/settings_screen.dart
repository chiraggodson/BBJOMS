import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'services/auth_service.dart';

class SettingsPage extends StatefulWidget {
  final bool? serverConnected;
  final String apiBaseUrl;
  final bool dailyChecklistEnabled;
  final ValueChanged<bool> onDailyChecklistChanged;
  final VoidCallback onCheckServer;
  final bool isAdministrator;

  const SettingsPage({
    super.key,
    required this.serverConnected,
    required this.apiBaseUrl,
    required this.dailyChecklistEnabled,
    required this.onDailyChecklistChanged,
    required this.onCheckServer,
    required this.isAdministrator,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Settings',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            const Text(
              'Manage your BBJOMS workspace, sign-in and preferences.',
              style: TextStyle(color: BBTheme.muted),
            ),
            const SizedBox(height: 15),
            TabBar(
              controller: _tabs,
              isScrollable: true,
              tabs: [
                const Tab(text: 'General', icon: Icon(Icons.tune)),
                Tab(
                  text: widget.isAdministrator ? 'Users' : 'My access',
                  icon: const Icon(Icons.people_outline),
                ),
              ],
            ),
          ],
        ),
      ),
      Expanded(
        child: TabBarView(
          controller: _tabs,
          children: [
            _GeneralSettings(
              serverConnected: widget.serverConnected,
              apiBaseUrl: widget.apiBaseUrl,
              dailyChecklistEnabled: widget.dailyChecklistEnabled,
              onDailyChecklistChanged: widget.onDailyChecklistChanged,
              onCheckServer: widget.onCheckServer,
            ),
            widget.isAdministrator
                ? const _UserManagement()
                : const _AccessSummary(),
          ],
        ),
      ),
    ],
  );
}

class _GeneralSettings extends StatelessWidget {
  final bool? serverConnected;
  final String apiBaseUrl;
  final bool dailyChecklistEnabled;
  final ValueChanged<bool> onDailyChecklistChanged;
  final VoidCallback onCheckServer;
  const _GeneralSettings({
    required this.serverConnected,
    required this.apiBaseUrl,
    required this.dailyChecklistEnabled,
    required this.onDailyChecklistChanged,
    required this.onCheckServer,
  });

  @override
  Widget build(BuildContext context) {
    final statusColor = serverConnected == true
        ? BBTheme.green
        : BBTheme.redLight;
    final statusText = serverConnected == null
        ? 'Checking connection'
        : serverConnected!
        ? 'Connected'
        : 'Offline';
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
      children: [
        _SettingsCard(
          title: 'Daily workflow',
          subtitle:
              'Choose whether the daily update checklist opens when BBJOMS starts.',
          icon: Icons.checklist,
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: dailyChecklistEnabled,
            onChanged: onDailyChecklistChanged,
            title: const Text('Show daily update checklist at startup'),
            subtitle: const Text('Yarn, production, and dispatch reminders'),
          ),
        ),
        const SizedBox(height: 14),
        _SettingsCard(
          title: 'System connection',
          subtitle: 'Live connection status for the BBJOMS backend.',
          icon: Icons.cloud_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.circle, size: 10, color: statusColor),
                  const SizedBox(width: 9),
                  Text(
                    statusText,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: onCheckServer,
                    icon: const Icon(Icons.refresh, size: 17),
                    label: const Text('Check now'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'API address',
                style: TextStyle(color: BBTheme.muted, fontSize: 12),
              ),
              const SizedBox(height: 4),
              SelectableText(
                apiBaseUrl,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const _SettingsCard(
          title: 'Workspace',
          subtitle: 'Current company and application information.',
          icon: Icons.business_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InfoRow(label: 'Company', value: 'B&B KnitFab'),
              SizedBox(height: 10),
              _InfoRow(label: 'Application', value: 'BBJOMS'),
            ],
          ),
        ),
      ],
    );
  }
}

class _UserManagement extends StatefulWidget {
  const _UserManagement();
  @override
  State<_UserManagement> createState() => _UserManagementState();
}

class _UserManagementState extends State<_UserManagement> {
  final AuthService _api = AuthService();
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _roles = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([_api.getUsers(), _api.getRoles()]);
      if (!mounted) return;
      setState(() {
        _users = results[0];
        _roles = results[1];
        _loading = false;
      });
    } catch (error) {
      if (mounted)
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
    }
  }

  Future<void> _edit({Map<String, dynamic>? user}) async {
    if (_roles.isEmpty) {
      _message('No user roles are available. Apply migration 018.');
      return;
    }
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _UserDialog(roles: _roles, user: user),
    );
    if (values == null) return;
    try {
      if (user == null) {
        await _api.createUser(values);
      } else {
        await _api.updateUser('${user['id']}', values);
      }
      await _load();
      _message(user == null ? 'User created.' : 'User updated.');
    } catch (error) {
      _message(error.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  Future<void> _toggleActive(Map<String, dynamic> user) async {
    final active = user['is_active'] == true;
    try {
      await _api.updateUser('${user['id']}', {'isActive': !active});
      await _load();
      _message(active ? 'User deactivated.' : 'User activated.');
    } catch (error) {
      _message(error.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  void _message(String value, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value),
        backgroundColor: isError ? BBTheme.redDark : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Users and roles',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Create accounts and assign access roles.',
                      style: TextStyle(color: BBTheme.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Refresh'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _roles.isEmpty ? null : () => _edit(),
                icon: const Icon(Icons.person_add_alt_1, size: 17),
                label: const Text('Add user'),
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: _ErrorPanel(message: _error!),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _users.isEmpty
              ? const Center(child: Text('No user accounts found.'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                  itemCount: _users.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final user = _users[index];
                    final roles = (user['roles'] as List? ?? const []).join(
                      ', ',
                    );
                    return Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: width < 650 ? 8 : 12,
                      ),
                      decoration: BoxDecoration(
                        color: BBTheme.panel,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: BBTheme.border),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: user['is_active'] == true
                                ? BBTheme.red
                                : BBTheme.black4,
                            child: Text(
                              '${user['display_name'] ?? '?'}'.isEmpty
                                  ? '?'
                                  : '${user['display_name']}'
                                        .substring(0, 1)
                                        .toUpperCase(),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${user['display_name']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '@${user['username']}  ·  $roles  ·  ${user['is_active'] == true ? 'Active' : 'Disabled'}',
                                  style: const TextStyle(
                                    color: BBTheme.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            onSelected: (value) {
                              if (value == 'edit') _edit(user: user);
                              if (value == 'toggle') _toggleActive(user);
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'edit',
                                child: Text('Edit user / role'),
                              ),
                              PopupMenuItem(
                                value: 'toggle',
                                child: Text(
                                  user['is_active'] == true
                                      ? 'Deactivate'
                                      : 'Activate',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _UserDialog extends StatefulWidget {
  final List<Map<String, dynamic>> roles;
  final Map<String, dynamic>? user;
  const _UserDialog({required this.roles, required this.user});
  @override
  State<_UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends State<_UserDialog> {
  late final TextEditingController _username = TextEditingController(
    text: '${widget.user?['username'] ?? ''}',
  );
  late final TextEditingController _display = TextEditingController(
    text: '${widget.user?['display_name'] ?? ''}',
  );
  final TextEditingController _password = TextEditingController();
  String? _roleId;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = '${widget.user?['role_id'] ?? ''}';
    _roleId = widget.roles.any((role) => '${role['id']}' == existing)
        ? existing
        : '${widget.roles.first['id']}';
  }

  @override
  void dispose() {
    _username.dispose();
    _display.dispose();
    _password.dispose();
    super.dispose();
  }

  void _save() {
    if (_display.text.trim().isEmpty ||
        _roleId == null ||
        (widget.user == null && _username.text.trim().isEmpty)) {
      setState(() => _error = 'Enter a name, username, and role.');
      return;
    }
    if (widget.user == null && _password.text.length < 10) {
      setState(() => _error = 'Password must contain at least 10 characters.');
      return;
    }
    if (_password.text.isNotEmpty && _password.text.length < 10) {
      setState(() => _error = 'Password must contain at least 10 characters.');
      return;
    }
    Navigator.pop(context, {
      if (widget.user == null) 'username': _username.text.trim(),
      'displayName': _display.text.trim(),
      'roleId': _roleId,
      if (_password.text.isNotEmpty) 'password': _password.text,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.user == null ? 'Add user' : 'Edit user'),
    content: SizedBox(
      width: 430,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.user == null)
              TextField(
                controller: _username,
                decoration: const InputDecoration(labelText: 'Username'),
              ),
            if (widget.user == null) const SizedBox(height: 12),
            TextField(
              controller: _display,
              decoration: const InputDecoration(labelText: 'Display name'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _roleId,
              decoration: const InputDecoration(labelText: 'Role'),
              items: widget.roles
                  .map(
                    (role) => DropdownMenuItem(
                      value: '${role['id']}',
                      child: Text('${role['name']}'),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _roleId = value),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: widget.user == null
                    ? 'Password (10+ characters)'
                    : 'New password (optional)',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _error!,
                  style: const TextStyle(color: BBTheme.redLight),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}

class _AccessSummary extends StatelessWidget {
  const _AccessSummary();
  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(28),
      child: Text(
        'User accounts and role assignments are managed by an Administrator.',
        textAlign: TextAlign.center,
        style: TextStyle(color: BBTheme.muted),
      ),
    ),
  );
}

class _SettingsCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;
  const _SettingsCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: BBTheme.panel,
      border: Border.all(color: BBTheme.border),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: BBTheme.redLight),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(color: BBTheme.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        child,
      ],
    ),
  );
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRow({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 110,
        child: Text(label, style: const TextStyle(color: BBTheme.muted)),
      ),
      Expanded(
        child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    ],
  );
}

class _ErrorPanel extends StatelessWidget {
  final String message;
  const _ErrorPanel({required this.message});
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
