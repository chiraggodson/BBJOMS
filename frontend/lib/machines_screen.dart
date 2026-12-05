import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'widgets/app_widgets.dart';
import 'services/api_service.dart';
import 'add_machine_page.dart';

const _bg = BBTheme.canvas;
const _panel = BBTheme.panel;
const _panel2 = BBTheme.black3;
const _border = BBTheme.border;
const _muted = BBTheme.muted;
const _accent = BBTheme.red;

const _machineStatuses = <String>[
  'IDLE',
  'RUNNING',
  'PAUSED',
  'MAINTENANCE',
  'OFFLINE',
];

enum _MachineDetailsAction { edit, statusChanged }

String _canonicalMachineStatus(String status) {
  final normalized = status.trim().toUpperCase();
  if (normalized == 'STOPPED' || normalized == 'STOP') return 'OFFLINE';
  if (normalized == 'AVAILABLE') return 'IDLE';
  return _machineStatuses.contains(normalized) ? normalized : 'IDLE';
}

bool _isSinkerType(String type) =>
    type == 'SINKER' || type == 'SINKER_JACQ';

String _machineTypeLabel(String type) => switch (type) {
      'INTERLOCK' => 'Interlock',
      'SINKER' => 'Sinker',
      'INTERLOCK_JACQ' => 'Interlock Jacq.',
      'SINKER_JACQ' => 'Sinker Jacq.',
      _ => 'Unclassified',
    };

String _machineStatusLabel(String status) => switch (status) {
      'IDLE' => 'Idle',
      'RUNNING' => 'Running',
      'PAUSED' => 'Paused',
      'MAINTENANCE' => 'Maintenance',
      'OFFLINE' => 'Offline',
      _ => status,
    };

class _Card extends StatelessWidget {
  final String title;
  final String? action;
  final Widget child;

  const _Card({
    required this.title,
    required this.child,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (action != null)
                Text(
                  action!,
                  style: const TextStyle(
                    color: _accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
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
}

class _Stat extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _Stat(this.title, this.value, this.icon);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              color: _accent,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Status extends StatelessWidget {
  final String text;

  const _Status(this.text);

  @override
  Widget build(BuildContext context) {
    final normalized = text.trim().toLowerCase();

    Color c = _muted;

    if (normalized == 'running' ||
        normalized == 'open' ||
        normalized == 'available') {
      c = BBTheme.green;
    } else if (normalized == 'yarn needed' ||
        normalized == 'low stock' ||
        normalized == 'error' ||
        normalized == 'offline' ||
        normalized == 'stopped') {
      c = const Color(0xFFF87171);
    } else if (normalized == 'paused' ||
        normalized == 'pending' ||
        normalized == 'idle' ||
        normalized == 'maintenance') {
      c = const Color(0xFFFBBF24);
    } else if (normalized == 'closed' ||
        normalized == 'complete' ||
        normalized == 'completed') {
      c = const Color(0xFFA78BFA);
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: c.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text.trim().isEmpty ? 'Unknown' : text,
        style: TextStyle(
          color: c,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

InputBorder _inputBorder({
  Color color = BBTheme.border,
}) {
  return OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: BorderSide(color: color),
  );
}

String _formatNumber(double value) {
  if (value == value.roundToDouble()) {
    return value.toStringAsFixed(0);
  }

  return value.toStringAsFixed(2);
}

class MachinesPage extends StatefulWidget {
  const MachinesPage({super.key});

  @override
  State<MachinesPage> createState() => _MachinesPageState();
}

class _MachinesPageState extends State<MachinesPage> {
  final ApiService _apiService = ApiService();
  final TextEditingController _searchController =
      TextEditingController();

  List<Machine> _machines = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMachines();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMachines() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final machines = await _apiService.getMachines();

      if (!mounted) return;

      // Keep machine numbers in natural numeric order:
      // 1, 2, 3, ... 9, 10, 11, ...
      // This also protects the UI if the API/database ever returns
      // the records in a different order.
      final sortedMachines = [...machines];
      sortedMachines.sort((a, b) {
        final aNo = int.tryParse(a.machineNo.trim());
        final bNo = int.tryParse(b.machineNo.trim());

        if (aNo != null && bNo != null) {
          final result = aNo.compareTo(bNo);
          if (result != 0) return result;
        } else if (aNo != null) {
          return -1;
        } else if (bNo != null) {
          return 1;
        }

        return a.machineNo.trim().toLowerCase().compareTo(
              b.machineNo.trim().toLowerCase(),
            );
      });

      setState(() {
        _machines = sortedMachines;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  List<Machine> get _filteredMachines {
    final query = _searchController.text.trim().toLowerCase();

    if (query.isEmpty) {
      return _machines;
    }

    return _machines.where((machine) {
      return machine.machineNo.toLowerCase().contains(query) ||
          machine.machineName.toLowerCase().contains(query) ||
          machine.machineType.toLowerCase().contains(query) ||
          machine.designNo.toLowerCase().contains(query) ||
          machine.currentProductions.any((production) =>
              production.jobNo.toLowerCase().contains(query) ||
              production.fabricName.toLowerCase().contains(query)) ||
          machine.status.toLowerCase().contains(query) ||
          machine.rpm.toString().contains(query) ||
          machine.counter.toString().contains(query) ||
          machine.rollSize.toString().contains(query) ||
          machine.kgPerHour.toString().contains(query);
    }).toList();
  }

  int _statusCount(String status) {
    final target = status.toLowerCase();

    return _machines.where((machine) {
      return machine.status.trim().toLowerCase() == target;
    }).length;
  }

  int get _idleCount {
    return _machines.where((machine) {
      final status = machine.status.trim().toLowerCase();

      return status == 'idle';
    }).length;
  }

  Future<void> _showMachineDetails(Machine machine) async {
    final action = await showDialog<_MachineDetailsAction>(
      context: context,
      builder: (_) => _MachineDetails(
        machine: machine,
        onChangeStatus: _changeMachineStatus,
      ),
    );

    if (!mounted) return;

    if (action == _MachineDetailsAction.edit) {
      final result = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => AddMachinePage(machine: machine),
        ),
      );
      if (result == true && mounted) await _loadMachines();
    } else if (action == _MachineDetailsAction.statusChanged) {
      await _loadMachines();
    }
  }

  Future<bool> _changeMachineStatus(Machine machine) async {
    final currentStatus = _canonicalMachineStatus(machine.status);
    var selectedStatus = currentStatus;

    final status = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: _panel,
          title: Text('Update ${machine.machineNo} status'),
          content: DropdownButtonFormField<String>(
            value: selectedStatus,
            decoration: const InputDecoration(labelText: 'Machine status'),
            dropdownColor: _panel,
            items: _machineStatuses
                .map(
                  (value) => DropdownMenuItem(
                    value: value,
                    child: Text(_machineStatusLabel(value)),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) {
                setDialogState(() => selectedStatus = value);
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(dialogContext).pop(selectedStatus),
              icon: const Icon(Icons.save_outlined, size: 17),
              label: const Text('Save status'),
            ),
          ],
        ),
      ),
    );

    if (status == null || status == currentStatus) return false;

    try {
      await _apiService.updateMachineStatus(id: machine.id, status: status);
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${machine.machineNo} set to ${_machineStatusLabel(status)}.')),
      );
      return true;
    } catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          duration: const Duration(seconds: 5),
        ),
      );
      return false;
    }
  }
  @override
  Widget build(BuildContext context) {
    final machines = _filteredMachines;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BBPageHeader(
            title: 'Machines',
            subtitle: 'Machine master, status and production information',
            actions: [
              FilledButton.icon(
                onPressed: _loading ? null : () async {
                  final result = await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AddMachinePage()));
                  if (result != null && mounted) await _loadMachines();
                },
                icon: const Icon(Icons.add),
                label: const Text('Add machine'),
              ),
              IconButton(onPressed: _loading ? null : _loadMachines, tooltip: 'Refresh', icon: const Icon(Icons.refresh)),
            ],
          ),
          const SizedBox(height: 24),
          LayoutBuilder(
            builder: (_, constraints) {
              final stats = [
                _Stat(
                  'Total',
                  _machines.length.toString(),
                  Icons.precision_manufacturing_outlined,
                ),
                _Stat(
                  'Running',
                  _statusCount('running').toString(),
                  Icons.play_circle_outline,
                ),
                _Stat(
                  'Idle',
                  _idleCount.toString(),
                  Icons.pause_circle_outline,
                ),
                _Stat(
                  'Maintenance',
                  _statusCount('maintenance').toString(),
                  Icons.build_outlined,
                ),
              ];

              if (constraints.maxWidth < 760) {
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: stats
                      .map(
                        (stat) => SizedBox(
                          width: (constraints.maxWidth - 12) / 2,
                          child: stat,
                        ),
                      )
                      .toList(),
                );
              }

              return Row(
                children: [
                  for (int i = 0; i < stats.length; i++) ...[
                    Expanded(child: stats[i]),
                    if (i != stats.length - 1)
                      const SizedBox(width: 12),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          _Card(
            title: 'Machine Register',
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText:
                        'Search machine name/number, type, job, status or RPM...',
                    prefixIcon: const Icon(
                      Icons.search,
                      size: 20,
                    ),
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(
                              Icons.clear,
                              size: 18,
                            ),
                          ),
                    filled: true,
                    fillColor: _panel2,
                    border: _inputBorder(),
                    enabledBorder: _inputBorder(),
                    focusedBorder: _inputBorder(
                      color: _accent,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(50),
                    child: CircularProgressIndicator(
                      color: _accent,
                    ),
                  )
                else if (_error != null)
                  _ErrorState(
                    message: _error!,
                    onRetry: _loadMachines,
                  )
                else if (machines.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Text(
                      'No machines found.',
                      style: TextStyle(
                        color: _muted,
                        fontSize: 13,
                      ),
                    ),
                  )
                else
                  _MachineRegister(
                    machines: machines,
                    onOpen: _showMachineDetails,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MachineRegister extends StatelessWidget {
  final List<Machine> machines;
  final void Function(Machine machine) onOpen;

  const _MachineRegister({
    required this.machines,
    required this.onOpen,
  });

  String _value(double? value) => value == null ? '—' : _formatNumber(value);

  Widget _currentProduction(Machine machine, {bool compact = false}) {
    if (machine.currentProductions.isEmpty) {
      return const Text('No active job', style: TextStyle(color: _muted, fontSize: 11));
    }
    final current = machine.currentProductions.first;
    final more = machine.currentProductions.length > 1
        ? ' +${machine.currentProductions.length - 1} more'
        : '';
    return Text(
      '${current.jobNo} • ${current.fabricName.isEmpty ? current.partyName : current.fabricName}$more',
      maxLines: compact ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        if (constraints.maxWidth < 760) {
          return Column(
            children: machines.map((machine) {
              final current = machine.currentProductions.isEmpty
                  ? null
                  : machine.currentProductions.first;
              return InkWell(
                onTap: () => onOpen(machine),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: Color(0xFF1D2933))),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(child: Text('${machine.machineNo}  ${machine.machineName}'.trim(),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                        _Status(machine.status),
                        const Icon(Icons.chevron_right, color: _muted),
                      ]),
                      const SizedBox(height: 6),
                      Text('${_machineTypeLabel(machine.machineType)} • Feeders ${machine.feederCount} • Dial ${_value(machine.dial)} • Cylinder ${_value(machine.cylinder)} • Dial needles ${machine.dialNeedleCount} (${machine.dialNeedleName.isEmpty ? '—' : machine.dialNeedleName}) • Cylinder needles ${machine.cylinderNeedleCount} (${machine.cylinderNeedleName.isEmpty ? '—' : machine.cylinderNeedleName})',
                          style: const TextStyle(color: _muted, fontSize: 11)),
                      if (machine.machineType.endsWith('_JACQ')) ...[
                        const SizedBox(height: 4),
                        Text('Design: ${machine.designNo.isEmpty ? 'Not assigned' : machine.designNo}',
                            style: TextStyle(color: machine.designNo.isEmpty ? Colors.orangeAccent : _muted, fontSize: 11)),
                      ],
                      const SizedBox(height: 4),
                      Text('IR ${machine.irCount} • SFT ${machine.sftCount} • MER ${machine.merCount} • Adjustments ${machine.adjustmentCount}',
                          style: const TextStyle(color: _muted, fontSize: 11)),
                      const SizedBox(height: 6),
                      _currentProduction(machine, compact: true),
                      if (current != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text('Dia ${_value(current.diameter)} • GSM ${_value(current.gsm)} • SL ${_value(current.stitchLength)}',
                              style: const TextStyle(color: _muted, fontSize: 11)),
                        ),
                    ],
                  ),
                ),
              );
            }).toList(),
          );
        }

        const header = TextStyle(color: _muted, fontSize: 11, fontWeight: FontWeight.w700);
        Widget cell(String value, {double width = 86, bool strong = false}) => SizedBox(
          width: width,
          child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, fontWeight: strong ? FontWeight.w700 : FontWeight.w400)),
        );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowColor: WidgetStatePropertyAll(_panel2),
            headingRowHeight: 44,
            dataRowMinHeight: 52,
            dataRowMaxHeight: 68,
            horizontalMargin: 12,
            columnSpacing: 14,
            columns: const [
              DataColumn(label: SizedBox(width: 75, child: Text('Machine No.', style: header))),
              DataColumn(label: SizedBox(width: 150, child: Text('Machine Name', style: header))),
              DataColumn(label: SizedBox(width: 88, child: Text('Type', style: header))),
              DataColumn(label: SizedBox(width: 72, child: Text('Feeders', style: header))),
              DataColumn(label: SizedBox(width: 60, child: Text('Dial', style: header))),
              DataColumn(label: SizedBox(width: 72, child: Text('Cylinder', style: header))),
              DataColumn(label: SizedBox(width: 150, child: Text('Dial Needles', style: header))),
              DataColumn(label: SizedBox(width: 150, child: Text('Cylinder Needles', style: header))),
              DataColumn(label: SizedBox(width: 42, child: Text('IRs', style: header))),
              DataColumn(label: SizedBox(width: 42, child: Text('SFTs', style: header))),
              DataColumn(label: SizedBox(width: 48, child: Text('MERs', style: header))),
              DataColumn(label: SizedBox(width: 76, child: Text('Adjustments', style: header))),
              DataColumn(label: SizedBox(width: 220, child: Text('Current Production', style: header))),
              DataColumn(label: SizedBox(width: 54, child: Text('Dia', style: header))),
              DataColumn(label: SizedBox(width: 54, child: Text('GSM', style: header))),
              DataColumn(label: SizedBox(width: 54, child: Text('SL', style: header))),
              DataColumn(label: SizedBox(width: 78, child: Text('Status', style: header))),
              DataColumn(label: SizedBox(width: 54, child: Text('RPM', style: header))),
              DataColumn(label: SizedBox(width: 76, child: Text('Kg / Hour', style: header))),
              DataColumn(label: SizedBox(width: 76, child: Text('24h Est.', style: header))),
              DataColumn(label: SizedBox(width: 72, child: Text('Roll Size', style: header))),
            ],
            rows: machines.map((machine) {
              final current = machine.currentProductions.isEmpty ? null : machine.currentProductions.first;
              return DataRow(
                onSelectChanged: (_) => onOpen(machine),
                cells: [
                  DataCell(cell(machine.machineNo, strong: true)),
                  DataCell(cell(machine.machineName.isEmpty ? '—' : machine.machineName, width: 150)),
                  DataCell(cell(_machineTypeLabel(machine.machineType), width: 100)),
                  DataCell(cell('${machine.feederCount}', width: 72)),
                  DataCell(cell(_isSinkerType(machine.machineType) ? '—' : _value(machine.dial), width: 60)),
                  DataCell(cell(_value(machine.cylinder), width: 72)),
                  DataCell(cell('${machine.dialNeedleCount} • ${machine.dialNeedleName.isEmpty ? '—' : machine.dialNeedleName}', width: 150)),
                  DataCell(cell('${machine.cylinderNeedleCount} • ${machine.cylinderNeedleName.isEmpty ? '—' : machine.cylinderNeedleName}', width: 150)),
                  DataCell(cell('${machine.irCount}', width: 42)),
                  DataCell(cell('${machine.sftCount}', width: 42)),
                  DataCell(cell('${machine.merCount}', width: 48)),
                  DataCell(cell('${machine.adjustmentCount}', width: 76)),
                  DataCell(SizedBox(width: 220, child: _currentProduction(machine))),
                  DataCell(cell(_value(current?.diameter), width: 54)),
                  DataCell(cell(_value(current?.gsm), width: 54)),
                  DataCell(cell(_value(current?.stitchLength), width: 54)),
                  DataCell(SizedBox(width: 78, child: _Status(machine.status))),
                  DataCell(cell(_formatNumber(machine.rpm), width: 54)),
                  DataCell(cell('${_formatNumber(machine.kgPerHour)} kg', width: 76)),
                  DataCell(cell('${_formatNumber(machine.kg24h)} kg', width: 76)),
                  DataCell(cell('${_formatNumber(machine.rollSize)} kg', width: 72)),
                ],
              );
            }).toList(),
          ),
        );
      },
    );
  }
}

class _MachineDetails extends StatelessWidget {
  final Machine machine;
  final Future<bool> Function(Machine machine) onChangeStatus;

  const _MachineDetails({
    required this.machine,
    required this.onChangeStatus,
  });
  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: _panel,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: 700,
          maxHeight: 600,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                24,
                20,
                16,
                18,
              ),
              child: Row(
                children: [
                  Expanded(
  child: Text(
    machine.machineNo,
    style: const TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w700,
    ),
  ),
),
_Status(machine.status),
const SizedBox(width: 8),
OutlinedButton.icon(
  onPressed: () async {
    final changed = await onChangeStatus(machine);
    if (changed && context.mounted) {
      Navigator.of(context).pop(_MachineDetailsAction.statusChanged);
    }
  },
  icon: const Icon(Icons.sync_alt, size: 16),
  label: const Text('Status'),
  style: OutlinedButton.styleFrom(
    foregroundColor: _accent,
    side: const BorderSide(color: _accent),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  ),
),
const SizedBox(width: 6),
OutlinedButton.icon(
  onPressed: () => Navigator.of(context).pop(_MachineDetailsAction.edit),
  icon: const Icon(Icons.edit_outlined, size: 16),
  label: const Text('Edit'),
  style: OutlinedButton.styleFrom(
    foregroundColor: _accent,
    side: const BorderSide(color: _accent),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  ),
),
const SizedBox(width: 4),
IconButton(
  onPressed: () => Navigator.pop(context),
  icon: const Icon(Icons.close),
),
           ],
            ),
            ),
            const Divider(
              height: 1,
              color: _border,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    _Detail(
                      'Machine ID',
                      machine.id.toString(),
                    ),
                    _Detail('Machine No.', machine.machineNo),
                    _Detail('Machine Name', machine.machineName.isEmpty ? '—' : machine.machineName),
                    _Detail('Machine Type', _machineTypeLabel(machine.machineType)),
                    if (machine.machineType.endsWith('_JACQ')) _Detail('Assigned Design', machine.designNo.isEmpty ? 'No design assigned' : machine.designNo),
                    _Detail('No. of Feeders', machine.feederCount.toString()),
                    if (!_isSinkerType(machine.machineType)) _Detail('Dial', machine.dial == null ? '—' : _formatNumber(machine.dial!)),
                    _Detail('Cylinder', machine.cylinder == null ? '—' : _formatNumber(machine.cylinder!)),
                    _Detail('Dial Needles', '${machine.dialNeedleCount} • ${machine.dialNeedleName.isEmpty ? 'Not specified' : machine.dialNeedleName}'),
                    _Detail('Cylinder Needles', '${machine.cylinderNeedleCount} • ${machine.cylinderNeedleName.isEmpty ? 'Not specified' : machine.cylinderNeedleName}'),
                    _Detail('IRs / SFTs / MERs', '${machine.irCount} / ${machine.sftCount} / ${machine.merCount}'),
                    _Detail('Adjustments', machine.adjustmentCount.toString()),
                    for (final production in machine.currentProductions)
                      _Detail('Current Production · ${production.jobNo}', '${production.fabricName} • Dia ${production.diameter ?? '—'} • GSM ${production.gsm ?? '—'} • SL ${production.stitchLength ?? '—'}'),
                    _Detail(
                      'Status',
                      machine.status.isEmpty
                          ? 'Unknown'
                          : machine.status,
                    ),
                    _Detail(
                      'RPM',
                      _formatNumber(machine.rpm),
                    ),
                    _Detail(
                      'Counter',
                      _formatNumber(machine.counter),
                    ),
                    _Detail(
                      'Roll Size',
                      '${_formatNumber(machine.rollSize)} kg',
                    ),
                    _Detail(
                      'Production / Hour',
                      '${_formatNumber(machine.kgPerHour)} kg',
                    ),
                    _Detail(
                      'Estimated / 24h',
                      '${_formatNumber(machine.kg24h)} kg',
                    ),
                    _Detail(
                      'Estimated Rolls / 24h',
                      machine.estimatedRolls24h.toString(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  final String label;
  final String value;

  const _Detail(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 210,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: _panel2,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: _muted,
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorState({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            size: 42,
            color: Color(0xFFB66A6A),
          ),
          const SizedBox(height: 12),
          const Text(
            'Could not load machines',
            style: TextStyle(
              color: Color(0xFFE0A0A0),
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _muted,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _Header {
  static const style = TextStyle(
    color: _muted,
    fontSize: 10,
    fontWeight: FontWeight.w600,
  );
}
