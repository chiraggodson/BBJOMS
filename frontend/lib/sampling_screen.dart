import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'services/api_service.dart';
import 'services/sampling_service.dart';
import 'widgets/app_widgets.dart';

class SamplingPage extends StatefulWidget {
  const SamplingPage({super.key});
  @override
  State<SamplingPage> createState() => _SamplingPageState();
}

class _SamplingPageState extends State<SamplingPage> {
  final _service = SamplingService();
  List<SamplingOrder> _orders = [];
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
      final rows = await _service.getSamplings();
      if (mounted)
        setState(() {
          _orders = rows;
          _loading = false;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          _error = e.toString();
          _loading = false;
        });
    }
  }

  Future<void> _newSampling() async {
    final created = await showDialog<SamplingOrder>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _NewSamplingDialog(service: _service),
    );
    if (created != null && mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final borrowedCount = _orders.where((o) => o.yarnCharge > 0).length;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BBPageHeader(
            title: 'Sampling',
            subtitle:
                'Create and track customer sample requests and yarn sourcing',
            actions: [
              IconButton(
                onPressed: _loading ? null : _load,
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh),
              ),
              FilledButton.icon(
                onPressed: _newSampling,
                icon: const Icon(Icons.add),
                label: const Text('New sample'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _SummaryCard(
                label: 'Samples',
                value: _orders.length.toString(),
                icon: Icons.science_outlined,
              ),
              _SummaryCard(
                label: 'Open',
                value: _orders
                    .where((o) => o.status == 'OPEN')
                    .length
                    .toString(),
                icon: Icons.pending_actions_outlined,
              ),
              _SummaryCard(
                label: 'With yarn charge',
                value: borrowedCount.toString(),
                icon: Icons.receipt_long_outlined,
              ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: BBTheme.panel,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: BBTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Sampling Register',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 14),
                if (_loading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(40),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else if (_error != null)
                  Center(
                    child: Column(
                      children: [
                        Text(
                          _error!,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                        TextButton(
                          onPressed: _load,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  )
                else if (_orders.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text(
                        'No sampling orders yet.',
                        style: TextStyle(color: BBTheme.muted),
                      ),
                    ),
                  )
                else
                  ..._orders.map(
                    (order) => _SamplingTile(
                      order: order,
                      service: _service,
                      onUpdated: _load,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  const _SummaryCard({
    required this.label,
    required this.value,
    required this.icon,
  });
  @override
  Widget build(BuildContext context) => Container(
    width: 210,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: BBTheme.panel,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: BBTheme.border),
    ),
    child: Row(
      children: [
        Icon(icon, color: BBTheme.redLight),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: BBTheme.muted, fontSize: 12),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ],
    ),
  );
}

class _SamplingTile extends StatelessWidget {
  final SamplingOrder order;
  final SamplingService service;
  final VoidCallback onUpdated;
  const _SamplingTile({
    required this.order,
    required this.service,
    required this.onUpdated,
  });

  Future<void> _editProduction(BuildContext context) async {
    final updated = await showDialog<SamplingOrder>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SamplingProductionDialog(service: service, order: order),
    );
    if (updated != null) onUpdated();
  }

  @override
  Widget build(BuildContext context) {
    final borrowed = order.yarns
        .where((line) => line.sourceType == 'OTHER_CUSTOMER')
        .toList();
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 4),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      leading: const Icon(Icons.science_outlined, color: BBTheme.redLight),
      title: Text(
        '${order.number}  •  ${order.customer}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        '${order.fabric}  •  ${order.gsm.toStringAsFixed(0)} GSM  •  ${order.finishedQuantityKg.toStringAsFixed(3)} / ${order.quantityKg.toStringAsFixed(3)} kg finished  •  ${order.status.replaceAll('_', ' ')}',
      ),
      trailing: order.yarnCharge > 0
          ? Text(
              '₹${order.yarnCharge.toStringAsFixed(2)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            )
          : const Icon(Icons.expand_more),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Date: ${order.date.split('T').first}    Machine: ${order.machine.isEmpty ? 'Not assigned' : order.machine}',
          ),
        ),
        if (order.yarns.isNotEmpty) ...[
          const SizedBox(height: 10),
          ...order.yarns.map(
            (line) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${line.yarnName}${line.yarnCount.isEmpty ? '' : ' (${line.yarnCount})'} · ${line.requiredKg.toStringAsFixed(3)} kg',
                    ),
                  ),
                  Expanded(
                    child: Text(
                      line.sourceType == 'CUSTOMER'
                          ? 'Customer supplied'
                          : 'From ${line.sourcePartyName}',
                    ),
                  ),
                  if (line.chargeAmount > 0)
                    Text(
                      '₹${line.chargeAmount.toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                ],
              ),
            ),
          ),
        ],
        if (order.notes.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Notes: ${order.notes}'),
            ),
          ),
        if (borrowed.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Yarn charge is recorded against ${order.customer}.',
                style: const TextStyle(color: BBTheme.muted),
              ),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton.icon(
              onPressed: () => _editProduction(context),
              icon: const Icon(Icons.factory_outlined),
              label: const Text('Update production'),
            ),
          ),
        ),
      ],
    );
  }
}

class _SamplingProductionDialog extends StatefulWidget {
  final SamplingService service;
  final SamplingOrder order;
  const _SamplingProductionDialog({required this.service, required this.order});
  @override
  State<_SamplingProductionDialog> createState() =>
      _SamplingProductionDialogState();
}

class _SamplingProductionDialogState extends State<_SamplingProductionDialog> {
  late final TextEditingController _finished;
  late String _status;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _finished = TextEditingController(
      text: widget.order.finishedQuantityKg.toString(),
    );
    _status = widget.order.status;
  }

  @override
  void dispose() {
    _finished.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final quantity = double.tryParse(_finished.text.trim());
    if (quantity == null || quantity < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid finished quantity.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final updated = await widget.service.updateProduction(
        id: widget.order.id,
        status: _status,
        finishedQuantityKg: quantity,
      );
      if (mounted) Navigator.pop(context, updated);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: const Color(0xFF7A2525),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: BBTheme.panel,
    title: Text('Production · ${widget.order.number}'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            value: _status,
            decoration: const InputDecoration(labelText: 'Production status'),
            items: const [
              DropdownMenuItem(value: 'OPEN', child: Text('Open')),
              DropdownMenuItem(
                value: 'IN_PROGRESS',
                child: Text('In progress'),
              ),
              DropdownMenuItem(value: 'READY', child: Text('Ready')),
              DropdownMenuItem(value: 'CLOSED', child: Text('Closed')),
              DropdownMenuItem(value: 'CANCELLED', child: Text('Cancelled')),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _status = value ?? 'OPEN'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _finished,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Finished sample quantity (kg)',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: _saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Save'),
      ),
    ],
  );
}

class _YarnInput {
  YarnMaster? yarn;
  String source = 'CUSTOMER';
  Party? supplier;
  final kg = TextEditingController();
  final charge = TextEditingController();
  void dispose() {
    kg.dispose();
    charge.dispose();
  }
}

class _NewSamplingDialog extends StatefulWidget {
  final SamplingService service;
  const _NewSamplingDialog({required this.service});
  @override
  State<_NewSamplingDialog> createState() => _NewSamplingDialogState();
}

class _NewSamplingDialogState extends State<_NewSamplingDialog> {
  final _api = ApiService();
  final _gsm = TextEditingController();
  final _quantity = TextEditingController();
  final _notes = TextEditingController();
  List<Party> _parties = [];
  List<Fabric> _fabrics = [];
  List<Machine> _machines = [];
  List<YarnMaster> _yarns = [];
  final List<_YarnInput> _lines = [];
  Party? _party;
  Fabric? _fabric;
  Machine? _machine;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMasters();
  }

  @override
  void dispose() {
    _gsm.dispose();
    _quantity.dispose();
    _notes.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _loadMasters() async {
    try {
      final results = await Future.wait([
        _api.getParties(active: true),
        _api.getFabrics(),
        _api.getMachines(),
        _api.getYarns(),
      ]);
      if (!mounted) return;
      setState(() {
        _parties = results[0] as List<Party>;
        _fabrics = results[1] as List<Fabric>;
        _machines = results[2] as List<Machine>;
        _yarns = results[3] as List<YarnMaster>;
        _loading = false;
      });
    } catch (e) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = e.toString();
        });
    }
  }

  void _addYarn() => setState(() => _lines.add(_YarnInput()));

  Future<void> _save() async {
    final gsm = double.tryParse(_gsm.text.trim()) ?? 0;
    final qty = double.tryParse(_quantity.text.trim()) ?? 0;
    if (_party == null ||
        _fabric == null ||
        gsm <= 0 ||
        qty <= 0 ||
        _lines.isEmpty) {
      _message(
        'Select a customer and fabric, enter positive GSM and quantity, and add at least one yarn.',
      );
      return;
    }
    for (final line in _lines) {
      if (line.yarn == null ||
          (double.tryParse(line.kg.text.trim()) ?? 0) <= 0 ||
          (line.source == 'OTHER_CUSTOMER' &&
              (line.supplier == null ||
                  line.supplier!.id == _party!.id ||
                  (double.tryParse(line.charge.text.trim()) ?? 0) <= 0))) {
        _message(
          'Complete each yarn line. Borrowed yarn needs a different supplier and a manually entered positive charge.',
        );
        return;
      }
    }
    setState(() => _saving = true);
    try {
      final created = await widget.service.createSampling(
        partyId: _party!.id,
        fabricId: _fabric!.id,
        machineId: _machine?.id ?? '',
        gsm: gsm,
        quantityKg: qty,
        notes: _notes.text.trim(),
        yarns: _lines
            .map(
              (line) => {
                'yarn_id': line.yarn!.id,
                'required_kg': double.parse(line.kg.text.trim()),
                'source_type': line.source,
                'source_party_id': line.source == 'OTHER_CUSTOMER'
                    ? line.supplier!.id
                    : null,
                'charge_amount': line.source == 'OTHER_CUSTOMER'
                    ? (double.tryParse(line.charge.text.trim()) ?? 0)
                    : 0,
              },
            )
            .toList(),
      );
      if (mounted) Navigator.pop(context, created);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _message(e.toString());
      }
    }
  }

  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), backgroundColor: const Color(0xFF7A2525)),
  );

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: BBTheme.panel,
    insetPadding: const EdgeInsets.all(16),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860, maxHeight: 850),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 12, 16),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'New Sampling Request',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Request details and yarn source',
                        style: TextStyle(color: BBTheme.muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: BBTheme.border),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!),
                    ),
                  )
                : _form(),
          ),
          const Divider(height: 1, color: BBTheme.border),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: const Text('Create sample'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _form() => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Sample details',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth > 600 ? (c.maxWidth - 12) / 2 : c.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: w,
                  child: _dropdown<Party>(
                    'Customer *',
                    _party,
                    _parties,
                    (p) => p.name,
                    (v) => setState(() => _party = v),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _dropdown<Fabric>(
                    'Fabric *',
                    _fabric,
                    _fabrics,
                    (f) => f.name,
                    (v) => setState(() => _fabric = v),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: TextField(
                    controller: _gsm,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'GSM *'),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: TextField(
                    controller: _quantity,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Sample quantity (kg) *',
                    ),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _dropdown<Machine>(
                    'Machine',
                    _machine,
                    _machines,
                    (m) => m.machineNo,
                    (v) => setState(() => _machine = v),
                    optional: true,
                  ),
                ),
                SizedBox(
                  width: w,
                  child: TextField(
                    controller: _notes,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Yarn requirements',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton.icon(
              onPressed: _addYarn,
              icon: const Icon(Icons.add),
              label: const Text('Add yarn'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_lines.isEmpty)
          const Text(
            'Add each yarn needed for the sample.',
            style: TextStyle(color: BBTheme.muted),
          ),
        ..._lines.asMap().entries.map(
          (entry) => _yarnRow(entry.key, entry.value),
        ),
        const SizedBox(height: 12),
        const Text(
          'If yarn comes from another customer, the charge is recorded against the sample customer.',
          style: TextStyle(color: BBTheme.muted, fontSize: 12),
        ),
      ],
    ),
  );

  Widget _yarnRow(int index, _YarnInput line) {
    final availableYarns = _yarns;
    final suppliers = _parties.where((p) => p.id != _party?.id).toList();
    return Card(
      color: BBTheme.black3,
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Yarn ${index + 1}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  onPressed: () {
                    setState(() {
                      _lines.removeAt(index).dispose();
                    });
                  },
                  icon: const Icon(Icons.remove_circle_outline),
                  tooltip: 'Remove yarn line',
                ),
              ],
            ),
            LayoutBuilder(
              builder: (context, c) {
                final w = c.maxWidth > 570 ? (c.maxWidth - 12) / 2 : c.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: w,
                      child: _dropdown<YarnMaster>(
                        'Yarn *',
                        line.yarn,
                        availableYarns,
                        (y) =>
                            '${y.name}${y.count.isEmpty ? '' : ' (${y.count})'}',
                        (v) => setState(() => line.yarn = v),
                      ),
                    ),
                    SizedBox(
                      width: w,
                      child: DropdownButtonFormField<String>(
                        value: line.source,
                        decoration: const InputDecoration(
                          labelText: 'Yarn source *',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'CUSTOMER',
                            child: Text('Sample customer supplies'),
                          ),
                          DropdownMenuItem(
                            value: 'OTHER_CUSTOMER',
                            child: Text('Borrowed from another customer'),
                          ),
                        ],
                        onChanged: (v) => setState(() {
                          line.source = v ?? 'CUSTOMER';
                          line.supplier = null;
                          if (line.source == 'CUSTOMER') line.charge.clear();
                        }),
                      ),
                    ),
                    if (line.source == 'OTHER_CUSTOMER') ...[
                      SizedBox(
                        width: w,
                        child: _dropdown<Party>(
                          'Supplying customer *',
                          line.supplier,
                          suppliers,
                          (p) => p.name,
                          (v) => setState(() => line.supplier = v),
                        ),
                      ),
                      SizedBox(
                        width: w,
                        child: TextField(
                          controller: line.charge,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Charge for this yarn (₹) *',
                          ),
                        ),
                      ),
                    ],
                    SizedBox(
                      width: w,
                      child: TextField(
                        controller: line.kg,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Required quantity (kg) *',
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _dropdown<T>(
    String label,
    T? value,
    List<T> items,
    String Function(T) title,
    ValueChanged<T?> onChanged, {
    bool optional = false,
  }) => DropdownButtonFormField<T>(
    value: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      if (optional) DropdownMenuItem<T>(value: null, child: const Text('None')),
      ...items.map(
        (item) => DropdownMenuItem<T>(
          value: item,
          child: Text(title(item), overflow: TextOverflow.ellipsis),
        ),
      ),
    ],
    onChanged: onChanged,
  );
}
