import 'dart:convert';
import 'package:flutter/material.dart';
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
  int _selectedIndex = 3;

  String routerIp = '192.168.88.1';
  String routerUser = 'admin';
  String routerPass = '';
  bool isDemoMode = true;

  int downloadMbps = 15;
  int uploadMbps = 8;
  bool smallPacketsPriority = true;
  bool useCakeAlgorithm = true;
  List<String> activeGames = ['PUBG Mobile', 'Free Fire', 'Call of Duty'];

  String wanMode = 'failover';
  int wan1Ratio = 50;
  int wan2Ratio = 50;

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

  bool isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadSavedSettings();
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
      wan1Ratio = prefs.getInt('wan1Ratio') ?? 50;
      wan2Ratio = prefs.getInt('wan2Ratio') ?? 50;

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
    await prefs.setInt('wan1Ratio', wan1Ratio);
    await prefs.setInt('wan2Ratio', wan2Ratio);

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
            Text(
              _getTitle(),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            Text(
              isDemoMode
                  ? 'راوتر المنزل (وضع تجريبي) • 7.16.2'
                  : 'متصل بالراوتر ($routerIp) • RouterOS v7',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_ethernet, color: Color(0xFF38BDF8)),
            tooltip: 'إعدادات الاتصال بالراوتر',
            onPressed: _openRouterConnectionDialog,
          ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF38BDF8)))
          : _buildBody(),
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
    switch (_selectedIndex) {
      case 0:
        return 'لوحة التحكم الرئيسية';
      case 1:
        return 'الأجهزة المتصلة والتصفح';
      case 2:
        return 'حظر التطبيقات والمواقع';
      case 3:
        return 'الألعاب والخطين';
      case 4:
        return 'إعدادات الواي فاي';
      default:
        return 'MikroControl';
    }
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
        return _buildGamingAndWanTab();
    }
  }

  Widget _buildHomeTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('حالة الاتصال والأداء', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _statBox('البنج الحالي', '20 ms', Colors.greenAccent),
                  _statBox('التحميل', '$downloadMbps Mbps', const Color(0xFF38BDF8)),
                  _statBox('الرفع', '$uploadMbps Mbps', Colors.amberAccent),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          child: const ListTile(
            leading: Icon(Icons.lan, color: Color(0xFF38BDF8)),
            title: Text('حالة منافذ الشبكة (LAN 3, 4, 5)'),
            subtitle: Text('مدمجة في Bridge-LAN ومحمية من الفصل'),
            trailing: Icon(Icons.check_circle, color: Colors.greenAccent),
          ),
        ),
      ],
    );
  }

  Widget _buildDevicesTab() {
    final sampleDevices = [
      {'name': 'iPhone - زكريا', 'ip': '192.168.88.12', 'site': 'PUBG Mobile (UDP)', 'speed': '1.2 Mbps'},
      {'name': 'Samsung Galaxy', 'ip': '192.168.88.15', 'site': 'YouTube (googlevideo.com)', 'speed': '8.4 Mbps'},
      {'name': 'PC - LAN Port 3', 'ip': '192.168.88.20', 'site': 'تصفح عام (HTTPS)', 'speed': '0.5 Mbps'},
    ];
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: sampleDevices.length,
      itemBuilder: (context, i) {
        final dev = sampleDevices[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFF1E293B),
                child: Icon(Icons.smartphone, color: Color(0xFF38BDF8)),
              ),
              title: Text(dev['name']!, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('IP: ${dev['ip']} • يفتح الآن: ${dev['site']}'),
              trailing: Text(dev['speed']!, style: const TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold)),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAppsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ...blockedApps.keys.map((app) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _card(
              child: SwitchListTile(
                title: Text('حظر تطبيق $app', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(blockedApps[app]! ? 'محظور عن جميع الأجهزة' : 'مسموح بالعمل'),
                activeColor: Colors.redAccent,
                value: blockedApps[app]!,
                onChanged: (val) async {
                  setState(() => blockedApps[app] = val);
                  await _saveSettings();
                },
              ),
            ),
          );
        }),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0284C7),
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          icon: const Icon(Icons.block),
          label: const Text('تطبيق وحفظ قواعد الحظر على الراوتر', style: TextStyle(fontSize: 16)),
          onPressed: () async {
            setState(() => isLoading = true);
            final ok = await _service.applyAppBlocking(blockedApps);
            setState(() => isLoading = false);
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
              Tab(icon: Icon(Icons.sports_esports), text: 'تحسين بنج الألعاب'),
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
                          const Text(
                            'سرعة خط الإنترنت الحقيقية (لضبط Queue Tree)',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'مهم: أدخل سرعة اشتراكك الفعلية — يقوم التطبيق بضبط CAKE على 88% منها لتثبيت البنج على 20ms حتى أثناء Speedtest.',
                            style: TextStyle(fontSize: 12, color: Colors.amberAccent),
                          ),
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
                            title: const Text('خوارزمية CAKE dual-host (v7) لمنع ارتفاع البنق'),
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
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0284C7),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                              ),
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
                                  selectedGames: activeGames,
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
                            title: const Text('التبديل التلقائي للاحتياطي (Failover 2000ms)'),
                            subtitle: const Text('يتحول تلقائياً لـ WAN2 عند انقطاع الإنترنت أو وصول البنق 2000ms ويعود عند الاستقرار'),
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
                            subtitle: const Text('يدمج الخطين مع حماية كاملة لمخارج LAN (3, 4, 5)'),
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
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0284C7),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                              ),
                              icon: const Icon(Icons.sync_alt),
                              label: const Text('تطبيق إعدادات الخطوط وتشغيل مخارج LAN', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                              onPressed: () async {
                                await _saveSettings();
                                setState(() => isLoading = true);
                                final ok = await _service.applyWanMode(
                                  mode: wanMode,
                                  wan1Weight: wan1Ratio,
                                  wan2Weight: wan2Ratio,
                                );
                                setState(() => isLoading = false);
                                _showMsg(ok ? 'تم تفعيل وضع الخطوط ومخارج LAN (3,4,5) بنجاح!' : 'تعذر الاتصال بالراوتر', isError: !ok);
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
              TextField(
                controller: ssidCtrl,
                decoration: const InputDecoration(labelText: 'اسم الشبكة (SSID)', border: OutlineInputBorder()),
                onChanged: (v) => wifiSsid = v,
              ),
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
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.wifi_protected_setup),
                  label: const Text('حفظ وتطبيق إعدادات الواي فاي', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  onPressed: () async {
                    await _saveSettings();
                    setState(() => isLoading = true);
                    final ok = await _service.applyWifiSettings(
                      ssid: wifiSsid,
                      isOpenNetwork: isOpenWifi,
                      password: wifiPassword,
                    );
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
                SwitchListTile(
                  title: const Text('الوضع التجريبي (Demo)'),
                  value: isDemoMode,
                  onChanged: (v) => setDialogState(() => isDemoMode = v),
                ),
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
                _showMsg('تم حفظ بيانات الراوتر بنجاح');
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF131C2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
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
