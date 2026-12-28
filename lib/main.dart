import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/mikrotik_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MikroControlApp());
}

class MikroControlApp extends StatelessWidget {
  const MikroControlApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MikroControl',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A101D),
        primaryColor: const Color(0xFF38BDF8),
        cardColor: const Color(0xFF131C2E),
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: MainDashboard(),
      ),
    );
  }
}

class MainDashboard extends StatefulWidget {
  const MainDashboard({super.key});

  @override
  State<MainDashboard> createState() => _MainDashboardState();
}

class _MainDashboardState extends State<MainDashboard> {
  int _selectedIndex = 0;

  String routerIp = '192.168.88.1';
  String routerUser = 'admin';
  String routerPass = '';
  bool isDemoMode = true;

  int downloadMbps = 15;
  int uploadMbps = 8;
  bool smallPacketsPriority = true;
  bool useCakeAlgorithm = true;

  String wanMode = 'failover';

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

  RouterLiveStatus liveStatus = RouterLiveStatus(
    isConnected: false,
    wan1Up: false,
    wan2Up: false,
    pingMs: 0,
    jitterMs: 0,
    rxMbps: 0,
    txMbps: 0,
  );
  List<ConnectedDevice> connectedDevices = [];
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
    _liveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _refreshLiveData());
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    super.dispose();
  }

  void _triggerAlert(String title, {bool isError = true}) {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.heavyImpact();
    final timeStr = '${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}';
    setState(() {
      alertLogs.insert(0, '[$timeStr] $title');
      if (alertLogs.length > 10) alertLogs.removeLast();
    });
    _showMsg(title, isError: isError);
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
        _triggerAlert('⚡ تنبيه: تذبذب وتقطيع في الإنترنت (Ping: ${status.pingMs}ms | Jitter: ${status.jitterMs}ms)');
      }
      _prevWan1Up = status.wan1Up;
      _prevWan2Up = status.wan2Up;
    }

    final devs = await _service.fetchConnectedDevices();
    if (!mounted) return;

    setState(() {
      liveStatus = status;
      connectedDevices = devs;
    });
  }

  Future<void> _loadSavedSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      routerIp = prefs.getString('routerIp') ?? '192.168.88.1';
      routerUser = prefs.getString('routerUser') ?? 'admin';
      routerPass = prefs.getString('routerPass') ?? '';
      isDemoMode = prefs.getBool('isDemoMode') ?? true;

      downloadMbps = prefs.getInt('downloadMbps') ?? 15;
      uploadMbps = prefs.getInt('uploadMbps') ?? 8;
      smallPacketsPriority = prefs.getBool('smallPacketsPriority') ?? true;
      useCakeAlgorithm = prefs.getBool('useCakeAlgorithm') ?? true;

      wanMode = prefs.getString('wanMode') ?? 'failover';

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
    await prefs.setString('blockedApps', jsonEncode(blockedApps));

    await prefs.setString('wifiSsid', wifiSsid);
    await prefs.setBool('isOpenWifi', isOpenWifi);
    await prefs.setString('wifiPassword', wifiPassword);
  }

  MikroTikService get _service => MikroTikService(
        ip: routerIp,
        username: routerUser,
        password: routerPass,
        isDemoMode: isDemoMode,
      );

  void _showMsg(String text, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: isError ? Colors.redAccent : const Color(0xFF0284C7),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A101D),
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_getTitle(), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            Text(
              isDemoMode
                  ? 'وضع تجريبي (اضغط أيقونة الاتصال للربط بالراوتر)'
                  : (liveStatus.isConnected ? 'متصل فعلياً ($routerIp) • RouterOS v7' : 'غير متصل بالراوتر ($routerIp)'),
              style: TextStyle(
                fontSize: 12,
                color: isDemoMode ? Colors.amberAccent : (liveStatus.isConnected ? Colors.greenAccent : Colors.redAccent),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh, color: Colors.white70), onPressed: _refreshLiveData),
          IconButton(icon: const Icon(Icons.settings_ethernet, color: Color(0xFF38BDF8)), onPressed: _openRouterConnectionDialog),
        ],
      ),
      body: isLoading ? const Center(child: CircularProgressIndicator(color: Color(0xFF38BDF8))) : _buildBody(),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) => setState(() => _selectedIndex = index),
        type: BottomNavigationBarType.fixed,
        backgroundColor: const Color(0xFF0D1526),
        selectedItemColor: const Color(0xFF38BDF8),
        unselectedItemColor: Colors.grey,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.dashboard_outlined), label: 'الرئيسية'),
          BottomNavigationBarItem(icon: Icon(Icons.devices), label: 'الأجهزة'),
          BottomNavigationBarItem(icon: Icon(Icons.grid_view), label: 'التطبيقات'),
          BottomNavigationBarItem(icon: Icon(Icons.sports_esports), label: 'الألعاب/WAN'),
          BottomNavigationBarItem(icon: Icon(Icons.wifi), label: 'الواي فاي'),
        ],
      ),
    );
  }

  String _getTitle() {
    const titles = [
      'مراقبة الخطين والأداء الحي',
      'الأجهزة المتصلة والجيجات',
      'حظر التطبيقات العام',
      'الألعاب والخطين',
      'إعدادات الواي فاي',
    ];
    return titles[_selectedIndex];
  }

  Widget _buildBody() {
    switch (_selectedIndex) {
      case 0:
        return _buildHomeTab();
      case 1:
        return _buildDevicesTab();
      case 2:
        return _buildAppsTab();
      case 3:
        return _buildGamingAndWanTab();
      case 4:
        return _buildWifiTab();
      default:
        return _buildHomeTab();
    }
  }

  Widget _buildHomeTab() {
    final notLinked = !isDemoMode && !liveStatus.isConnected;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (notLinked)
          _card(
            child: const Text(
              'التطبيق غير متصل بالراوتر حالياً. تأكد من اتصالك بالشبكة وتفعيل /ip service enable www.',
              style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold),
            ),
          ),
        if (notLinked) const SizedBox(height: 12),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('حالة الخطين المباشرة (Real-Time)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _wanStatusTile('الخط الرئيسي (WAN1)', notLinked ? false : liveStatus.wan1Up)),
                  const SizedBox(width: 10),
                  Expanded(child: _wanStatusTile('الخط الاحتياطي (WAN2)', notLinked ? false : liveStatus.wan2Up)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('القياس الحي للبنج والاستقرار والسحب', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _statBox('البنج الحقيقي', notLinked ? '--' : '${liveStatus.pingMs} ms', liveStatus.pingMs <= 60 ? Colors.greenAccent : Colors.orangeAccent),
                  _statBox('التذبذب (Jitter)', notLinked ? '--' : '${liveStatus.jitterMs} ms', liveStatus.jitterMs <= 25 ? Colors.greenAccent : Colors.redAccent),
                  _statBox('السحب الحي', notLinked ? '--' : '${liveStatus.rxMbps} Mbps', const Color(0xFF38BDF8)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('سجل التنبيهات والانقطاعات المباشر', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (alertLogs.isEmpty)
                const Text('لا توجد انقطاعات أو تذبذبات مسجلة حالياً.', style: TextStyle(color: Colors.grey, fontSize: 13))
              else
                ...alertLogs.map((log) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(log, style: const TextStyle(fontSize: 13, color: Colors.amberAccent)),
                    )),
            ],
          ),
        ),
      ],
    );
  }

  Widget _wanStatusTile(String title, bool isUp) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0A101D),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isUp ? Colors.greenAccent.withOpacity(0.5) : Colors.redAccent.withOpacity(0.5)),
      ),
      child: Column(
        children: [
          Icon(isUp ? Icons.check_circle : Icons.cancel, color: isUp ? Colors.greenAccent : Colors.redAccent, size: 28),
          const SizedBox(height: 6),
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(isUp ? 'يعمل ومستقر' : 'متوقف / مفصول', style: TextStyle(fontSize: 12, color: isUp ? Colors.greenAccent : Colors.redAccent)),
        ],
      ),
    );
  }

  Widget _buildDevicesTab() {
    if (isDemoMode) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'أنت في الوضع التجريبي. اضغط على أيقونة الاتصال في الأعلى وأطفئ الوضع التجريبي لعرض الأجهزة الحقيقية المتصلة بالراوتر.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.amberAccent, fontSize: 15),
          ),
        ),
      );
    }
    if (connectedDevices.isEmpty) {
      return const Center(child: Text('لا توجد أجهزة متصلة حالياً أو تعذر الاتصال بالراوتر'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: connectedDevices.length,
      itemBuilder: (context, i) {
        final dev = connectedDevices[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(backgroundColor: Color(0xFF1E293B), child: Icon(Icons.smartphone, color: Color(0xFF38BDF8))),
                  title: Text(dev.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('IP: ${dev.ip}\nالنشاط الحالي: ${dev.activeApp}'),
                ),
                const Divider(color: Colors.white12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.data_usage, size: 18, color: Color(0xFF38BDF8)),
                        label: const Text('تحديد جيجات يومية', style: TextStyle(fontSize: 12)),
                        onPressed: () => _openQuotaDialog(dev),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.block, size: 18, color: Colors.redAccent),
                        label: const Text('حظر تطبيقات عليه', style: TextStyle(fontSize: 12, color: Colors.redAccent)),
                        onPressed: () => _openDeviceAppBlockDialog(dev),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openQuotaDialog(ConnectedDevice dev) {
    int selectedGb = 2;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF131C2E),
          title: Text('حصة البيانات اليومية لـ ${dev.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('عند تجاوز هذه الجيجات تضعف سرعة الجهاز إلى 256k وتعود السرعة الكاملة الساعة 12:00 ليلاً:'),
              const SizedBox(height: 16),
              Text('$selectedGb GB يومياً', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
              Slider(value: selectedGb.toDouble(), min: 1, max: 50, divisions: 49, onChanged: (v) => setDialogState(() => selectedGb = v.round())),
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
                _showMsg(ok ? 'تم تحديد $selectedGb GB يومياً لـ ${dev.name}' : 'تعذر التطبيق على الراوتر', isError: !ok);
              },
              child: const Text('تفعيل الحصة'),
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
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF131C2E),
          title: Text('حظر تطبيقات على ${dev.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: devBlocks.keys.map((app) => CheckboxListTile(
                    title: Text(app),
                    value: devBlocks[app],
                    activeColor: Colors.redAccent,
                    onChanged: (v) => setDialogState(() => devBlocks[app] = v ?? false),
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
                _showMsg(ok ? 'تم تطبيق الحظر المخصص على ${dev.name}' : 'تعذر التطبيق على الراوتر', isError: !ok);
              },
              child: const Text('تطبيق الحظر'),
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
        ...blockedApps.keys.map((app) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _card(
                child: SwitchListTile(
                  title: Text('حظر تطبيق $app عن كل الشبكة', style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(blockedApps[app]! ? 'محظور عن جميع الأجهزة' : 'مسموح بالعمل'),
                  activeColor: Colors.redAccent,
                  value: blockedApps[app]!,
                  onChanged: (val) async {
                    setState(() => blockedApps[app] = val);
                    await _saveSettings();
                  },
                ),
              ),
            )),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7), padding: const EdgeInsets.symmetric(vertical: 14)),
          icon: const Icon(Icons.block),
          label: const Text('تطبيق وحفظ قواعد الحظر على الراوتر', style: TextStyle(fontSize: 16)),
          onPressed: () async {
            setState(() => isLoading = true);
            final ok = await _service.applyAppBlocking(blockedApps);
                _showMsg(ok ? 'تم حفظ وتطبيق حظر التطبيقات بنجاح' : 'تعذر الاتصال بالراوتر', isError: !ok);
          },
        ),
      ],
    );
  }

  Widget _buildGamingAndWanTab() {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(
            indicatorColor: Color(0xFF38BDF8),
            labelColor: Color(0xFF38BDF8),
            unselectedLabelColor: Colors.grey,
            tabs: [
              Tab(icon: Icon(Icons.sports_esports), text: 'تثبيت بنج الألعاب'),
              Tab(icon: Icon(Icons.call_split), text: 'دمج وفصل الخطين'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('تثبيت البنج على 20ms (محاكاة استقرار ليبيانا)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('إجمالي التحميل (Download)', style: TextStyle(fontSize: 15)),
                              Text('$downloadMbps Mbps', style: const TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 16)),
                            ],
                          ),
                          Slider(
                            value: downloadMbps.toDouble(),
                            min: 1,
                            max: 100,
                            divisions: 99,
                            activeColor: const Color(0xFF38BDF8),
                            onChanged: (val) async {
                              setState(() => downloadMbps = val.round());
                              await _saveSettings();
                            },
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('إجمالي الرفع (Upload)', style: TextStyle(fontSize: 15)),
                              Text('$uploadMbps Mbps', style: const TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 16)),
                            ],
                          ),
                          Slider(
                            value: uploadMbps.toDouble(),
                            min: 1,
                            max: 50,
                            divisions: 49,
                            activeColor: const Color(0xFF38BDF8),
                            onChanged: (val) async {
                              setState(() => uploadMbps = val.round());
                              await _saveSettings();
                            },
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('أولوية الحزم الصغيرة (ACK / ICMP / DNS)'),
                            value: smallPacketsPriority,
                            activeColor: const Color(0xFF38BDF8),
                            onChanged: (val) async {
                              setState(() => smallPacketsPriority = val);
                              await _saveSettings();
                            },
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('خوارزمية CAKE المزدوجة لمنع ارتفاع البنق'),
                            value: useCakeAlgorithm,
                            activeColor: const Color(0xFF38BDF8),
                            onChanged: (val) async {
                              setState(() => useCakeAlgorithm = val);
                              await _saveSettings();
                            },
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7), padding: const EdgeInsets.symmetric(vertical: 14)),
                              icon: const Icon(Icons.bolt),
                              label: const Text('حفظ وتثبيت البنج على 20ms في الراوتر', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                              onPressed: () async {
                                await _saveSettings();
                                setState(() => isLoading = true);
                                final ok = await _service.applyGamingPingOptimization(
                                  downloadMbps: downloadMbps,
                                  uploadMbps: uploadMbps,
                                  prioritizeSmallPackets: smallPacketsPriority,
                                  useCake: useCakeAlgorithm,
                                );
                                setState(() => isLoading = false);
                                _showMsg(ok ? 'تم حفظ الإعدادات وتثبيت البنج بنجاح!' : 'تعذر الاتصال بالراوتر', isError: !ok);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('وضع عمل خطي الإنترنت (WAN1 & WAN2)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          RadioListTile<String>(
                            title: const Text('التبديل التلقائي للاحتياطي (WAN1 رئيسي / WAN2 احتياطي)'),
                            subtitle: const Text('يحوّل تلقائياً لـ WAN2 عند انقطاع الإنترنت أو وصول البنق 2000ms'),
                            value: 'failover',
                            groupValue: wanMode,
                            activeColor: const Color(0xFF38BDF8),
                            onChanged: (val) async {
                              setState(() => wanMode = val!);
                              await _saveSettings();
                            },
                          ),
                          RadioListTile<String>(
                            title: const Text('دمج سرعة الخطين معاً (PCC Load Balancing)'),
                            subtitle: const Text('يدمج الخطين لمضاعفة السرعة مع ضمان عمل مخارج LAN (3, 4, 5)'),
                            value: 'merge',
                            groupValue: wanMode,
                            activeColor: const Color(0xFF38BDF8),
                            onChanged: (val) async {
                              setState(() => wanMode = val!);
                              await _saveSettings();
                            },
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7), padding: const EdgeInsets.symmetric(vertical: 14)),
                              icon: const Icon(Icons.sync_alt),
                              label: const Text('تطبيق إعدادات الخطوط ومخارج LAN (3,4,5)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                              onPressed: () async {
                                await _saveSettings();
                                setState(() => isLoading = true);
                                final ok = await _service.applyWanMode(mode: wanMode);
                                setState(() => isLoading = false);
                                _showMsg(ok ? 'تم تفعيل وضع الخطوط ومخارج LAN بنجاح!' : 'تعذر الاتصال بالراوتر', isError: !ok);
                              },
                            ),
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
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('إعدادات الشبكة اللاسلكية (Wi-Fi)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              TextField(controller: ssidCtrl, decoration: const InputDecoration(labelText: 'اسم الشبكة (SSID)', border: OutlineInputBorder()), onChanged: (v) => wifiSsid = v),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('شبكة مفتوحة بدون كلمة سر (Open Wi-Fi)'),
                value: isOpenWifi,
                activeColor: const Color(0xFF38BDF8),
                onChanged: (val) async {
                  setState(() => isOpenWifi = val);
                  await _saveSettings();
                },
                  ),
                if (!isOpenWifi) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: passCtrl,
                    decoration: const InputDecoration(labelText: 'كلمة مرور الواي فاي (8 أحرف على الأقل)', border: OutlineInputBorder()),
                    onChanged: (v) => wifiPassword = v,
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7), padding: const EdgeInsets.symmetric(vertical: 14)),
                    icon: const Icon(Icons.wifi_protected_setup),
                    label: const Text('حفظ وتطبيق إعدادات الواي فاي', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                    onPressed: () async {
                      await _saveSettings();
                      setState(() => isLoading = true);
                      final ok = await _service.applyWifiSettings(ssid: wifiSsid, isOpenNetwork: isOpenWifi, password: wifiPassword);
                      setState(() => isLoading = false);
                      _showMsg(ok ? 'تم تحديث إعدادات الواي فاي بنجاح!' : 'تعذر الاتصال بالراوتر', isError: !ok);
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      );
  }

  void _openRouterConnectionDialog() {
    final ipCtrl = TextEditingController(text: routerIp);
    final userCtrl = TextEditingController(text: routerUser);
    final passCtrl = TextEditingController(text: routerPass);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF131C2E),
          title: const Text('بيانات الاتصال براوتر MikroTik'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(title: const Text('الوضع التجريبي (Demo)'), value: isDemoMode, onChanged: (v) => setDialogState(() => isDemoMode = v)),
                TextField(controller: ipCtrl, decoration: const InputDecoration(labelText: 'IP الراوتر (مثلاً 192.168.88.1)')),
                TextField(controller: userCtrl, decoration: const InputDecoration(labelText: 'اسم المستخدم (admin)')),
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
                _showMsg('تم حفظ بيانات الراوتر والاتصال');
              },
              child: const Text('حفظ واتصال'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: const Color(0xFF131C2E), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white10)),
      child: child,
    );
  }

  Widget _statBox(String label, String val, Color color) {
    return Column(
      children: [
        Text(val, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
      ],
    );
  }
}
