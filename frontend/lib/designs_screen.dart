import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'services/api_service.dart';
import 'services/design_file_saver.dart';
import 'widgets/app_widgets.dart';

class DesignsPage extends StatefulWidget {
  const DesignsPage({super.key});

  @override
  State<DesignsPage> createState() => _DesignsPageState();
}

class _DesignsPageState extends State<DesignsPage> {
  final _api = ApiService();
  final _search = TextEditingController();
  List<Design> _designs = [];
  List<DesignKnitCategory> _categories = [];
  String _machineType = 'SINKER_JACQ';
  String? _selectedCategoryId;
  bool _loading = true;
  String? _error;

  static const _machineTypes = <String, String>{
    'SINKER_JACQ': 'Sinker Jacquard',
    'INTERLOCK_JACQ': 'Interlock Jacquard',
  };

  List<Design> get _filtered {
    final query = _search.text.trim().toLowerCase();
    final categoryDesigns = _selectedCategoryId == null
        ? _designs
        : _designs.where(
            (design) => design.knitCategoryId == _selectedCategoryId,
          );
    if (query.isEmpty) return categoryDesigns.toList();
    return categoryDesigns
        .where(
          (design) =>
              design.designNo.toLowerCase().contains(query) ||
              design.name.toLowerCase().contains(query) ||
              design.knitCategoryName.toLowerCase().contains(query) ||
              design.notes.toLowerCase().contains(query),
        )
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool resetCategory = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await Future.wait([
        _api.getDesigns(machineType: _machineType),
        _api.getDesignKnitCategories(machineType: _machineType),
      ]);
      final designs = values[0] as List<Design>;
      final categories = values[1] as List<DesignKnitCategory>;
      if (mounted)
        setState(() {
          _designs = designs;
          _categories = categories;
          if (resetCategory ||
              !_categories.any(
                (category) => category.id == _selectedCategoryId,
              )) {
            _selectedCategoryId = _categories.isEmpty
                ? null
                : _categories.first.id;
          }
          _loading = false;
        });
    } catch (error) {
      if (mounted)
        setState(() {
          _error = error.toString();
          _loading = false;
        });
    }
  }

  Future<void> _addDesign() async {
    if (_categories.isEmpty) {
      await _addKnitType();
      return;
    }
    final result = await showDialog<_NewDesign>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _NewDesignDialog(
        machineType: _machineType,
        categories: _categories,
        selectedCategoryId: _selectedCategoryId,
      ),
    );
    if (result == null || !mounted) return;
    try {
      await _api.createDesign(
        designNo: result.designNo,
        machineType: result.machineType,
        knitCategoryId: result.knitCategoryId,
        name: result.name,
        notes: result.notes,
        combinedFileName: result.fileName,
        combinedFileBytes: result.fileBytes,
        previewFileName: result.previewName,
        previewFileBytes: result.previewBytes,
        previewContentType: result.previewType,
      );
      await _load();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Design ${result.designNo} added to the library.'),
          ),
        );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
    }
  }

  Future<void> _addKnitType() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _AddKnitTypeDialog(),
    );
    if (name == null || !mounted) return;
    try {
      final category = await _api.createDesignKnitCategory(
        machineType: _machineType,
        name: name,
      );
      await _load();
      if (mounted) setState(() => _selectedCategoryId = category.id);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
    }
  }

  Future<void> _selectMachineType(String machineType) async {
    if (_machineType == machineType) return;
    setState(() {
      _machineType = machineType;
      _selectedCategoryId = null;
      _loading = true;
    });
    await _load(resetCategory: true);
  }

  Future<void> _download(Design design) async {
    try {
      final bytes = await _api.downloadDesignFile(design.id);
      final saved = await saveDesignFile(design.combinedFileName, bytes);
      if (!saved || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Downloaded ${design.combinedFileName}.')),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final designs = _filtered;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BBPageHeader(
            title: 'Design Library',
            subtitle: 'Jacquard group → knit type → design files',
            actions: [
              OutlinedButton.icon(
                onPressed: _addKnitType,
                icon: const Icon(Icons.create_new_folder_outlined),
                label: const Text('Add knit type'),
              ),
              FilledButton.icon(
                onPressed: _categories.isEmpty ? null : _addDesign,
                icon: const Icon(Icons.add),
                label: const Text('Add design'),
              ),
              IconButton(
                onPressed: _loading ? null : _load,
                tooltip: 'Refresh designs',
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 22),
          SegmentedButton<String>(
            segments: [
              for (final entry in _machineTypes.entries)
                ButtonSegment(value: entry.key, label: Text(entry.value)),
            ],
            selected: {_machineType},
            onSelectionChanged: (selected) =>
                _selectMachineType(selected.first),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Text(
                'Knit types',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Text(
                _machineTypes[_machineType]!,
                style: const TextStyle(color: BBTheme.muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: Text('All knit types (${_designs.length})'),
                selected: _selectedCategoryId == null,
                onSelected: (_) => setState(() => _selectedCategoryId = null),
              ),
              for (final category in _categories)
                ChoiceChip(
                  label: Text(
                    '${category.name} (${_designs.where((design) => design.knitCategoryId == category.id).length})',
                  ),
                  selected: _selectedCategoryId == category.id,
                  onSelected: (_) =>
                      setState(() => _selectedCategoryId = category.id),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Search design number or name...',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 18),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(48),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null)
            _MessageState(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load designs',
              message: _error!,
              action: TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            )
          else if (designs.isEmpty)
            _MessageState(
              icon: _categories.isEmpty
                  ? Icons.create_new_folder_outlined
                  : Icons.texture_outlined,
              title: _categories.isEmpty
                  ? 'Add a knit type first'
                  : _search.text.isEmpty
                  ? _selectedCategoryId == null
                        ? 'No designs in this Jacquard group'
                        : 'No designs in this knit type yet'
                  : 'No matching designs',
              message: _categories.isEmpty
                  ? 'Create a knit type under ${_machineTypes[_machineType]} before adding design files.'
                  : _search.text.isEmpty
                  ? 'Add a design number, combined machine file and preview image here.'
                  : 'Try another design number or name.',
              action: _categories.isEmpty
                  ? OutlinedButton.icon(
                      onPressed: _addKnitType,
                      icon: const Icon(Icons.add),
                      label: const Text('Add knit type'),
                    )
                  : FilledButton.icon(
                      onPressed: _addDesign,
                      icon: const Icon(Icons.add),
                      label: const Text('Add design'),
                    ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 1100
                    ? 3
                    : constraints.maxWidth >= 720
                    ? 2
                    : 1;
                final width =
                    (constraints.maxWidth - (columns - 1) * 14) / columns;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    for (final design in designs)
                      SizedBox(
                        width: width,
                        child: _DesignCard(
                          design: design,
                          onDownload: () => _download(design),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _DesignCard extends StatelessWidget {
  final Design design;
  final VoidCallback onDownload;
  const _DesignCard({required this.design, required this.onDownload});

  @override
  Widget build(BuildContext context) {
    final preview = design.previewFileName;
    return Container(
      decoration: BoxDecoration(
        color: BBTheme.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BBTheme.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1.85,
            child: preview == null
                ? const ColoredBox(
                    color: BBTheme.black3,
                    child: Center(
                      child: Icon(
                        Icons.texture_outlined,
                        size: 52,
                        color: BBTheme.muted,
                      ),
                    ),
                  )
                : Image.network(
                    '${ApiService.baseUrl}/designs/${design.id}/preview',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const ColoredBox(
                      color: BBTheme.black3,
                      child: Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          size: 40,
                          color: BBTheme.muted,
                        ),
                      ),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        design.designNo,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      _sizeLabel(design.combinedFileSize),
                      style: const TextStyle(
                        color: BBTheme.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  '${design.machineType == 'SINKER_JACQ' ? 'Sinker Jacquard' : 'Interlock Jacquard'} / ${design.knitCategoryName}',
                  style: const TextStyle(color: BBTheme.muted, fontSize: 11),
                ),
                if (design.name.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    design.name,
                    style: const TextStyle(color: BBTheme.muted, fontSize: 13),
                  ),
                ],
                if (design.notes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    design.notes,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: BBTheme.subtle, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(
                      Icons.insert_drive_file_outlined,
                      size: 16,
                      color: BBTheme.muted,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        design.combinedFileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: BBTheme.muted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: onDownload,
                      icon: const Icon(Icons.download_outlined, size: 17),
                      label: const Text('Download'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _sizeLabel(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).toStringAsFixed(0)} KB'
      : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class _NewDesign {
  final String designNo, machineType, knitCategoryId, name, notes, fileName;
  final List<int> fileBytes;
  final String? previewName, previewType;
  final List<int>? previewBytes;
  const _NewDesign({
    required this.designNo,
    required this.machineType,
    required this.knitCategoryId,
    required this.name,
    required this.notes,
    required this.fileName,
    required this.fileBytes,
    this.previewName,
    this.previewBytes,
    this.previewType,
  });
}

class _NewDesignDialog extends StatefulWidget {
  final String machineType;
  final List<DesignKnitCategory> categories;
  final String? selectedCategoryId;
  const _NewDesignDialog({
    required this.machineType,
    required this.categories,
    this.selectedCategoryId,
  });
  @override
  State<_NewDesignDialog> createState() => _NewDesignDialogState();
}

class _NewDesignDialogState extends State<_NewDesignDialog> {
  final _form = GlobalKey<FormState>();
  final _designNo = TextEditingController();
  final _name = TextEditingController();
  final _notes = TextEditingController();
  PlatformFile? _file;
  PlatformFile? _preview;
  String? _categoryId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _categoryId = widget.selectedCategoryId ?? widget.categories.first.id;
  }

  @override
  void dispose() {
    _designNo.dispose();
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickFile({required bool image}) async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: false,
      withData: true,
      type: image ? FileType.custom : FileType.any,
      allowedExtensions: image ? ['png', 'jpg', 'jpeg', 'webp', 'gif'] : null,
    );
    final file = result == null || result.files.isEmpty
        ? null
        : result.files.first;
    if (file != null && mounted)
      setState(() {
        if (image) {
          _preview = file;
        } else {
          _file = file;
        }
      });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: BBTheme.panel,
      title: const Text('Add Jacquard design'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.machineType == 'SINKER_JACQ'
                      ? 'Group: Sinker Jacquard'
                      : 'Group: Interlock Jacquard',
                  style: const TextStyle(color: BBTheme.muted, fontSize: 12),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _designNo,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Design number *',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter the design number'
                      : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _categoryId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Knit type *'),
                  items: widget.categories
                      .map(
                        (category) => DropdownMenuItem(
                          value: category.id,
                          child: Text(category.name),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _categoryId = value),
                  validator: (value) =>
                      value == null ? 'Choose a knit type' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'Design name (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => _pickFile(image: false),
                  icon: const Icon(Icons.upload_file),
                  label: Text(_file?.name ?? 'Choose combined machine file *'),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 5),
                  child: Text(
                    'Maximum file size: 24 MB',
                    style: TextStyle(color: BBTheme.muted, fontSize: 11),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _pickFile(image: true),
                  icon: const Icon(Icons.image_outlined),
                  label: Text(_preview?.name ?? 'Choose preview image *'),
                ),
                if (_preview?.bytes != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.memory(
                        _preview!.bytes!,
                        height: 110,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: () async {
            if (!_form.currentState!.validate()) return;
            if (_file == null) {
              setState(() => _error = 'Choose the combined machine file.');
              return;
            }
            if (_preview == null) {
              setState(
                () => _error = 'Choose a preview image for this design.',
              );
              return;
            }
            try {
              final bytes = _file!.bytes;
              final previewBytes = _preview?.bytes;
              if (bytes == null) {
                setState(
                  () => _error =
                      'Could not read the selected file. Please choose it again.',
                );
                return;
              }
              if (previewBytes == null) {
                setState(
                  () => _error =
                      'Could not read the preview image. Please choose it again.',
                );
                return;
              }
              final previewType = _imageType(_preview?.extension);
              if (previewType == null) {
                setState(
                  () => _error =
                      'Preview must be a PNG, JPEG, WebP or GIF image.',
                );
                return;
              }
              if (bytes.length > 24 * 1024 * 1024) {
                setState(
                  () =>
                      _error = 'The combined machine file must be under 24 MB.',
                );
                return;
              }
              if ((previewBytes?.length ?? 0) > 5 * 1024 * 1024) {
                setState(
                  () => _error = 'The preview image must be under 5 MB.',
                );
                return;
              }
              if (!context.mounted) return;
              Navigator.pop(
                context,
                _NewDesign(
                  designNo: _designNo.text.trim(),
                  machineType: widget.machineType,
                  knitCategoryId: _categoryId!,
                  name: _name.text.trim(),
                  notes: _notes.text.trim(),
                  fileName: _file!.name,
                  fileBytes: bytes,
                  previewName: _preview?.name,
                  previewBytes: previewBytes,
                  previewType: previewType,
                ),
              );
            } catch (_) {
              setState(
                () => _error =
                    'Could not read the selected file. Please choose it again.',
              );
            }
          },
          icon: const Icon(Icons.save_outlined),
          label: const Text('Save design'),
        ),
      ],
    );
  }

  String? _imageType(String? extension) => switch (extension?.toLowerCase()) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    _ => null,
  };
}

class _AddKnitTypeDialog extends StatefulWidget {
  const _AddKnitTypeDialog();

  @override
  State<_AddKnitTypeDialog> createState() => _AddKnitTypeDialogState();
}

class _AddKnitTypeDialogState extends State<_AddKnitTypeDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: BBTheme.panel,
    title: const Text('Add knit type'),
    content: SizedBox(
      width: 400,
      child: Form(
        key: _form,
        child: TextFormField(
          controller: _name,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Knit type name',
            hintText: 'For example, Rib or Pique',
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Enter a knit type name'
              : null,
          onFieldSubmitted: (_) {
            if (_form.currentState!.validate()) {
              Navigator.pop(context, _name.text.trim());
            }
          },
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, _name.text.trim());
          }
        },
        icon: const Icon(Icons.add),
        label: const Text('Add knit type'),
      ),
    ],
  );
}

class _MessageState extends StatelessWidget {
  final IconData icon;
  final String title, message;
  final Widget action;
  const _MessageState({
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
  });
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(36),
    decoration: BoxDecoration(
      color: BBTheme.panel,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: BBTheme.border),
    ),
    child: Column(
      children: [
        Icon(icon, size: 42, color: BBTheme.muted),
        const SizedBox(height: 12),
        Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: BBTheme.muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        action,
      ],
    ),
  );
}
