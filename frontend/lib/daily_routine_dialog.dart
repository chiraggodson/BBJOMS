import 'package:flutter/material.dart';

import 'app_theme.dart';

class DailyRoutineDialog extends StatelessWidget {
  final ValueChanged<int> onOpenModule;

  const DailyRoutineDialog({super.key, required this.onOpenModule});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final date =
        '${now.day.toString().padLeft(2, '0')}/'
        '${now.month.toString().padLeft(2, '0')}/${now.year}';

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
      title: Row(
        children: [
          const Icon(Icons.wb_sunny_outlined, color: BBTheme.redLight),
          const SizedBox(width: 10),
          const Expanded(child: Text('Daily factory updates')),
          Text(
            date,
            style: const TextStyle(color: BBTheme.muted, fontSize: 12),
          ),
        ],
      ),
      content: SizedBox(
        width: 540,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Please review today’s yarn, production, and dispatch activity.',
              style: TextStyle(color: BBTheme.muted),
            ),
            const SizedBox(height: 18),
            _RoutineStep(
              number: '1',
              title: 'Update yarn',
              detail: 'Record yarn received and review available stock.',
              button: 'Open Yarn',
              icon: Icons.inventory_2_outlined,
              onTap: () => onOpenModule(2),
            ),
            const SizedBox(height: 10),
            _RoutineStep(
              number: '2',
              title: 'Add production',
              detail: 'Enter today’s fabric production and roll details.',
              button: 'Open Production',
              icon: Icons.precision_manufacturing_outlined,
              onTap: () => onOpenModule(5),
            ),
            const SizedBox(height: 10),
            _RoutineStep(
              number: '3',
              title: 'Dispatch finished fabric',
              detail:
                  'Check produced fabric waiting to be sent and create dispatch challans.',
              button: 'Open Dispatch',
              icon: Icons.local_shipping_outlined,
              onTap: () => onOpenModule(10),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Remind me later'),
        ),
        FilledButton.icon(
          onPressed: () => onOpenModule(2),
          icon: const Icon(Icons.play_arrow),
          label: const Text('Start daily updates'),
        ),
      ],
    );
  }
}

class _RoutineStep extends StatelessWidget {
  final String number;
  final String title;
  final String detail;
  final String button;
  final IconData icon;
  final VoidCallback onTap;

  const _RoutineStep({
    required this.number,
    required this.title,
    required this.detail,
    required this.button,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 460;
      final description = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(
            detail,
            style: const TextStyle(color: BBTheme.muted, fontSize: 12),
          ),
        ],
      );
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: BBTheme.black3,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: BBTheme.border),
        ),
        child: compact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: const Color(0x24C62828),
                        child: Text(
                          number,
                          style: const TextStyle(color: BBTheme.redLight),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Icon(icon, size: 20, color: BBTheme.muted),
                      const SizedBox(width: 10),
                      Expanded(child: description),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: onTap,
                      child: Text(button),
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: const Color(0x24C62828),
                    child: Text(
                      number,
                      style: const TextStyle(color: BBTheme.redLight),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(icon, size: 20, color: BBTheme.muted),
                  const SizedBox(width: 10),
                  Expanded(child: description),
                  const SizedBox(width: 8),
                  OutlinedButton(onPressed: onTap, child: Text(button)),
                ],
              ),
      );
    },
  );
}
