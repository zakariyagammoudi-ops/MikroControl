import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/mikrotik_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MikroControlProApp());
}

class MikroControlProApp extends StatelessWidget {
  const MikroControlProApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MikroControl Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF090E1A),
        primaryColor: const Color(0xFF38BDF8),
        cardColor: const Color(0xFF11192C),
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: ProDashboard(),
      ),
    );
  }
}

class ProDashboard extends StatefulWidget {
  const ProDashboard({super.key});

  @override
  State<ProDashboard> createState() => _ProDashboardState();
}

class _ProDashboardState extends State<ProDashboard> {
  int _selectedIndex = 0;

  String routerIp = '192.168.88.1';
  String routerUser = 'admin';
  String routerPass = '';
  bool isDemoMode = false;

  int downloadMbps = 15;
  int uploadMbps = 8;
  bool smallPacketsPriority = true;
  bool useCakeAlgorithm = true;
  String wanMode = 'failover';

  bool familySafeEnabled = false;
  final TextEditingController customDomainCtrl = TextEditingController();
  Map<String, bool> blockedApps = {
    'TikTok': false,
    'YouTube': false,
    'Facebook': false,
    'Instagram': false,
    'PUBG': false,
    'Telegram': false,
  };

  String wifiSsid = 'MikroTik-Home';
  bool isOpenWifi = false;
  String wifiPassword = '';
  String deviceSearch = '';

  RouterLiveStatus liveStatus = RouterLiveStatus(
    isConnected: false,
    wan1Up: false,
    wan2Up: false,
    pingMs: 0,
    jitterMs: 0,
    rxMbps: 0,
    txMbps: 0,
    statusMessage: 'جاري البحث التلقائي عن الراوتر...',
  );

  List<ConnectedDevice> connectedDevices = [];
  List<double> rxHistory = List.filled(12, 0.0, growable: true);
  List<double> txHistory = List.filled(12, 0.0, growable: true);
  List<String> alertLogs = [];

  bool? _prevWan1Up;
  bool? _prevWan2Up;
  DateTime _lastJitterAlert = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _liveTimer;
  bool isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadSavedSettings().then((_) => _refreshLiveData());
    _liveTimer = Timer.periodic(const Duration(seconds: 4), (_) => _refreshLiveData());
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    customDomainCtrl.dispose();
    super.dispose();
  }

  MikroTikService get _service => MikroTikService(
        ip: routerIp,
        username: routerUser,
        password: routerPass,
        isDemoMode: isDemoMode,
      );

  void _triggerAlert(String msg, {bool isError = true}) {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.heavyImpact();
    final t = '${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}';
    setState(() {
      alertLogs.insert(0, '[$t] $msg');
      if (alertLogs.length > 15) alertLogs.removeLast();
    });
    _showSnack(msg, isError: isError);
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: isError ? Colors.redAccent : const Color(0xFF0284C7),
      ),
    );
  }

  Future<void> _refreshLiveData() async {
    final status = await _service.fetchLiveStatus();
    if (!mounted) return;

    if (!isDemoMode && status.isConnected) {
      if (_prevWan1Up != null && _prevWan1Up != status.wan1Up) {
        _triggerAlert(
          status.wan1Up ? '✅ عاد الخط الرئيسي (WAN1) للعمل' : '⚠️ انقطع الخط الرئيسي (WAN1) - تم التحويل للاحتياطي',
          isError: !status.wan1Up,
        );
      }
      if (_prevWan2Up != null && _prevWan2Up != status.wan2Up) {
        _triggerAlert(
          status.wan2Up ? '✅ عاد الخط الاحتياطي (WAN2) للعمل' : '⚠️ انقطع الخط الاحتياطي (WAN2)',
          isError: !status.wan2Up,
        );
      }
      if ((status.jitterMs > 45 || status.pingMs > 180) &&
          DateTime.now().difference(_lastJitterAlert).inMinutes >= 2) {
        _lastJitterAlert = DateTime.now();
        _triggerAlert('⚡ تنبيه: الإنترنت غير مستقر (Ping: ${status.pingMs}ms | Jitter: ${status.jitterMs}ms)');
      }
      _prevWan1Up = status.wan1Up;
      _prevWan2Up = status.wan2Up;
    }

    final devs = await _service.fetchConnectedDevices();
    if (!mounted) return;

    setState(() {
      liveStatus = status;
      connectedDevices = devs;
      rxHistory.removeAt(0);
      rxHistory.add(status.rxMbps);
      txHistory.removeAt(0);
      txHistory.add(status.txMbps);
    });
  }

  Future<void> _loadSavedSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      routerIp = prefs.getString('routerIp') ?? '192.168.88.1';
      routerUser = prefs.getString('routerUser') ?? 'admin';
      routerPass = prefs.getString('routerPass') ?? '';
      isDemoMode = prefs.getBool('isDemoMode') ?? false;
      downloadMbps = prefs.getInt('downloadMbps') ?? 15;
      uploadMbps = prefs.getInt('uploadMbps') ?? 8;
      smallPacketsPriority = prefs.getBool('smallPacketsPriority') ?? true;
      useCakeAlgorithm = prefs.getBool('useCakeAlgorithm') ?? true;
      wanMode = prefs.getString('wanMode') ?? 'failover';
      familySafeEnabled = prefs.getBool('familySafeEnabled') ?? false;
      final savedApps = prefs.getString('blockedApps');
      if (savedApps != null) {
        final decoded = Map<String, dynamic>.from(jsonDecode(savedApps));
        decoded.forEach((k, v) => blockedApps[k] = v == true);
      }
      wifiSsid = prefs.getString('wifiSsid') ?? 'MikroTik-Home';
      isOpenWifi = prefs.getBool('isOpenWifi') ?? false;
      wifiPassword = prefs.getString('wifiPassword') ?? '';
    });
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('routerIp', routerIp);
    await prefs.setString('routerUser', routerUser);
    await prefs.setString('routerPass', routerPass);
    await prefs.setBool('isDemoMode', isDemoMode);
    await prefs.setInt('downloadMbps', downloadMbps);
    await prefs.setInt('uploadMbps', uploadMbps);
    await prefs.setBool('smallPacketsPriority', smallPacketsPriority);
    await prefs.setBool('useCakeAlgorithm', useCakeAlgorithm);
    await prefs.setString('wanMode', wanMode);
    await prefs.setBool('familySafeEnabled', familySafeEnabled);
    await prefs.setString('blockedApps', jsonEncode(blockedApps));
    await prefs.setString('wifiSsid', wifiSsid);
    await prefs.setBool('isOpenWifi', isOpenWifi);
    await prefs.setString('wifiPassword', wifiPassword);
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['لوحة التحكم', 'الأجهزة والحصص', 'مراقبة التطبيقات', 'الألعاب والخطين', 'الواي فاي'];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF090E1A),
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titles[_selectedIndex], style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
            Text(
              isDemoMode
                  ? 'وضع المحاكي التجريبي'
                  : (liveStatus.statusMessage.isNotEmpty ? liveStatus.statusMessage : 'راوتر MikroTik'),
              style: TextStyle(
                fontSize: 12,
                color: isDemoMode ? Colors.amberAccent : (liveStatus.isConnected ? Colors.greenAccent : Colors.redAccent),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.notifications_none, color: Colors.white), onPressed: _openAlertsModal),
          IconButton(icon: const Icon(Icons.refresh, color: Colors.white70), onPressed: _refreshLiveData),
          IconButton(icon: const Icon(Icons.compare_arrows, color: Color(0xFF38BDF8)), onPressed: _openConnectionDialog),
        ],
      ),
      body: isLoading ? const Center(child: CircularProgressIndicator(color: Color(0xFF38BDF8))) : _buildTab(),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (i) => setState(() => _selectedIndex = i),
        type: BottomNavigationBarType.fixed,
        backgroundColor: const Color(0xFF0D1424),
        selectedItemColor: const Color(0xFF38BDF8),
        unselectedItemColor: Colors.grey,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.grid_view_rounded), label: 'الرئيسية'),
          BottomNavigationBarItem(icon: Icon(Icons.devices), label: 'الأجهزة'),
          BottomNavigationBarItem(icon: Icon(Icons.apps), label: 'التطبيقات'),
          BottomNavigationBarItem(icon: Icon(Icons.sports_esports), label: 'الألعاب/WAN'),
          BottomNavigationBarItem(icon: Icon(Icons.wifi), label: 'الواي فاي'),
        ],
      ),
    );
  }

  Widget _buildTab() {
    switch (_selectedIndex) {
      case 0:
        return _buildDashboardTab();
      case 1:
        return _buildDevicesTab();
      case 2:
        return _buildAppsTab();
      case 3:
        return _buildGamingWanTab();
      case 4:
        return _buildWifiTab();
      default:
        return _buildDashboardTab();
    }
  }

  Widget _buildDashboardTab() {
    final linked = isDemoMode || liveStatus.isConnected;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: linked ? const Color(0xFF0E2925) : const Color(0xFF2B1218),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: linked ? Colors.greenAccent.withOpacity(0.4) : Colors.redAccent.withOpacity(0.4)),
          ),
          child: Row(
            children: [
              Icon(linked ? Icons.verified : Icons.error_outline, color: linked ? Colors.greenAccent : Colors.redAccent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  linked
                      ? (liveStatus.statusMessage.isNotEmpty ? liveStatus.statusMessage : 'متصل وجاهز للتحكم الفوري')
                      : '${liveStatus.statusMessage} — اضغط أيقونة السهمين في الأعلى',
                  style: TextStyle(color: linked ? Colors.greenAccent : Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _proCard(
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('حالة خطوط الإنترنت الآن', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  InkWell(
                    onTap: _refreshLiveData,
                    child: const Text('فحص الآن ↻', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 13)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _wanBox('الخط الرئيسي (WAN 1)', linked && liveStatus.wan1Up, linked ? '${liveStatus.pingMs}ms' : '--')),
                  const SizedBox(width: 10),
                  Expanded(child: _wanBox('الخط الاحتياطي (WAN 2)', linked && liveStatus.wan2Up, linked ? '${liveStatus.jitterMs}ms' : '--')),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _proCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('حركة البيانات الحية', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  Row(
                    children: [
                      _speedPill('↑ ${linked ? liveStatus.txMbps : 0} Mbps', const Color(0xFF818CF8)),
                      const SizedBox(width: 6),
                      _speedPill('↓ ${linked ? liveStatus.rxMbps : 0} Mbps', const Color(0xFF38BDF8)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(height: 85, width: double.infinity, child: CustomPaint(painter: _TrafficChartPainter(rxHistory, txHistory))),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _proCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(linked ? '${liveStatus.pingMs} ms' : '--', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.greenAccent)),
                    const SizedBox(height: 4),
                    const Text('البنج الحقيقي (Ping)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _proCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${connectedDevices.length}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
                    const SizedBox(height: 4),
                    const Text('الأجهزة المتصلة الآن', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _wanBox(String title, bool up, String metric) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0A101D),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: up ? Colors.greenAccent.withOpacity(0.35) : Colors.redAccent.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(up ? '● متصل' : '● مفصول', style: TextStyle(color: up ? Colors.greenAccent : Colors.redAccent, fontSize: 12, fontWeight: FontWeight.bold)),
              Text(metric, style: const TextStyle(color: Colors.grey, fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _speedPill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold)),
    );
  }

  Widget _buildDevicesTab() {
    final filtered = connectedDevices.where((d) => d.name.toLowerCase().contains(deviceSearch.toLowerCase()) || d.ip.contains(deviceSearch)).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          onChanged: (v) => setState(() => deviceSearch = v),
          decoration: InputDecoration(
            hintText: 'ابحث باسم الجهاز أو IP...',
            prefixIcon: const Icon(Icons.search, color: Colors.grey),
            filled: true,
            fillColor: const Color(0xFF11192C),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          _proCard(child: const Center(child: Padding(padding: EdgeInsets.all(20), child: Text('لا توجد أجهزة متصلة حالياً'))))
        else
          ...filtered.map((dev) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _proCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.wifi, color: Color(0xFF38BDF8)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(dev.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                                Text('${dev.ip} • ${dev.mac}', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                              ],
                            ),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF3B1822), foregroundColor: Colors.redAccent),
                            onPressed: () async {
                              setState(() => isLoading = true);
                              final ok = await _service.runRouterScript('/ip firewall filter add chain=forward src-address=${dev.ip} action=drop comment="MikroControl-Cut-${dev.ip}"');
                              setState(() => isLoading = false);
                              _showSnack(ok ? 'تم قطع الإنترنت عن ${dev.name}' : 'تعذر التنفيذ', isError: !ok);
                            },
                            child: const Text('حظر'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('النشاط الحالي: ${dev.activeApp}', style: const TextStyle(color: Colors.tealAccent, fontSize: 12)),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.tune, size: 18),
                              label: const Text('السرعة والحصة'),
                              onPressed: () => _openQuotaDialog(dev),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.app_blocking, size: 18),
                              label: const Text('تطبيقات الجهاز'),
                              onPressed: () => _openDeviceAppBlockDialog(dev),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
      ],
    );
  }

  void _openQuotaDialog(ConnectedDevice dev) {
    int selectedGb = 2;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: const Color(0xFF11192C),
          title: Text('حصة البيانات اليومية لـ ${dev.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$selectedGb GB يومياً', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
              Slider(value: selectedGb.toDouble(), min: 1, max: 50, divisions: 49, onChanged: (v) => setD(() => selectedGb = v.round())),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                setState(() => isLoading = true);
                final ok = await _service.applyDeviceDailyQuota(targetIp: dev.ip, deviceName: dev.name, quotaGb: selectedGb);
                setState(() => isLoading = false);
                _showSnack(ok ? 'تم تفعيل حصة $selectedGb GB لـ ${dev.name}' : 'تعذر التطبيق', isError: !ok);
              },
              child: const Text('حفظ وتفعيل'),
            ),
          ],
        ),
      ),
    );
  }

  void _openDeviceAppBlockDialog(ConnectedDevice dev) {
    Map<String, bool> devBlocks = {'TikTok': false, 'YouTube': false, 'Facebook': false, 'Instagram': false, 'PUBG': false, 'Telegram': false};
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: const Color(0xFF11192C),
          title: Text('حظر تطبيقات على ${dev.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: devBlocks.keys.map((app) => CheckboxListTile(
                    title: Text(app),
                    value: devBlocks[app],
                    onChanged: (v) => setD(() => devBlocks[app] = v ?? false),
                  )).toList(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                setState(() => isLoading = true);
                final ok = await _service.applyAppBlocking(devBlocks, targetIp: dev.ip);
                setState(() => isLoading = false);
                _showSnack(ok ? 'تم حظر التطبيقات على ${dev.name}' : 'تعذر التطبيق', isError: !ok);
              },
              child: const Text('تطبيق'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAppsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _proCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('حظر وحجب المواقع المخصصة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: customDomainCtrl,
                      decoration: const InputDecoration(hintText: 'مثال: example.com', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
                    onPressed: () async {
                      final domain = customDomainCtrl.text.trim();
                      if (domain.isEmpty) return;
                      setState(() => isLoading = true);
                      final ok = await _service.runRouterScript(
                        '/ip firewall filter add chain=forward protocol=tcp dst-port=443 tls-host="*$domain*" action=drop comment="MikroControl-Custom-$domain"',
                      );
                      setState(() => isLoading = false);
                      customDomainCtrl.clear();
                      _showSnack(ok ? 'تم حجب الموقع $domain' : 'تعذر التطبيق', isError: !ok);
                    },
                    child: const Text('حجب'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('الحماية العائلية (حجب المواقع الضارة 1.1.1.3)'),
                value: familySafeEnabled,
                onChanged: (v) async {
                  setState(() => familySafeEnabled = v);
                  await _saveSettings();
                  if (v) {
                    await _service.runRouterScript('/ip dns set servers=1.1.1.3,1.0.0.3 allow-remote-requests=yes');
                    _showSnack('تم تفعيل الحماية العائلية');
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...blockedApps.keys.map((app) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _proCard(
                child: SwitchListTile(
                  title: Text('حظر تطبيق $app عن كل الشبكة'),
                  value: blockedApps[app]!,
                  onChanged: (v) async {
                    setState(() => blockedApps[app] = v);
                    await _saveSettings();
                  },
                ),
              ),
            )),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7), padding: const EdgeInsets.symmetric(vertical: 14)),
          icon: const Icon(Icons.block),
          label: const Text('تطبيق وحفظ حظر التطبيقات'),
          onPressed: () async {
            setState(() => isLoading = true);
            final ok = await _service.applyAppBlocking(blockedApps);
            setState(() => isLoading = false);
            _showSnack(ok ? 'تم الحفظ والتطبيق بنجاح' : 'تعذر الاتصال بالراوتر', isError: !ok);
          },
        ),
      ],
    );
  }

  Widget _buildGamingWanTab() {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(
            indicatorColor: Color(0xFF38BDF8),
            tabs: [Tab(text: 'تثبيت بنج الألعاب'), Tab(text: 'دمج وفصل الخطين')],
          ),
          Expanded(
            child: TabBarView(
              children: [
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _proCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('تثبيت البنج على 20ms مهما تغيرت السرعة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 12),
                          Text('التحميل: $downloadMbps Mbps'),
                          Slider(value: downloadMbps.toDouble(), min: 1, max: 100, divisions: 99, onChanged: (v) async { setState(() => downloadMbps = v.round()); await _saveSettings(); }),
                          Text('الرفع: $uploadMbps Mbps'),
                          Slider(value: uploadMbps.toDouble(), min: 1, max: 50, divisions: 49, onChanged: (v) async { setState(() => uploadMbps = v.round()); await _saveSettings(); }),
                          ElevatedButton(
                            onPressed: () async {
                              await _saveSettings();
                              setState(() => isLoading = true);
                              final ok = await _service.applyGamingPingOptimization(downloadMbps: downloadMbps, uploadMbps: uploadMbps, prioritizeSmallPackets: smallPacketsPriority, useCake: useCakeAlgorithm);
                              setState(() => isLoading = false);
                              _showSnack(ok ? 'تم تثبيت البنج وحفظ الإعدادات' : 'تعذر الاتصال بالراوتر', isError: !ok);
                            },
                            child: const Text('حفظ وتثبيت البنج في الراوتر'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _proCard(
                      child: Column(
                        children: [
                          RadioListTile<String>(title: const Text('التبديل التلقائي للاحتياطي (WAN1 / WAN2)'), value: 'failover', groupValue: wanMode, onChanged: (v) async { setState(() => wanMode = v!); await _saveSettings(); }),
                          RadioListTile<String>(title: const Text('دمج سرعة الخطين معاً (PCC)'), value: 'merge', groupValue: wanMode, onChanged: (v) async { setState(() => wanMode = v!); await _saveSettings(); }),
                          ElevatedButton(
                            onPressed: () async {
                              await _saveSettings();
                              setState(() => isLoading = true);
                              final ok = await _service.applyWanMode(mode: wanMode);
                              setState(() => isLoading = false);
                              _showSnack(ok ? 'تم تطبيق وضع الخطوط ومخارج LAN (3,4,5)' : 'تعذر الاتصال بالراوتر', isError: !ok);
                            },
                            child: const Text('تطبيق إعدادات الخطوط ومخارج LAN'),
                          ),
                        ],
                      ),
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

  Widget _buildWifiTab() {
    final ssidCtrl = TextEditingController(text: wifiSsid);
    final passCtrl = TextEditingController(text: wifiPassword);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _proCard(
          child: Column(
            children: [
              TextField(controller: ssidCtrl, decoration: const InputDecoration(labelText: 'اسم الشبكة (SSID)'), onChanged: (v) => wifiSsid = v),
              SwitchListTile(title: const Text('شبكة مفتوحة بدون كلمة سر'), value: isOpenWifi, onChanged: (v) async { setState(() => isOpenWifi = v); await _saveSettings(); }),
              if (!isOpenWifi) TextField(controller: passCtrl, decoration: const InputDecoration(labelText: 'كلمة مرور الواي فاي'), onChanged: (v) => wifiPassword = v),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () async {
                  await _saveSettings();
                  setState(() => isLoading = true);
                  final ok = await _service.applyWifiSettings(ssid: wifiSsid, isOpenNetwork: isOpenWifi, password: wifiPassword);
                  setState(() => isLoading = false);
                  _showSnack(ok ? 'تم تحديث الواي فاي' : 'تعذر الاتصال بالراوتر', isError: !ok);
                },
                child: const Text('حفظ وتطبيق الواي فاي'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _openAlertsModal() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF11192C),
        title: const Text('سجل التنبيهات والانقطاعات'),
        content: SizedBox(
          width: double.maxFinite,
          child: alertLogs.isEmpty
              ? const Text('لا توجد تنبيهات حالياً.')
              : ListView.builder(shrinkWrap: true, itemCount: alertLogs.length, itemBuilder: (_, i) => Text(alertLogs[i])),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
      ),
    );
  }

  void _openConnectionDialog() {
    final ipCtrl = TextEditingController(text: routerIp);
    final userCtrl = TextEditingController(text: routerUser);
    final passCtrl = TextEditingController(text: routerPass);
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: const Color(0xFF11192C),
          title: const Text('الاتصال التلقائي بالراوتر'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(title: const Text('الوضع التجريبي'), value: isDemoMode, onChanged: (v) => setD(() => isDemoMode = v)),
                TextField(controller: ipCtrl, decoration: const InputDecoration(labelText: 'IP الراوتر')),
                TextField(controller: userCtrl, decoration: const InputDecoration(labelText: 'اسم المستخدم')),
                TextField(controller: passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () async {
                setState(() {
                  routerIp = ipCtrl.text.trim();
                  routerUser = userCtrl.text.trim();
                  routerPass = passCtrl.text;
                });
                await _saveSettings();
                if (mounted) Navigator.pop(ctx);
                _refreshLiveData();
              },
              child: const Text('اتصال الآن'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _proCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: const Color(0xFF11192C), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white10)),
      child: child,
    );
  }
}

class _TrafficChartPainter extends CustomPainter {
  final List<double> rx;
  final List<double> tx;
  _TrafficChartPainter(this.rx, this.tx);

  @override
  void paint(Canvas canvas, Size size) {
    final rxPaint = Paint()..color = const Color(0xFF38BDF8)..strokeWidth = 2.5..style = PaintingStyle.stroke;
    final txPaint = Paint()..color = const Color(0xFF818CF8)..strokeWidth = 2.0..style = PaintingStyle.stroke;
    _drawLine(canvas, size, rx, rxPaint);
    _drawLine(canvas, size, tx, txPaint);
  }

  void _drawLine(Canvas canvas, Size size, List<double> data, Paint paint) {
    if (data.length < 2) return;
    final maxVal = data.reduce((a, b) => a > b ? a : b);
    final top = maxVal <= 0 ? 1.0 : maxVal * 1.2;
    final path = Path();
    for (int i = 0; i < data.length; i++) {
      final x = (i / (data.length - 1)) * size.width;
      final y = size.height - ((data[i] / top) * size.height);
      if (i == 0) path.moveTo(x, y); else path.lineTo(x, y);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
