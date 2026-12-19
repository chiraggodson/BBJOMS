import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'dashboard_screen.dart';
import 'parties_screen.dart';
import 'yarn_screen.dart';
import 'job_orders_screen.dart';
import 'sampling_screen.dart';
import 'production_screen.dart';
import 'machines_screen.dart';
import 'designs_screen.dart';
import 'fabric_screen.dart';
import 'inventory_screen.dart';
import 'reports_screen.dart';
import 'dispatch_screen.dart';
import 'fabric_sales_screen.dart';
import 'daily_routine_dialog.dart';
import 'my_tasks_screen.dart';
import 'settings_screen.dart';
import 'app_config.dart';
import 'services/api_http.dart';
import 'services/auth_session.dart';
import 'auth_screen.dart';

void main() {
  runApp(const BBJOMSApp());
}

class BBJOMSApp extends StatelessWidget {
  const BBJOMSApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BBJOMS — B&B KnitFab',
      debugShowCheckedModeBanner: false,
      theme: BBTheme.dark(),
      home: const AuthGate(),
    );
  }
}

class BBJOMSShell extends StatefulWidget {
  final String financialYearName;
  final VoidCallback onLogout;

  const BBJOMSShell({
    super.key,
    required this.financialYearName,
    required this.onLogout,
  });

  @override
  State<BBJOMSShell> createState() => _BBJOMSShellState();
}

class _BBJOMSShellState extends State<BBJOMSShell> {
  int _selectedIndex = 14;
  bool _dailyChecklistEnabled = true;
  bool? _serverConnected;
  DateTime _clock = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _serverTimeBase;
  final Stopwatch _serverClock = Stopwatch();
  bool _serverTimeSynced = false;
  Timer? _clockTimer;
  Timer? _healthTimer;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final base = _serverTimeBase;
      if (mounted && base != null) {
        setState(() => _clock = base.add(_serverClock.elapsed).toLocal());
      }
    });
    _checkServer();
    _healthTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _checkServer(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_dailyChecklistEnabled) _showDailyRoutine();
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _healthTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkServer() async {
    var connected = false;
    DateTime? sampledServerTime;
    final requestTimer = Stopwatch()..start();
    try {
      final response = await ApiHttp.get(
        Uri.parse(
          '${AppConfig.apiBaseUrl.replaceFirst(RegExp(r'/api/?$'), '')}/api/health',
        ),
      );
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body is Map) {
          connected = body['success'] == true;
          sampledServerTime = DateTime.tryParse(body['serverTime']?.toString() ?? '')?.toUtc();
        }
      }
    } catch (_) {
      connected = false;
    }
    requestTimer.stop();
    if (sampledServerTime != null) {
      sampledServerTime = sampledServerTime.add(
        Duration(milliseconds: requestTimer.elapsedMilliseconds ~/ 2),
      );
    }
    if (mounted) {
      setState(() {
        _serverConnected = connected;
        if (sampledServerTime != null) {
          _serverTimeBase = sampledServerTime;
          _serverClock
            ..reset()
            ..start();
          _clock = sampledServerTime.toLocal();
          _serverTimeSynced = true;
        }
      });
    }
  }
  String get _clockText => _serverTimeSynced
      ? '${_clock.hour.toString().padLeft(2, '0')}:${_clock.minute.toString().padLeft(2, '0')}'
      : '--:--';

  String get _dateText => _serverTimeSynced
      ? '${_clock.day.toString().padLeft(2, '0')}/${_clock.month.toString().padLeft(2, '0')}/${_clock.year}'
      : '--/--/----';
  String get _userInitial {
    final name =
        '${AuthSession.user['displayName'] ?? AuthSession.user['username'] ?? 'A'}'
            .trim();
    return name.isEmpty ? 'A' : name.substring(0, 1).toUpperCase();
  }

  Future<void> _openSearch() async {
    final selected = await showSearch<_NavigationItem?>(
      context: context,
      delegate: _ModuleSearchDelegate(_navigationItems),
    );
    if (selected == null || !mounted) return;
    setState(() => _selectedIndex = _navigationItems.indexOf(selected));
  }

  void _showProfile() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('User profile'),
        content: Row(
          children: [
            CircleAvatar(
              backgroundColor: BBTheme.red,
              child: Text(
                _userInitial,
                style: const TextStyle(color: Colors.white),
              ),
            ),
            SizedBox(width: 14),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${AuthSession.user['displayName'] ?? 'Admin'}',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 3),
                Text(
                  (AuthSession.user['roles'] as List? ?? const []).join(', '),
                  style: TextStyle(color: BBTheme.muted),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showDailyRoutine() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => DailyRoutineDialog(
        onOpenModule: (index) {
          Navigator.of(dialogContext).pop();
          if (mounted) setState(() => _selectedIndex = index);
        },
      ),
    );
  }

  final List<_NavigationItem> _navigationItems = const [
    _NavigationItem(
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard,
      label: 'Dashboard',
    ),
    _NavigationItem(
      icon: Icons.people_outline,
      selectedIcon: Icons.people,
      label: 'Parties',
    ),
    _NavigationItem(
      icon: Icons.inventory_2_outlined,
      selectedIcon: Icons.inventory_2,
      label: 'Yarn',
    ),
    _NavigationItem(
      icon: Icons.assignment_outlined,
      selectedIcon: Icons.assignment,
      label: 'Job Orders',
    ),
    _NavigationItem(
      icon: Icons.science_outlined,
      selectedIcon: Icons.science,
      label: 'Sampling',
    ),
    _NavigationItem(
      icon: Icons.precision_manufacturing_outlined,
      selectedIcon: Icons.precision_manufacturing,
      label: 'Production',
    ),
    _NavigationItem(
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings,
      label: 'Machines',
    ),
    _NavigationItem(
      icon: Icons.texture_outlined,
      selectedIcon: Icons.texture,
      label: 'Designs',
    ),
    _NavigationItem(
      icon: Icons.layers_outlined,
      selectedIcon: Icons.layers,
      label: 'Fabric',
    ),
    _NavigationItem(
      icon: Icons.warehouse_outlined,
      selectedIcon: Icons.warehouse,
      label: 'Inventory',
    ),
    _NavigationItem(
      icon: Icons.local_shipping_outlined,
      selectedIcon: Icons.local_shipping,
      label: 'Dispatch',
    ),
    _NavigationItem(
      icon: Icons.shopping_bag_outlined,
      selectedIcon: Icons.shopping_bag,
      label: 'Fabric Sales',
    ),
    _NavigationItem(
      icon: Icons.bar_chart_outlined,
      selectedIcon: Icons.bar_chart,
      label: 'Reports',
    ),
    _NavigationItem(
      icon: Icons.tune_outlined,
      selectedIcon: Icons.tune,
      label: 'Settings',
    ),
    _NavigationItem(
      icon: Icons.checklist_outlined,
      selectedIcon: Icons.checklist,
      label: 'My Tasks',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;

    if (width < 600) {
      return Scaffold(
        backgroundColor: BBTheme.canvas,
        appBar: _buildMobileAppBar(),
        drawer: _buildMobileDrawer(),
        body: SafeArea(top: false, child: _buildResponsivePage()),
      );
    }

    if (width < 1200) {
      final compact = width < 900;
      return Scaffold(
        backgroundColor: BBTheme.canvas,
        body: SafeArea(
          child: Row(
            children: [
              _buildTabletRail(compact),
              Expanded(
                child: Column(
                  children: [
                    _buildTopBar(compact: compact),
                    Expanded(child: _buildResponsivePage()),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: BBTheme.canvas,
      body: Row(
        children: [
          _buildSidebar(false),
          Expanded(
            child: Column(
              children: [
                _buildTopBar(),
                Expanded(child: _buildResponsivePage()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildMobileAppBar() {
    return AppBar(
      titleSpacing: 12,
      backgroundColor: BBTheme.black2,
      title: Row(
        children: [
          Image.asset(
            'assets/logo.png',
            width: 32,
            height: 32,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.factory, color: BBTheme.red),
          ),
          const SizedBox(width: 8),
          const Flexible(
            child: Text(
              'B&B KnitFab',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          onPressed: _openSearch,
          tooltip: 'Search',
          icon: const Icon(Icons.search),
        ),
        IconButton(
          onPressed: _showDailyRoutine,
          tooltip: 'Daily updates',
          icon: const Icon(Icons.checklist),
        ),
        PopupMenuButton<String>(
          tooltip: 'User account',
          onSelected: (value) {
            if (value == 'profile') _showProfile();
            if (value == 'settings') setState(() => _selectedIndex = 13);
            if (value == 'logout') widget.onLogout();
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'profile',
              child: Text(
                'Profile · ${AuthSession.user['displayName'] ?? 'User'}',
              ),
            ),
            const PopupMenuItem(value: 'settings', child: Text('Settings')),
            const PopupMenuItem(value: 'logout', child: Text('Sign out')),
          ],
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: CircleAvatar(
              radius: 15,
              backgroundColor: BBTheme.red,
              child: Text(
                'A',
                style: TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ),
        ),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(28),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              const Icon(Icons.access_time, size: 14, color: BBTheme.muted),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  '$_clockText  ·  $_dateText  ·  ${widget.financialYearName}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: BBTheme.muted, fontSize: 11),
                ),
              ),
              const Spacer(),
              Icon(
                Icons.circle,
                size: 8,
                color: _serverConnected == true
                    ? BBTheme.green
                    : BBTheme.redLight,
              ),
              const SizedBox(width: 6),
              Text(
                _serverConnected == null
                    ? 'CHECKING SERVER'
                    : _serverConnected!
                    ? 'SERVER CONNECTED'
                    : 'SERVER OFFLINE',
                style: TextStyle(
                  color: _serverConnected == true
                      ? BBTheme.green
                      : BBTheme.redLight,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabletRail(bool compact) {
    return Container(
      width: compact ? 76 : 104,
      color: BBTheme.black,
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 12),
            Image.asset(
              'assets/logo.png',
              width: compact ? 44 : 56,
              height: compact ? 44 : 56,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) =>
                  const Icon(Icons.factory, color: BBTheme.redLight, size: 32),
            ),
            const SizedBox(height: 12),
            Container(
              height: 1,
              margin: const EdgeInsets.symmetric(horizontal: 14),
              color: BBTheme.black3,
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: _navigationItems.length,
                itemBuilder: (context, index) {
                  final item = _navigationItems[index];
                  final selected = index == _selectedIndex;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Tooltip(
                      message: item.label,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(7),
                          onTap: () => setState(() => _selectedIndex = index),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            height: 54,
                            decoration: BoxDecoration(
                              color: selected
                                  ? BBTheme.red
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: compact
                                ? Center(
                                    child: Icon(
                                      selected ? item.selectedIcon : item.icon,
                                      size: 22,
                                      color: selected
                                          ? Colors.white
                                          : const Color(0xFF9A9A9A),
                                    ),
                                  )
                                : Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        selected
                                            ? item.selectedIcon
                                            : item.icon,
                                        size: 21,
                                        color: selected
                                            ? Colors.white
                                            : const Color(0xFF9A9A9A),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: selected
                                              ? Colors.white
                                              : const Color(0xFFB5B5B5),
                                          fontSize: 10,
                                          fontWeight: selected
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebar(bool compact) {
    return Container(
      width: compact ? 88 : 260,
      color: BBTheme.black,
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 12),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 18),
              child: compact
                  ? Image.asset(
                      'assets/logo.png',
                      width: 48,
                      height: 48,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.factory,
                        color: BBTheme.redLight,
                        size: 32,
                      ),
                    )
                  : Row(
                      children: [
                        Image.asset(
                          'assets/logo.png',
                          width: 58,
                          height: 58,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.factory,
                            color: BBTheme.redLight,
                            size: 32,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'B&B KnitFab',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'ERP SYSTEM',
                                style: TextStyle(
                                  color: Color(0xFFB8B8B8),
                                  fontSize: 10,
                                  letterSpacing: 1.8,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 18),
            Container(
              height: 1,
              margin: const EdgeInsets.symmetric(horizontal: 18),
              color: BBTheme.black3,
            ),
            const SizedBox(height: 18),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: _navigationItems.length,
                itemBuilder: (context, index) {
                  final item = _navigationItems[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: _SidebarItem(
                      item: item,
                      selected: index == _selectedIndex,
                      compact: compact,
                      onTap: () => setState(() => _selectedIndex = index),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileDrawer() {
    return Drawer(
      backgroundColor: BBTheme.black,
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 18),
            Image.asset(
              'assets/logo.png',
              width: 82,
              height: 82,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) =>
                  const Icon(Icons.factory, color: BBTheme.redLight, size: 48),
            ),
            const SizedBox(height: 8),
            const Text(
              'B&B KnitFab',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'ERP SYSTEM',
              style: TextStyle(
                color: Color(0xFF9A9A9A),
                fontSize: 12,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 24),
            Expanded(
              child: ListView.builder(
                itemCount: _navigationItems.length,
                itemBuilder: (_, index) {
                  final item = _navigationItems[index];
                  final selected = index == _selectedIndex;
                  return ListTile(
                    minVerticalPadding: 8,
                    leading: Icon(
                      selected ? item.selectedIcon : item.icon,
                      color: selected ? BBTheme.redLight : Colors.white60,
                    ),
                    title: Text(
                      item.label,
                      style: TextStyle(
                        color: selected ? Colors.white : Colors.white70,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                    selected: selected,
                    selectedTileColor: const Color(0x24C62828),
                    onTap: () {
                      setState(() => _selectedIndex = index);
                      Navigator.pop(context);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Global application bar.
  //
  // Page titles belong to the individual module screens. Keeping the shell
  // responsible only for global controls prevents duplicated headers such as
  // "Reports" / "Inventory" / "Fabric" appearing twice on every page.
  Widget _buildTopBar({bool compact = false}) {
    final serverColor = _serverConnected == true
        ? BBTheme.green
        : BBTheme.redLight;
    final serverLabel = _serverConnected == null
        ? 'CHECKING SERVER'
        : _serverConnected!
        ? 'SERVER CONNECTED'
        : 'SERVER OFFLINE';
    return Container(
      height: 76,
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 24),
      decoration: const BoxDecoration(
        color: BBTheme.black2,
        border: Border(bottom: BorderSide(color: BBTheme.border)),
      ),
      child: Row(
        children: [
          if (compact)
            IconButton(
              onPressed: _openSearch,
              tooltip: 'Search',
              icon: const Icon(Icons.search, color: BBTheme.muted),
            )
          else
            SizedBox(
              width: 260,
              height: 40,
              child: TextField(
                readOnly: true,
                onTap: _openSearch,
                decoration: InputDecoration(
                  hintText: 'Search modules...',
                  prefixIcon: const Icon(Icons.search, size: 19),
                  contentPadding: EdgeInsets.zero,
                  filled: true,
                  fillColor: BBTheme.black3,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                    borderSide: const BorderSide(color: BBTheme.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                    borderSide: const BorderSide(color: BBTheme.border),
                  ),
                ),
              ),
            ),
          const Spacer(),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.access_time, size: 16, color: BBTheme.muted),
              const SizedBox(width: 6),
              Text(
                _clockText,
                style: const TextStyle(
                  color: BBTheme.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: 6),
                Text(
                  _dateText,
                  style: const TextStyle(color: BBTheme.muted, fontSize: 11),
                ),
                const SizedBox(width: 7),
                Text(
                  widget.financialYearName,
                  style: const TextStyle(
                    color: BBTheme.redLight,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(width: 12),
          Tooltip(
            message: serverLabel,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 9, color: serverColor),
                if (!compact) ...[
                  const SizedBox(width: 7),
                  Text(
                    serverLabel,
                    style: TextStyle(
                      color: serverColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: _showDailyRoutine,
            tooltip: 'Daily tasks',
            icon: const Icon(Icons.checklist, color: BBTheme.muted),
          ),
          PopupMenuButton<String>(
            tooltip: 'User account',
            onSelected: (value) {
              if (value == 'profile') _showProfile();
              if (value == 'settings') setState(() => _selectedIndex = 13);
              if (value == 'logout') widget.onLogout();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'profile',
                child: Text(
                  'Profile · ${AuthSession.user['displayName'] ?? 'User'}',
                ),
              ),
              const PopupMenuItem(value: 'settings', child: Text('Settings')),
              const PopupMenuItem(value: 'logout', child: Text('Sign out')),
            ],
            child: CircleAvatar(
              radius: 17,
              backgroundColor: BBTheme.red,
              child: Text(
                _userInitial,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }

  Widget _buildResponsivePage() => LayoutBuilder(
    builder: (context, constraints) {
      final pageWidth = constraints.maxWidth < 1800
          ? constraints.maxWidth
          : 1800.0;
      return Center(
        child: SizedBox(width: pageWidth, child: _buildPage()),
      );
    },
  );
  Widget _buildPage() {
    switch (_selectedIndex) {
      case 0:
        return const DashboardPage();
      case 1:
        return const PartiesPage();
      case 2:
        return const YarnPage();
      case 3:
        return const JobOrdersPage();
      case 4:
        return const SamplingPage();
      case 5:
        return const ProductionPage();
      case 6:
        return const MachinesPage();
      case 7:
        return const DesignsPage();
      case 8:
        return const FabricPage();
      case 9:
        return const InventoryPage();
      case 10:
        return const DispatchPage();
      case 11:
        return const FabricSalesPage();
      case 12:
        return const ReportsPage();
      case 13:
        return SettingsPage(
          serverConnected: _serverConnected,
          apiBaseUrl: AppConfig.apiBaseUrl,
          dailyChecklistEnabled: _dailyChecklistEnabled,
          onDailyChecklistChanged: (value) {
            setState(() => _dailyChecklistEnabled = value);
          },
          onCheckServer: _checkServer,
          isAdministrator: AuthSession.isAdministrator,
        );
      case 14:
        return const MyTasksPage();
      default:
        return const DashboardPage();
    }
  }
}

class _ModuleSearchDelegate extends SearchDelegate<_NavigationItem?> {
  final List<_NavigationItem> items;

  _ModuleSearchDelegate(this.items);

  List<_NavigationItem> get _matches => items
      .where(
        (item) => item.label.toLowerCase().contains(query.trim().toLowerCase()),
      )
      .toList();

  @override
  String get searchFieldLabel => 'Search BBJOMS modules';

  @override
  List<Widget>? buildActions(BuildContext context) => [
    if (query.isNotEmpty)
      IconButton(onPressed: () => query = '', icon: const Icon(Icons.clear)),
  ];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(
    onPressed: () => close(context, null),
    icon: const Icon(Icons.arrow_back),
  );

  @override
  Widget buildResults(BuildContext context) => _buildMatches(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildMatches(context);

  Widget _buildMatches(BuildContext context) {
    final matches = _matches;
    if (matches.isEmpty) {
      return const Center(child: Text('No matching modules'));
    }
    return ListView.builder(
      itemCount: matches.length,
      itemBuilder: (context, index) {
        final item = matches[index];
        return ListTile(
          leading: Icon(item.icon, color: BBTheme.redLight),
          title: Text(item.label),
          trailing: const Icon(Icons.arrow_forward, size: 18),
          onTap: () => close(context, item),
        );
      },
    );
  }
}

class _SidebarItem extends StatelessWidget {
  final _NavigationItem item;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  const _SidebarItem({
    required this.item,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: compact ? item.label : '',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(5),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 50,
            padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 12),
            decoration: BoxDecoration(
              color: selected ? BBTheme.red : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: selected ? null : null,
            ),
            child: Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Icon(
                  selected ? item.selectedIcon : item.icon,
                  size: 20,
                  color: selected ? Colors.white : const Color(0xFF9A9A9A),
                ),
                if (!compact) ...[
                  const SizedBox(width: 12),
                  Text(
                    item.label,
                    style: TextStyle(
                      color: selected ? Colors.white : const Color(0xFFB5B5B5),
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                      letterSpacing: .15,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavigationItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  const _NavigationItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
}
