import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_config.dart';
import 'app_theme.dart';
import 'services/api_http.dart';
import 'services/auth_session.dart';

class MyTasksPage extends StatefulWidget {
  const MyTasksPage({super.key});

  @override
  State<MyTasksPage> createState() => _MyTasksPageState();
}

class _MyTasksPageState extends State<MyTasksPage> {
  List<Map<String, dynamic>> _tasks = [];
  List<Map<String, dynamic>> _users = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final response = await ApiHttp.get(Uri.parse('${AppConfig.apiBaseUrl}/tasks'));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200 || data['success'] != true) {
        throw Exception(data['error'] ?? 'Could not load tasks.');
      }
      final tasks = (data['tasks'] as List? ?? const [])
          .map((item) => Map<String, dynamic>.from(item as Map)).toList();
      var users = <Map<String, dynamic>>[];
      if (AuthSession.isAdministrator) {
        final usersResponse = await ApiHttp.get(Uri.parse('${AppConfig.apiBaseUrl}/admin/users'));
        final usersData = jsonDecode(usersResponse.body) as Map<String, dynamic>;
        if (usersResponse.statusCode == 200 && usersData['success'] == true) {
          users = (usersData['users'] as List? ?? const [])
              .where((item) => item['is_active'] == true)
              .map((item) => Map<String, dynamic>.from(item as Map)).toList();
        }
      }
      if (mounted) setState(() { _tasks = tasks; _users = users; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _error = error.toString().replaceFirst('Exception: ', ''); _loading = false; });
    }
  }

  Future<void> _createTask({required String title, required String description, required String? assignedTo, required DateTime? dueDate}) async {
    setState(() => _saving = true);
    try {
      final response = await ApiHttp.post(
        Uri.parse('${AppConfig.apiBaseUrl}/tasks'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'title': title.trim(),
          'description': description.trim(),
          if (assignedTo != null) 'assignedTo': assignedTo,
          if (dueDate != null) 'dueDate': '${dueDate.year.toString().padLeft(4, '0')}-${dueDate.month.toString().padLeft(2, '0')}-${dueDate.day.toString().padLeft(2, '0')}',
        }),
      );
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 201 || data['success'] != true) throw Exception(data['error'] ?? 'Could not add task.');
      if (mounted) Navigator.pop(context);
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setStatus(Map<String, dynamic> task, bool complete) async {
    try {
      final response = await ApiHttp.patch(
        Uri.parse('${AppConfig.apiBaseUrl}/tasks/${task['id']}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'status': complete ? 'completed' : 'pending'}),
      );
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200 || data['success'] != true) throw Exception(data['error'] ?? 'Could not update task.');
      await _load();
    } catch (error) { _message(error.toString().replaceFirst('Exception: ', '')); }
  }

  Future<void> _delete(Map<String, dynamic> task) async {
    try {
      final response = await ApiHttp.delete(Uri.parse('${AppConfig.apiBaseUrl}/tasks/${task['id']}'));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200 || data['success'] != true) throw Exception(data['error'] ?? 'Could not delete task.');
      await _load();
    } catch (error) { _message(error.toString().replaceFirst('Exception: ', '')); }
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showAddTask() async {
    final title = TextEditingController();
    final description = TextEditingController();
    DateTime? dueDate;
    String? assignedTo;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        title: Text(AuthSession.isAdministrator ? 'Add a task' : 'Add my task'),
        content: SizedBox(width: 440, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, autofocus: true, maxLength: 200, decoration: const InputDecoration(labelText: 'Task', hintText: 'What needs to be done?')),
          const SizedBox(height: 10),
          TextField(controller: description, maxLines: 3, maxLength: 2000, decoration: const InputDecoration(labelText: 'Details (optional)')),
          if (AuthSession.isAdministrator) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String?>(
              value: assignedTo,
              decoration: const InputDecoration(labelText: 'Assign to'),
              items: [const DropdownMenuItem<String?>(value: null, child: Text('Myself')), ..._users.map((user) => DropdownMenuItem<String?>(value: '${user['id']}', child: Text('${user['display_name']}')))],
              onChanged: (value) => setDialogState(() => assignedTo = value),
            ),
          ],
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
            onPressed: () async {
              final picked = await showDatePicker(context: context, initialDate: dueDate ?? DateTime.now(), firstDate: DateTime.now().subtract(const Duration(days: 3650)), lastDate: DateTime.now().add(const Duration(days: 3650)));
              if (picked != null) setDialogState(() => dueDate = picked);
            },
            icon: const Icon(Icons.calendar_today_outlined, size: 17),
            label: Text(dueDate == null ? 'Add due date' : 'Due ${_date(dueDate!.toIso8601String())}'),
          )),
        ]))),
        actions: [
          TextButton(onPressed: _saving ? null : () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: _saving ? null : () {
            if (title.text.trim().isEmpty) { _message('Enter a task title.'); return; }
            _createTask(title: title.text, description: description.text, assignedTo: assignedTo, dueDate: dueDate);
          }, child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Add task')),
        ],
      )),
    );
    title.dispose();
    description.dispose();
  }

  String _date(dynamic value) {
    if (value == null) return '';
    final text = '$value';
    final parsed = DateTime.tryParse(text);
    if (parsed == null) return text;
    return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
  }

  @override
  Widget build(BuildContext context) {
    final openCount = _tasks.where((task) => task['status'] != 'completed').length;
    return Scaffold(
      backgroundColor: BBTheme.canvas,
      body: SafeArea(child: Padding(padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LayoutBuilder(builder: (context, constraints) {
          final heading = Row(children: [
            const Icon(Icons.checklist, color: BBTheme.redLight, size: 28),
            const SizedBox(width: 10),
            const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('My Tasks', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)), Text('Your personal and assigned to dos', style: TextStyle(color: BBTheme.muted))])),
          ]);
          final actions = Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(onPressed: _load, tooltip: 'Refresh', icon: const Icon(Icons.refresh)),
            const SizedBox(width: 8),
            FilledButton.icon(onPressed: _saving ? null : _showAddTask, icon: const Icon(Icons.add), label: const Text('Add task')),
          ]);
          if (constraints.maxWidth < 520) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              heading,
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerRight, child: actions),
            ]);
          }
          return Row(children: [Expanded(child: heading), const SizedBox(width: 12), actions]);
        }),
        const SizedBox(height: 20),
        Text('$openCount open · ${_tasks.length - openCount} completed', style: const TextStyle(color: BBTheme.muted)),
        const SizedBox(height: 12),
        Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
            ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_error!, style: const TextStyle(color: BBTheme.redLight)), const SizedBox(height: 12), OutlinedButton(onPressed: _load, child: const Text('Try again'))]))
            : _tasks.isEmpty
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.task_alt, size: 48, color: BBTheme.muted), const SizedBox(height: 12), const Text('You’re all caught up', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)), const SizedBox(height: 5), const Text('Add your own task or wait for an assignment.', style: TextStyle(color: BBTheme.muted))]))
              : ListView.separated(itemCount: _tasks.length, separatorBuilder: (_, __) => const SizedBox(height: 8), itemBuilder: (context, index) {
                  final task = _tasks[index];
                  final done = task['status'] == 'completed';
                  final dueDate = _date(task['due_date']);
                  return Card(color: BBTheme.black2, child: ListTile(
                    leading: Checkbox(value: done, onChanged: (value) => _setStatus(task, value == true)),
                    title: Text('${task['title']}', style: TextStyle(fontWeight: FontWeight.w700, decoration: done ? TextDecoration.lineThrough : null, color: done ? BBTheme.muted : null)),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if ('${task['description'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${task['description']}', style: const TextStyle(color: BBTheme.muted))),
                      Padding(padding: const EdgeInsets.only(top: 6), child: Text([if (task['created_by'] != task['assigned_to']) 'Assigned by ${task['created_by_name'] ?? 'Administrator'}', if (dueDate.isNotEmpty) 'Due $dueDate'].join(' · ').isEmpty ? 'Personal task' : [if (task['created_by'] != task['assigned_to']) 'Assigned by ${task['created_by_name'] ?? 'Administrator'}', if (dueDate.isNotEmpty) 'Due $dueDate'].join(' · '), style: const TextStyle(color: BBTheme.muted, fontSize: 12))),
                    ]),
                    trailing: IconButton(onPressed: () => _delete(task), tooltip: 'Delete task', icon: const Icon(Icons.delete_outline, color: BBTheme.muted)),
                  ));
                })),
      ]))),
    );
  }
}

