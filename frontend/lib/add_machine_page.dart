import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_config.dart';
import 'app_theme.dart';
import 'package:http/http.dart' as http;

import 'services/api_service.dart';
import 'services/auth_session.dart';

const _bg = BBTheme.canvas;
const _panel = BBTheme.panel;
const _panel2 = BBTheme.black3;
const _border = BBTheme.border;
const _muted = BBTheme.muted;
const _accent = BBTheme.red;

class AddMachinePage extends StatefulWidget {
  final Machine? machine;

  const AddMachinePage({
    super.key,
    this.machine,
  });

  bool get isEditing => machine != null;

  @override
  State<AddMachinePage> createState() => _AddMachinePageState();
}

class _AddMachinePageState extends State<AddMachinePage> {
  static const String _baseUrl = AppConfig.apiBaseUrl;

  final _formKey = GlobalKey<FormState>();

  final _machineNoController = TextEditingController();
  final _machineNameController = TextEditingController();
  final _dialController = TextEditingController();
  final _cylinderController = TextEditingController();
  final _irCountController = TextEditingController();
  final _sftCountController = TextEditingController();
  final _merCountController = TextEditingController();
  final _adjustmentCountController = TextEditingController();
  final _rpmController = TextEditingController();
  final _counterController = TextEditingController();
  final _rollSizeController = TextEditingController();
  final _kgPerHourController = TextEditingController();

  String _status = 'idle';
  String _machineType = 'OTHER';
  String? _designId;
  List<Design> _designs = [];
  List<Needle> _needles = [];
  String? _dialNeedleId;
  String? _cylinderNeedleId;
  final _feederCountController = TextEditingController();
  final _dialNeedleCountController = TextEditingController();
  final _cylinderNeedleCountController = TextEditingController();
  bool _designsLoading = false;
  bool _needlesLoading = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();

    final machine = widget.machine;

    if (machine != null) {
      _machineNoController.text = machine.machineNo;
      _machineNameController.text = machine.machineName;
      _machineType = const {'INTERLOCK', 'SINKER', 'INTERLOCK_JACQ', 'SINKER_JACQ', 'OTHER'}.contains(machine.machineType.toUpperCase())
          ? machine.machineType.toUpperCase()
          : 'OTHER';
      _designId = machine.designId;
      _dialNeedleId = machine.dialNeedleId;
      _cylinderNeedleId = machine.cylinderNeedleId;
      _feederCountController.text = machine.feederCount.toString();
      _dialNeedleCountController.text = machine.dialNeedleCount.toString();
      _cylinderNeedleCountController.text = machine.cylinderNeedleCount.toString();
      _dialController.text = machine.dial == null ? '' : _formatNumber(machine.dial!);
      _cylinderController.text = machine.cylinder == null ? '' : _formatNumber(machine.cylinder!);
      _irCountController.text = machine.irCount.toString();
      _sftCountController.text = machine.sftCount.toString();
      _merCountController.text = machine.merCount.toString();
      _adjustmentCountController.text = machine.adjustmentCount.toString();
      _rpmController.text = _formatNumber(machine.rpm);
      _counterController.text = _formatNumber(machine.counter);
      _rollSizeController.text = _formatNumber(machine.rollSize);
      _kgPerHourController.text = _formatNumber(machine.kgPerHour);

      final validStatuses = {
        'idle',
        'running',
        'paused',
        'maintenance',
        'offline',
      };

      final normalizedStatus = machine.status.trim().toLowerCase();

      _status = validStatuses.contains(normalizedStatus)
          ? normalizedStatus
          : 'idle';
    }
    _loadDesigns(machineType: _machineType);
    _loadNeedles();
  }

  Future<void> _loadNeedles() async {
    setState(() => _needlesLoading = true);
    try {
      final needles = await ApiService().getNeedles();
      if (mounted) setState(() { _needles = needles; _needlesLoading = false; });
    } catch (_) {
      if (mounted) setState(() => _needlesLoading = false);
    }
  }

  Future<void> _loadDesigns({String? machineType}) async {
    setState(() => _designsLoading = true);
    try {
      final designs = await ApiService().getDesigns(machineType: machineType);
      if (mounted && _machineType == machineType) setState(() { _designs = designs; _designsLoading = false; });
    } catch (_) {
      if (mounted && _machineType == machineType) setState(() => _designsLoading = false);
    }
  }

  @override
  void dispose() {
    _machineNoController.dispose();
    _machineNameController.dispose();
    _feederCountController.dispose();
    _dialNeedleCountController.dispose();
    _cylinderNeedleCountController.dispose();
    _dialController.dispose();
    _cylinderController.dispose();
    _irCountController.dispose();
    _sftCountController.dispose();
    _merCountController.dispose();
    _adjustmentCountController.dispose();
    _rpmController.dispose();
    _counterController.dispose();
    _rollSizeController.dispose();
    _kgPerHourController.dispose();
    super.dispose();
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }

    return value.toString();
  }

  Future<void> _save() async {
    if (_saving) return;

    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _saving = true);

    final body = {
      'machine_no': _machineNoController.text.trim(),
      'machine_name': _machineNameController.text.trim(),
      'machine_type': _machineType,
      'design_id': _designId,
      'feeder_count': int.tryParse(_feederCountController.text.trim()) ?? 0,
      'dial_needle_count': int.tryParse(_dialNeedleCountController.text.trim()) ?? 0,
      'cylinder_needle_count': int.tryParse(_cylinderNeedleCountController.text.trim()) ?? 0,
      'dial_needle_id': _dialNeedleId,
      'cylinder_needle_id': _cylinderNeedleId,
      'dial': _machineType.startsWith('SINKER') ? null : double.tryParse(_dialController.text.trim()),
      'cylinder': double.tryParse(_cylinderController.text.trim()),
      'ir_count': int.tryParse(_irCountController.text.trim()) ?? 0,
      'sft_count': int.tryParse(_sftCountController.text.trim()) ?? 0,
      'mer_count': int.tryParse(_merCountController.text.trim()) ?? 0,
      'adjustment_count': int.tryParse(_adjustmentCountController.text.trim()) ?? 0,
      'status': _status,
      'rpm': double.tryParse(_rpmController.text.trim()) ?? 0,
      'counter': double.tryParse(_counterController.text.trim()) ?? 0,
      'roll_size': double.tryParse(_rollSizeController.text.trim()) ?? 0,
    };

    try {
      final bool editing = widget.machine != null;

      final Uri uri = editing
          ? Uri.parse(
              '$_baseUrl/machines/${widget.machine!.id}',
            )
          : Uri.parse('$_baseUrl/machines');

      final response = await (editing
              ? http.put(
                  uri,
                  headers: {
                    'Content-Type': 'application/json',
                    'Accept': 'application/json',
                    ...AuthSession.requestHeaders,
                  },
                  body: jsonEncode(body),
                )
              : http.post(
                  uri,
                  headers: {
                    'Content-Type': 'application/json',
                    'Accept': 'application/json',
                    ...AuthSession.requestHeaders,
                  },
                  body: jsonEncode(body),
                ))
          .timeout(const Duration(seconds: 15));

      dynamic decoded;

      try {
        decoded = jsonDecode(response.body);
      } catch (_) {
        decoded = null;
      }

      if (response.statusCode != 200 &&
          response.statusCode != 201) {
        throw Exception(
          _errorFromResponse(
            decoded,
            response.statusCode,
            response.body,
            editing,
          ),
        );
      }

      if (decoded is Map && decoded['success'] == false) {
        throw Exception(
          decoded['error']?.toString() ??
              decoded['message']?.toString() ??
              'The server rejected the machine.',
        );
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            editing
                ? 'Machine updated successfully.'
                : 'Machine added successfully.',
          ),
        ),
      );

      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;

      setState(() => _saving = false);

      final message =
          e.toString().replaceFirst('Exception: ', '');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: 'OK',
            onPressed: () {},
          ),
        ),
      );
    }
  }

  String _errorFromResponse(
    dynamic decoded,
    int statusCode,
    String rawBody,
    bool editing,
  ) {
    if (decoded is Map) {
      final error =
          decoded['error'] ?? decoded['message'];

      if (error != null &&
          error.toString().trim().isNotEmpty) {
        return error.toString();
      }
    }

    final action = editing ? 'update' : 'add';

    if (rawBody.trim().isNotEmpty) {
      return 'Failed to $action machine '
          '(HTTP $statusCode): ${rawBody.trim()}';
    }

    return 'Failed to $action machine '
        '(HTTP $statusCode).';
  }

  InputDecoration _decoration(
    String label, {
    IconData? icon,
  }) {
    return InputDecoration(
      labelText: label,
      prefixIcon:
          icon == null ? null : Icon(icon, size: 19),
      filled: true,
      fillColor: _panel2,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide:
            const BorderSide(color: _border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide:
            const BorderSide(color: _border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide:
            const BorderSide(color: _accent),
      ),
    );
  }

  Widget _countField(
    TextEditingController controller,
    String label,
    IconData icon,
  ) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: _decoration(label, icon: icon),
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label,
    IconData icon,
  ) {
    return TextFormField(
      controller: controller,
      keyboardType:
          const TextInputType.numberWithOptions(
        decimal: true,
      ),
      decoration: _decoration(
        label,
        icon: icon,
      ),
    );
  }

  Widget _needleDropdown(String label, String? value, ValueChanged<String?> onChanged) {
    return DropdownButtonFormField<String>(
      value: value != null && _needles.any((needle) => needle.id == value) ? value : null,
      isExpanded: true,
      decoration: _decoration(_needlesLoading ? 'Loading $label…' : label, icon: Icons.build_outlined)
          .copyWith(helperText: _needles.isEmpty && !_needlesLoading ? 'Add needles in Inventory → Needles.' : null),
      dropdownColor: _panel,
      items: [
        const DropdownMenuItem<String>(value: null, child: Text('Not specified')),
        ..._needles.map((needle) => DropdownMenuItem(
              value: needle.id,
              child: Text('${needle.name} • ${needle.companyName}${needle.buttNo.isEmpty ? '' : ' • Butt ${needle.buttNo}'}'),
            )),
      ],
      onChanged: _needlesLoading || _saving ? null : onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.isEditing;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _panel,
        elevation: 0,
        title: Text(
          editing ? 'Edit Machine' : 'Add Machine',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
          ),
        ),
        leading: IconButton(
          onPressed: _saving
              ? null
              : () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints:
              const BoxConstraints(maxWidth: 760),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: _panel,
                borderRadius:
                    BorderRadius.circular(12),
                border: Border.all(
                  color: _border,
                ),
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Text(
                      editing
                          ? 'Edit Machine'
                          : 'Machine Details',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      editing
                          ? 'Update the machine master information.'
                          : 'Enter the machine master information.',
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 22),

                    TextFormField(
                      controller:
                          _machineNoController,
                      decoration: _decoration(
                        'Machine No.',
                        icon: Icons
                            .precision_manufacturing_outlined,
                      ),
                      validator: (value) {
                        if (value == null ||
                            value.trim().isEmpty) {
                          return 'Machine No. is required';
                        }

                        return null;
                      },
                    ),

                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _machineNameController,
                      decoration: _decoration('Machine Name'),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      value: _machineType,
                      decoration: _decoration('Machine Type'),
                      dropdownColor: _panel,
                      items: const [
                        DropdownMenuItem(value: 'INTERLOCK', child: Text('Interlock')),
                        DropdownMenuItem(value: 'SINKER', child: Text('Sinker')),
                        DropdownMenuItem(value: 'INTERLOCK_JACQ', child: Text('Interlock Jacq.')),
                        DropdownMenuItem(value: 'SINKER_JACQ', child: Text('Sinker Jacq.')),
                        DropdownMenuItem(value: 'OTHER', child: Text('Unclassified')),
                      ],
                      onChanged: _saving ? null : (value) {
                        if (value != null) {
                          setState(() {
                            if (value != _machineType) _designId = null;
                            _machineType = value;
                          });
                          _loadDesigns(machineType: value);
                        }
                      },
                    ),
                    if (_machineType.endsWith('_JACQ')) ...[
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        value: _designId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: _designsLoading ? 'Loading designs…' : 'Assigned design number',
                          prefixIcon: const Icon(Icons.texture_outlined),
                          helperText: _designs.isEmpty && !_designsLoading ? 'Add designs in the Designs module first.' : 'A design is required before this machine can run.',
                        ),
                        dropdownColor: _panel,
                        items: [
                          const DropdownMenuItem<String>(value: null, child: Text('No design assigned')),
                          if (_designId != null && !_designs.any((design) => design.id == _designId))
                            DropdownMenuItem(value: _designId, child: Text(widget.machine?.designNo.isNotEmpty == true ? widget.machine!.designNo : 'Current assigned design')),
                          ..._designs.map((design) => DropdownMenuItem(value: design.id, child: Text('${design.designNo} • ${design.knitCategoryName}${design.name.isEmpty ? '' : ' • ${design.name}'}'))),
                        ],
                        onChanged: _designsLoading ? null : (value) => setState(() => _designId = value),
                        validator: (value) => _status == 'running' && (value == null || value.isEmpty) ? 'Choose a design before setting the machine to Running' : null,
                      ),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: [
                        SizedBox(width: 240, child: _countField(_feederCountController, 'No. of Feeders', Icons.view_week_outlined)),
                        if (!_machineType.startsWith('SINKER')) SizedBox(width: 330, child: _numberField(_dialController, 'Dial', Icons.circle_outlined)),
                        SizedBox(width: 330, child: _numberField(_cylinderController, 'Cylinder', Icons.settings_outlined)),
                        SizedBox(width: 240, child: _countField(_dialNeedleCountController, 'No. of Needles in Dial', Icons.build_outlined)),
                        SizedBox(width: 240, child: _countField(_cylinderNeedleCountController, 'No. of Needles in Cylinder', Icons.build_outlined)),
                        SizedBox(width: 330, child: _needleDropdown('Dial Needle', _dialNeedleId, (value) => setState(() => _dialNeedleId = value))),
                        SizedBox(width: 330, child: _needleDropdown('Cylinder Needle', _cylinderNeedleId, (value) => setState(() => _cylinderNeedleId = value))),
                        SizedBox(width: 155, child: _countField(_irCountController, 'No. of IRs', Icons.filter_1_outlined)),
                        SizedBox(width: 155, child: _countField(_sftCountController, 'No. of SFTs', Icons.filter_2_outlined)),
                        SizedBox(width: 155, child: _countField(_merCountController, 'No. of MERs', Icons.filter_3_outlined)),
                        SizedBox(width: 200, child: _countField(_adjustmentCountController, 'No. of Adjustments', Icons.tune_outlined)),
                      ],
                    ),
                    const SizedBox(height: 20),
                    DropdownButtonFormField<String>(
                      value: _status,
                      decoration: _decoration(
                        'Status',
                        icon:
                            Icons.circle_outlined,
                      ),
                      dropdownColor: _panel,
                      items: const [
                        DropdownMenuItem(
                          value: 'idle',
                          child: Text('Idle'),
                        ),
                        DropdownMenuItem(
                          value: 'running',
                          child: Text('Running'),
                        ),
                        DropdownMenuItem(
                          value: 'paused',
                          child: Text('Paused'),
                        ),
                        DropdownMenuItem(
                          value: 'maintenance',
                          child:
                              Text('Maintenance'),
                        ),
                        DropdownMenuItem(
                          value: 'offline',
                          child: Text('Offline'),
                        ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) {
                              if (value != null) {
                                setState(
                                  () => _status = value,
                                );
                              }
                            },
                    ),

                    const SizedBox(height: 14),

                    LayoutBuilder(
                      builder:
                          (context, constraints) {
                        final fields = [
                          _numberField(
                            _rpmController,
                            'RPM',
                            Icons.speed_outlined,
                          ),
                          _numberField(
                            _kgPerHourController,
                            'Kg / Hour',
                            Icons.scale_outlined,
                          ),
                          _numberField(
                            _rollSizeController,
                            'Roll Size (kg)',
                            Icons.inventory_2_outlined,
                          ),
                          _numberField(
                            _counterController,
                            'Counter',
                            Icons.calculate_outlined,
                          ),
                        ];

                        if (constraints.maxWidth <
                            560) {
                          return Column(
                            children: [
                              for (
                                int i = 0;
                                i < fields.length;
                                i++
                              ) ...[
                                fields[i],
                                if (i <
                                    fields.length - 1)
                                  const SizedBox(
                                    height: 14,
                                  ),
                              ],
                            ],
                          );
                        }

                        return Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: fields[0],
                                ),
                                const SizedBox(
                                  width: 14,
                                ),
                                Expanded(
                                  child: fields[1],
                                ),
                              ],
                            ),
                            const SizedBox(
                              height: 14,
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: fields[2],
                                ),
                                const SizedBox(
                                  width: 14,
                                ),
                                Expanded(
                                  child: fields[3],
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 28),
                    const Divider(color: _border),
                    const SizedBox(height: 18),

                    Row(
                      mainAxisAlignment:
                          MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: _saving
                              ? null
                              : () => Navigator.of(
                                    context,
                                  ).pop(),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 10),
                        FilledButton.icon(
                          onPressed:
                              _saving ? null : _save,
                          icon: _saving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child:
                                      CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.save_outlined,
                                  size: 18,
                                ),
                          label: Text(
                            _saving
                                ? 'Saving...'
                                : editing
                                    ? 'Save Changes'
                                    : 'Save Machine',
                          ),
                          style:
                              FilledButton.styleFrom(
                            backgroundColor: _accent,
                            foregroundColor:
                                Colors.black,
                            padding:
                                const EdgeInsets
                                    .symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
