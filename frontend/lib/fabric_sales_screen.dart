import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'services/api_service.dart';
import 'services/fabric_sales_service.dart';
import 'widgets/app_widgets.dart';

class FabricSalesPage extends StatefulWidget {
  const FabricSalesPage({super.key});
  @override
  State<FabricSalesPage> createState() => _FabricSalesPageState();
}

class _FabricSalesPageState extends State<FabricSalesPage> {
  final _sales = FabricSalesService();
  final _masters = ApiService();
  List<Map<String, dynamic>> _orders = [];
  List<Party> _parties = [];
  List<Fabric> _fabrics = [];
  List<YarnMaster> _yarns = [];
  List<Machine> _machines = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final values = await Future.wait<dynamic>([
        _sales.getOrders(), _masters.getParties(active: true), _masters.getFabrics(),
        _masters.getYarns(), _masters.getMachines(),
      ]);
      if (!mounted) return;
      setState(() {
        _orders = values[0] as List<Map<String, dynamic>>;
        _parties = values[1] as List<Party>;
        _fabrics = values[2] as List<Fabric>;
        _yarns = values[3] as List<YarnMaster>;
        _machines = values[4] as List<Machine>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _loading = false; _error = error.toString().replaceFirst('Exception: ', ''); });
    }
  }

  double _kg(dynamic value) => value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  String _qty(dynamic value) => _kg(value).toStringAsFixed(1) + ' kg';
  void _message(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message), backgroundColor: error ? BBTheme.redDark : null,
    ));
  }

  Future<void> _newOrder() async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context, barrierDismissible: false,
      builder: (_) => _FabricSalesOrderForm(parties: _parties, fabrics: _fabrics),
    );
    if (values == null) return;
    try {
      await _sales.createOrder(values);
      await _load();
      if (mounted) _message('Fabric sales order created.');
    } catch (error) {
      if (mounted) _message(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _addYarnPlan(Map<String, dynamic> order) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context, builder: (_) => _YarnPlanForm(yarns: _yarns),
    );
    if (values == null) return;
    try {
      await _sales.addYarnRequirement(order['id'].toString(), values);
      await _load();
      if (mounted) _message('Yarn requirement added.');
    } catch (error) {
      if (mounted) _message(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _record(Map<String, dynamic> order, String type) async {
    Map<String, dynamic> detail;
    try {
      detail = await _sales.getOrder(order['id'].toString());
    } catch (error) {
      if (mounted) _message(error.toString(), error: true);
      return;
    }
    final requirements = (detail['yarn_requirements'] as List? ?? const [])
        .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final events = (detail['events'] as List? ?? const [])
        .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    if (type == 'YARN_PURCHASE' && requirements.isEmpty) {
      _message('Add a yarn requirement before recording its purchase.', error: true);
      return;
    }
    final values = await showDialog<Map<String, dynamic>>(
      context: context, barrierDismissible: false,
      builder: (_) => _FabricSalesProgressForm(
        type: type, parties: _parties, machines: _machines,
        requirements: requirements, events: events, kg: _kg,
      ),
    );
    if (values == null) return;
    try {
      await _sales.addProgress(order['id'].toString(), values);
      await _load();
      if (mounted) _message('Order progress recorded.');
    } catch (error) {
      if (mounted) _message(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _history(Map<String, dynamic> order) async {
    try {
      final detail = await _sales.getOrder(order['id'].toString());
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (_) => _FabricSalesHistory(order: detail, kg: _kg));
    } catch (error) {
      if (mounted) _message(error.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      BBPageHeader(
        title: 'Fabric Sales',
        subtitle: 'Follow customer fabric orders from yarn purchase through dispatch.',
        actions: [
          OutlinedButton.icon(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh), label: const Text('Refresh')),
          FilledButton.icon(onPressed: _loading ? null : _newOrder, icon: const Icon(Icons.add), label: const Text('New Order')),
        ],
      ),
      const SizedBox(height: 20),
      if (_loading)
        const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))
      else if (_error != null)
        Center(child: Column(children: [
          Text(_error!, style: const TextStyle(color: Colors.redAccent)),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ]))
      else if (_orders.isEmpty)
        Container(
          width: double.infinity, padding: const EdgeInsets.all(36),
          decoration: BoxDecoration(color: BBTheme.panel, borderRadius: BorderRadius.circular(10), border: Border.all(color: BBTheme.border)),
          child: const Column(children: [
            Icon(Icons.shopping_bag_outlined, size: 42, color: BBTheme.muted),
            SizedBox(height: 10), Text('No fabric sales orders yet.'),
            SizedBox(height: 4),
            Text('Create a customer order to start tracking its production stages.', style: TextStyle(color: BBTheme.muted)),
          ]),
        )
      else
        ..._orders.map(_orderCard),
    ]),
  );

  Widget _orderCard(Map<String, dynamic> order) {
    final qty = _kg(order['order_quantity_kg']);
    final dispatched = _kg(order['dispatched_kg']);
    final complete = qty > 0 && dispatched >= qty;
    final yarns = (order['yarn_requirements'] as List? ?? const []).whereType<Map>().toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        leading: CircleAvatar(
          backgroundColor: complete ? BBTheme.green.withValues(alpha: .16) : BBTheme.red.withValues(alpha: .18),
          child: Icon(complete ? Icons.check : Icons.shopping_bag_outlined, color: complete ? BBTheme.green : BBTheme.redLight),
        ),
        title: Text(order['order_no']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text((order['customer_name']?.toString() ?? '') + ' • ' + (order['fabric_name']?.toString() ?? '')),
        trailing: Text(_qty(order['order_quantity_kg']), style: const TextStyle(fontWeight: FontWeight.w700)),
        children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            _metric('Yarn planned', order['planned_yarn_kg']),
            _metric('Yarn purchased', order['purchased_yarn_kg']),
            _metric('Knitted', order['knitted_kg']),
            _metric('Sent to dyeing', order['dyeing_sent_kg']),
            _metric('Dyeing received', order['dyeing_received_kg']),
            _metric('Finished', order['finished_kg']),
            _metric('Dispatched', order['dispatched_kg']),
          ]),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: () => _addYarnPlan(order), icon: const Icon(Icons.playlist_add), label: const Text('Yarn Plan')),
            OutlinedButton.icon(onPressed: () => _record(order, 'YARN_PURCHASE'), icon: const Icon(Icons.shopping_cart_outlined), label: const Text('Purchase Yarn')),
            OutlinedButton.icon(onPressed: () => _record(order, 'KNITTING'), icon: const Icon(Icons.precision_manufacturing_outlined), label: const Text('Knitting')),
            OutlinedButton.icon(onPressed: () => _record(order, 'DYEING_SEND'), icon: const Icon(Icons.local_shipping_outlined), label: const Text('Send to Dyeing')),
            OutlinedButton.icon(onPressed: () => _record(order, 'DYEING_RECEIVE'), icon: const Icon(Icons.move_to_inbox_outlined), label: const Text('Receive Dyeing')),
            OutlinedButton.icon(onPressed: () => _record(order, 'FINISHING'), icon: const Icon(Icons.checkroom_outlined), label: const Text('Finish Fabric')),
            FilledButton.tonalIcon(onPressed: () => _record(order, 'DISPATCH'), icon: const Icon(Icons.local_shipping), label: const Text('Dispatch')),
            TextButton.icon(onPressed: () => _history(order), icon: const Icon(Icons.history), label: const Text('History')),
          ]),
          if (yarns.isNotEmpty) ...[
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 6, runSpacing: 6, children: yarns.map((row) {
              final item = Map<String, dynamic>.from(row);
              return Chip(label: Text((item['yarn_name']?.toString() ?? 'Yarn') + ': ' +
                _qty(item['purchased_quantity_kg']) + ' / ' + _qty(item['planned_quantity_kg'])),
                visualDensity: VisualDensity.compact);
            }).toList())),
          ],
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerLeft, child: Text(
            'GSM ' + (order['gsm']?.toString() ?? '') +
              (order['due_date'] == null ? '' : ' • Due ' + order['due_date'].toString().substring(0, 10)),
            style: const TextStyle(color: BBTheme.muted, fontSize: 12),
          )),
        ],
      ),
    );
  }

  Widget _metric(String label, dynamic value) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(color: BBTheme.black3, borderRadius: BorderRadius.circular(7)),
    child: Text(label + ': ' + _qty(value), style: const TextStyle(fontSize: 12)),
  );
}

class _FabricSalesOrderForm extends StatefulWidget {
  final List<Party> parties;
  final List<Fabric> fabrics;
  const _FabricSalesOrderForm({required this.parties, required this.fabrics});
  @override
  State<_FabricSalesOrderForm> createState() => _FabricSalesOrderFormState();
}

class _FabricSalesOrderFormState extends State<_FabricSalesOrderForm> {
  final _key = GlobalKey<FormState>();
  final _gsm = TextEditingController();
  final _qty = TextEditingController();
  final _rate = TextEditingController();
  final _date = TextEditingController(text: _today());
  final _due = TextEditingController();
  final _notes = TextEditingController();
  String? _partyId, _fabricId;
  static String _today() => DateTime.now().toIso8601String().substring(0, 10);
  @override
  void dispose() { for (final c in [_gsm,_qty,_rate,_date,_due,_notes]) { c.dispose(); } super.dispose(); }
  Future<void> _pickDate(TextEditingController controller) async {
    final initial = DateTime.tryParse(controller.text) ?? DateTime.now();
    final picked = await showDatePicker(context: context, initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (picked != null) controller.text = picked.toIso8601String().substring(0, 10);
  }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New Fabric Sales Order'),
    content: SizedBox(width: 480, child: SingleChildScrollView(child: Form(
      key: _key, child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(
          value: _partyId, decoration: const InputDecoration(labelText: 'Customer'),
          items: widget.parties.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))).toList(),
          onChanged: (v) => setState(() => _partyId = v),
          validator: (v) => v == null ? 'Select a customer' : null,
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _fabricId, decoration: const InputDecoration(labelText: 'Fabric'),
          items: widget.fabrics.map((f) => DropdownMenuItem(value: f.id, child: Text(f.name))).toList(),
          onChanged: (v) => setState(() => _fabricId = v),
          validator: (v) => v == null ? 'Select a fabric' : null,
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _numberField(_gsm, 'GSM', required: true)),
          const SizedBox(width: 10), Expanded(child: _numberField(_qty, 'Order quantity (kg)', required: true)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _dateField(_date, 'Order date', () => _pickDate(_date), required: true)),
          const SizedBox(width: 10), Expanded(child: _dateField(_due, 'Due date', () => _pickDate(_due), required: false)),
        ]),
        const SizedBox(height: 12),
        _numberField(_rate, 'Selling rate per kg (optional)', required: false),
        const SizedBox(height: 12),
        TextFormField(controller: _notes, decoration: const InputDecoration(labelText: 'Notes'), maxLines: 2),
      ]),
    ))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () {
        if (!_key.currentState!.validate()) return;
        Navigator.pop(context, {
          'customer_id': _partyId, 'fabric_id': _fabricId, 'gsm': _gsm.text,
          'order_quantity_kg': _qty.text, 'order_date': _date.text,
          'due_date': _due.text, 'rate_per_kg': _rate.text, 'notes': _notes.text,
        });
      }, child: const Text('Create Order')),
    ],
  );
}

class _YarnPlanForm extends StatefulWidget {
  final List<YarnMaster> yarns;
  const _YarnPlanForm({required this.yarns});
  @override
  State<_YarnPlanForm> createState() => _YarnPlanFormState();
}

class _YarnPlanFormState extends State<_YarnPlanForm> {
  final _key = GlobalKey<FormState>();
  final _qty = TextEditingController();
  final _notes = TextEditingController();
  String? _yarnId;
  @override
  void dispose() { _qty.dispose(); _notes.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Yarn Requirement'),
    content: SizedBox(width: 420, child: Form(key: _key, child: Column(mainAxisSize: MainAxisSize.min, children: [
      DropdownButtonFormField<String>(
        value: _yarnId, decoration: const InputDecoration(labelText: 'Yarn'),
        items: widget.yarns.map((y) => DropdownMenuItem(value: y.id, child: Text(y.name + (y.count.isEmpty ? '' : ' • ' + y.count)))).toList(),
        onChanged: (v) => setState(() => _yarnId = v),
        validator: (v) => v == null ? 'Select a yarn' : null,
      ),
      const SizedBox(height: 12), _numberField(_qty, 'Planned quantity (kg)', required: true),
      const SizedBox(height: 12), TextFormField(controller: _notes, decoration: const InputDecoration(labelText: 'Notes')),
    ]))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () {
        if (!_key.currentState!.validate()) return;
        Navigator.pop(context, {'yarn_id': _yarnId, 'planned_quantity_kg': _qty.text, 'notes': _notes.text});
      }, child: const Text('Save Yarn')),
    ],
  );
}

class _FabricSalesProgressForm extends StatefulWidget {
  final String type;
  final List<Party> parties;
  final List<Machine> machines;
  final List<Map<String, dynamic>> requirements;
  final List<Map<String, dynamic>> events;
  final double Function(dynamic) kg;
  const _FabricSalesProgressForm({required this.type, required this.parties, required this.machines, required this.requirements, required this.events, required this.kg});
  @override
  State<_FabricSalesProgressForm> createState() => _FabricSalesProgressFormState();
}

class _FabricSalesProgressFormState extends State<_FabricSalesProgressForm> {
  final _key = GlobalKey<FormState>();
  final Map<String, TextEditingController> _c = {};
  String? _partyId, _machineId, _requirementId, _relatedId;
  static String _today() => DateTime.now().toIso8601String().substring(0, 10);
  TextEditingController _controller(String key, [String initial = '']) =>
      _c.putIfAbsent(key, () => TextEditingController(text: initial));
  @override
  void initState() {
    super.initState();
    _controller('date', _today()); _controller('quantity'); _controller('input');
    _controller('rate'); _controller('label'); _controller('reference'); _controller('color');
    _controller('transporter'); _controller('vehicle'); _controller('notes');
    if (widget.requirements.isNotEmpty) _requirementId = widget.requirements.first['id']?.toString();
    final pending = _pendingSends();
    if (pending.isNotEmpty) _relatedId = pending.first['id']?.toString();
  }
  List<Map<String, dynamic>> _pendingSends() {
    final sends = widget.events.where((e) => e['event_type'] == 'DYEING_SEND').toList();
    return sends.where((send) {
      final id = send['id']?.toString();
      final received = widget.events.where((e) => e['event_type'] == 'DYEING_RECEIVE' && e['related_event_id']?.toString() == id)
        .fold<double>(0, (sum, e) => sum + widget.kg(e['quantity_kg']));
      return received + 0.0001 < widget.kg(send['quantity_kg']);
    }).toList();
  }
  @override
  void dispose() { for (final c in _c.values) { c.dispose(); } super.dispose(); }
  Future<void> _pickDate() async {
    final initial = DateTime.tryParse(_controller('date').text) ?? DateTime.now();
    final picked = await showDatePicker(context: context, initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (picked != null) _controller('date').text = picked.toIso8601String().substring(0, 10);
  }
  String get _title => switch (widget.type) {
    'YARN_PURCHASE' => 'Record Yarn Purchase',
    'KNITTING' => 'Record Knitting',
    'DYEING_SEND' => 'Send Fabric to Dyeing',
    'DYEING_RECEIVE' => 'Receive Dyed Fabric',
    'FINISHING' => 'Record Processing and Finishing',
    _ => 'Dispatch Fabric',
  };
  @override
  Widget build(BuildContext context) {
    final pending = _pendingSends();
    final fields = <Widget>[];
    if (widget.type == 'YARN_PURCHASE') {
      fields.add(_requirementDropdown()); fields.add(const SizedBox(height: 12));
      fields.add(_partyDropdown('Yarn supplier')); fields.add(const SizedBox(height: 12));
      fields.add(_field('rate', 'Purchase rate per kg (optional)', numeric: true, required: false));
      fields.add(const SizedBox(height: 12)); fields.add(_field('reference', 'Bill / invoice number', required: false));
    } else if (widget.type == 'KNITTING') {
      fields.add(_machineDropdown()); fields.add(const SizedBox(height: 12));
    } else if (widget.type == 'DYEING_SEND') {
      fields.add(_partyDropdown('Dyeing party')); fields.add(const SizedBox(height: 12));
      fields.add(_field('color', 'Color / shade', required: false)); fields.add(const SizedBox(height: 12));
      fields.add(_field('reference', 'Dyeing challan number', required: false));
    } else if (widget.type == 'DYEING_RECEIVE') {
      fields.add(pending.isEmpty
        ? const Text('There is no outstanding dyeing challan to receive.', style: TextStyle(color: BBTheme.muted))
        : _sendDropdown(pending));
      fields.add(const SizedBox(height: 12));
    } else if (widget.type == 'FINISHING') {
      fields.add(_field('label', 'Process / finish type')); fields.add(const SizedBox(height: 12));
      fields.add(_field('input', 'Fabric entering finishing (kg)', numeric: true)); fields.add(const SizedBox(height: 12));
    } else if (widget.type == 'DISPATCH') {
      fields.add(_field('transporter', 'Transporter', required: false)); fields.add(const SizedBox(height: 12));
      fields.add(_field('vehicle', 'Vehicle number', required: false)); fields.add(const SizedBox(height: 12));
      fields.add(_field('reference', 'Challan number (optional)', required: false));
    }
    fields.add(_dateField()); fields.add(const SizedBox(height: 12));
    fields.add(_field('quantity', widget.type == 'FINISHING' ? 'Finished output (kg)' : 'Quantity (kg)', numeric: true));
    fields.add(const SizedBox(height: 12)); fields.add(_field('notes', 'Notes', required: false, maxLines: 2));
    return AlertDialog(
      title: Text(_title),
      content: SizedBox(width: 460, child: SingleChildScrollView(child: Form(key: _key, child: Column(mainAxisSize: MainAxisSize.min, children: fields)))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: widget.type == 'DYEING_RECEIVE' && pending.isEmpty ? null : _save, child: const Text('Save')),
      ],
    );
  }
  Widget _requirementDropdown() => DropdownButtonFormField<String>(
    value: _requirementId, decoration: const InputDecoration(labelText: 'Yarn requirement'),
    items: widget.requirements.map((r) => DropdownMenuItem(value: r['id']?.toString(), child: Text(
      (r['yarn_name']?.toString() ?? 'Yarn') + ' • ' + widget.kg(r['planned_quantity_kg']).toStringAsFixed(1) + ' kg planned',
    ))).toList(),
    onChanged: (v) => setState(() => _requirementId = v),
    validator: (v) => v == null ? 'Select a yarn requirement' : null,
  );
  Widget _partyDropdown(String label) => DropdownButtonFormField<String>(
    value: _partyId, decoration: InputDecoration(labelText: label),
    items: widget.parties.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))).toList(),
    onChanged: (v) => setState(() => _partyId = v),
    validator: (v) => v == null ? 'Select a party' : null,
  );
  Widget _machineDropdown() => DropdownButtonFormField<String>(
    value: _machineId, decoration: const InputDecoration(labelText: 'Knitting machine (optional)'),
    items: [const DropdownMenuItem<String>(value: '', child: Text('Not selected')),
      ...widget.machines.map((m) => DropdownMenuItem(value: m.id, child: Text(m.machineNo)))],
    onChanged: (v) => setState(() => _machineId = v),
  );
  Widget _sendDropdown(List<Map<String, dynamic>> pending) => DropdownButtonFormField<String>(
    value: _relatedId, decoration: const InputDecoration(labelText: 'Dyeing challan'),
    items: pending.map((e) => DropdownMenuItem(value: e['id']?.toString(), child: Text(
      ((e['reference_no']?.toString().isNotEmpty == true) ? e['reference_no'].toString() : 'Dyeing send') +
        ' • ' + widget.kg(e['quantity_kg']).toStringAsFixed(1) + ' kg',
    ))).toList(),
    onChanged: (v) => setState(() => _relatedId = v),
    validator: (v) => v == null ? 'Select a dyeing challan' : null,
  );
  Widget _dateField() => TextFormField(
    controller: _controller('date'), readOnly: true, onTap: _pickDate,
    decoration: const InputDecoration(labelText: 'Date', suffixIcon: Icon(Icons.calendar_today_outlined, size: 18)),
    validator: (v) => v == null || v.isEmpty ? 'Choose a date' : null,
  );
  Widget _field(String key, String label, {bool numeric = false, bool required = true, int maxLines = 1}) => TextFormField(
    controller: _controller(key),
    keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
    maxLines: maxLines, decoration: InputDecoration(labelText: label),
    validator: required ? (v) {
      if ((v ?? '').trim().isEmpty) return 'Required';
      if (numeric && (double.tryParse(v!.trim()) ?? 0) <= 0) return 'Enter a positive amount';
      return null;
    } : null,
  );
  void _save() {
    if (!_key.currentState!.validate()) return;
    final data = <String, dynamic>{
      'event_type': widget.type, 'event_date': _controller('date').text,
      'quantity_kg': _controller('quantity').text, 'notes': _controller('notes').text,
    };
    if (widget.type == 'YARN_PURCHASE') data.addAll({
      'yarn_requirement_id': _requirementId, 'party_id': _partyId,
      'unit_rate': _controller('rate').text, 'reference_no': _controller('reference').text,
    });
    if (widget.type == 'KNITTING') data['machine_id'] = _machineId;
    if (widget.type == 'DYEING_SEND') data.addAll({
      'party_id': _partyId, 'color_name': _controller('color').text, 'reference_no': _controller('reference').text,
    });
    if (widget.type == 'DYEING_RECEIVE') data['related_event_id'] = _relatedId;
    if (widget.type == 'FINISHING') data.addAll({
      'label': _controller('label').text, 'input_quantity_kg': _controller('input').text,
    });
    if (widget.type == 'DISPATCH') data.addAll({
      'transporter': _controller('transporter').text, 'vehicle_no': _controller('vehicle').text,
      'reference_no': _controller('reference').text,
    });
    Navigator.pop(context, data);
  }
}

class _FabricSalesHistory extends StatelessWidget {
  final Map<String, dynamic> order;
  final double Function(dynamic) kg;
  const _FabricSalesHistory({required this.order, required this.kg});
  String _name(String type) => switch (type) {
    'YARN_PURCHASE' => 'Yarn purchase', 'KNITTING' => 'Knitting',
    'DYEING_SEND' => 'Sent to dyeing', 'DYEING_RECEIVE' => 'Dyeing received',
    'FINISHING' => 'Processing / finishing', 'DISPATCH' => 'Customer dispatch',
    _ => type,
  };
  @override
  Widget build(BuildContext context) {
    final events = (order['events'] as List? ?? const []).whereType<Map>().toList();
    return AlertDialog(
      title: Text((order['order_no']?.toString() ?? '') + ' • History'),
      content: SizedBox(width: 600, child: events.isEmpty
        ? const Padding(padding: EdgeInsets.all(20), child: Text('No stage activity recorded yet.'))
        : ListView.separated(
            shrinkWrap: true, itemCount: events.length,
            separatorBuilder: (_, __) => const Divider(),
            itemBuilder: (context, index) {
              final e = Map<String, dynamic>.from(events[index]);
              final type = e['event_type']?.toString() ?? '';
              final details = <String>[];
              if ((e['party_name']?.toString() ?? '').isNotEmpty) details.add(e['party_name'].toString());
              if ((e['machine_no']?.toString() ?? '').isNotEmpty) details.add('Machine ' + e['machine_no'].toString());
              if ((e['label']?.toString() ?? '').isNotEmpty) details.add(e['label'].toString());
              if ((e['color_name']?.toString() ?? '').isNotEmpty) details.add(e['color_name'].toString());
              if ((e['reference_no']?.toString() ?? '').isNotEmpty) details.add('Ref ' + e['reference_no'].toString());
              if (type == 'FINISHING') details.add('Input ' + kg(e['input_quantity_kg']).toStringAsFixed(1) + ' kg');
              if ((e['notes']?.toString() ?? '').isNotEmpty) details.add(e['notes'].toString());
              return ListTile(
                dense: true, leading: const Icon(Icons.circle, size: 10, color: BBTheme.redLight),
                title: Text(_name(type) + ' • ' + kg(e['quantity_kg']).toStringAsFixed(1) + ' kg'),
                subtitle: Text((e['event_date']?.toString() ?? '').substring(0, 10) +
                  (details.isEmpty ? '' : ' • ' + details.join(' • '))),
              );
            },
          )),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}

Widget _numberField(TextEditingController controller, String label, {required bool required}) => TextFormField(
  controller: controller, keyboardType: const TextInputType.numberWithOptions(decimal: true),
  decoration: InputDecoration(labelText: label),
  validator: (v) {
    if ((v ?? '').trim().isEmpty) return required ? 'Required' : null;
    final n = double.tryParse(v!.trim());
    if (n == null || n < 0 || (required && n == 0)) return 'Enter a valid amount';
    return null;
  },
);

Widget _dateField(TextEditingController controller, String label, VoidCallback onTap, {required bool required}) => TextFormField(
  controller: controller, readOnly: true, onTap: onTap,
  decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
  validator: (v) => required && (v == null || v.isEmpty) ? 'Choose a date' : null,
);
