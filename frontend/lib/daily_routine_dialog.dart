import 'package:flutter/material.dart';

import 'app_theme.dart';

class DailyRoutineDialog extends StatelessWidget {
  final ValueChanged<int> onOpenModule;

  const DailyRoutineDialog({super.key, required this.onOpenModule});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final screen = MediaQuery.sizeOf(context);
    final narrow = screen.width < 460;
    final date =
        '${now.day.toString().padLeft(2, '0')}/'
        '${now.month.toString().padLeft(2, '0')}/${now.year}';
    final title = Row(
      children: [
        const Icon(Icons.wb_sunny_outlined, color: BBTheme.redLight),
        const SizedBox(width: 10),
        const Expanded(child: Text('Daily factory updates')),
      ],
    );
    final actions = Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 4,
      children: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(narrow ? 'Later' : 'Remind me later'),
        ),
        FilledButton.icon(
          onPressed: () => onOpenModule(2),
          icon: const Icon(Icons.play_arrow),
          label: Text(narrow ? 'Start updates' : 'Start daily updates'),
        ),
      ],
    );

    return Dialog(
      backgroundColor: BBTheme.panel,
      insetPadding: EdgeInsets.symmetric(
        horizontal: narrow ? 16 : 40,
        vertical: 20,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: BBTheme.border),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 600,
          maxHeight: screen.height - 40,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                narrow ? 18 : 24,
                narrow ? 14 : 22,
                narrow ? 18 : 24,
                10,
              ),
              child: narrow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            date,
                            style: const TextStyle(
                              color: BBTheme.muted,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: title),
                        Text(
                          date,
                          style: const TextStyle(
                            color: BBTheme.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
            ),
            const Divider(height: 1),
            Flexible(
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                padding: EdgeInsets.all(narrow ? 16 : 24),
                child: SizedBox(
                  width: narrow ? 360 : 540,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Please review today’s yarn, production, and dispatch activity.',
                        style: TextStyle(color: BBTheme.muted),
                      ),
                      const SizedBox(height: 16),
                      _RoutineStep(
                        number: '1',
                        title: 'Update yarn',
                        detail:
                            'Record yarn received and review available stock.',
                        button: 'Open Yarn',
                        icon: Icons.inventory_2_outlined,
                        onTap: () => onOpenModule(2),
                      ),
                      const SizedBox(height: 10),
                      _RoutineStep(
                        number: '2',
                        title: 'Add production',
                        detail:
                            'Enter today’s fabric production and roll details.',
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
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, narrow ? 12 : 20),
              child: actions,
            ),
          ],
        ),
      ),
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
        padding: EdgeInsets.all(compact ? 12 : 14),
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
                      const SizedBox(width: 10),
                      Icon(icon, size: 20, color: BBTheme.muted),
                      const SizedBox(width: 8),
                      Expanded(child: description),
                    ],
                  ),
                  const SizedBox(height: 6),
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
