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
      home: const Directionality(textDirection: TextDirection.rtl, child: ProDashboard()),
    );
  }
}

class ProDashboard extends StatefulWidget {
  const ProDashboard({super.key});
  @override
  State<ProDashboard> createState() => _ProDashboardState();
}

class _ProDashboardState extends State<ProDashboard> {
  int _idx = 0;
  String routerIp = '192.168.88.1', routerUser = 'admin', routerPass = '';
  bool isDemoMode = false, isLoading = false, smallPkt = true, useCake = true, familySafe = false, openWifi = false;
  int dlMbps = 15, ulMbps = 8;
  String wanMode = 'failover', wifiSsid = 'MikroTik-Home', wifiPass = '', search = '';
  final domainCtrl = TextEditingController();

  Map<String, bool> apps = {'TikTok': false, 'YouTube': false, 'Facebook': false, 'Instagram': false, 'PUBG': false, 'Telegram': false};
  RouterLiveStatus status = RouterLiveStatus(isConnected: false, wan1Up: false, wan2Up: false, pingMs: 0, jitterMs: 0, rxMbps: 0, txMbps: 0, statusMessage: 'جاري البحث التلقائي...');
  List<ConnectedDevice> devs = [];
  List<String> logs = [];
  bool? _pW1, _pW2;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load().then((_) => _refresh());
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
  }

  @override
  void dispose() { _timer?.cancel(); domainCtrl.dispose(); super.dispose(); }

  MikroTikService get _svc => MikroTikService(ip: routerIp, username: routerUser, password: routerPass, isDemoMode: isDemoMode);

  void _snack(String m, {bool err = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m, style: const TextStyle(fontWeight: FontWeight.bold)), backgroundColor: err ? Colors.redAccent : const Color(0xFF0284C7)));
  }

  void _alert(String m, {bool err = true}) {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.heavyImpact();
    setState(() { logs.insert(0, m); if (logs.length > 10) logs.removeLast(); });
    _snack(m, err: err);
  }

  Future<void> _refresh() async {
    final s = await _svc.fetchLiveStatus();
    if (!mounted) return;
    if (!isDemoMode && s.isConnected) {
      if (_pW1 != null && _pW1 != s.wan1Up) _alert(s.wan1Up ? '✅ عاد الخط الرئيسي WAN1' : '⚠️ انقطع الخط الرئيسي WAN1', err: !s.wan1Up);
      if (_pW2 != null && _pW2 != s.wan2Up) _alert(s.wan2Up ? '✅ عاد الخط الاحتياطي WAN2' : '⚠️ انقطع الخط الاحتياطي WAN2', err: !s.wan2Up);
      if (s.jitterMs > 45 || s.pingMs > 180) _alert('⚡ الإنترنت غير مستقر: Ping ${s.pingMs}ms | Jitter ${s.jitterMs}ms');
      _pW1 = s.wan1Up; _pW2 = s.wan2Up;
    }
    final d = await _svc.fetchConnectedDevices();
    if (!mounted) return;
    setState(() { status = s; devs = d; });
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      routerIp = p.getString('ip') ?? '192.168.88.1';
      routerUser = p.getString('user') ?? 'admin';
      routerPass = p.getString('pass') ?? '';
      isDemoMode = p.getBool('demo') ?? false;
      dlMbps = p.getInt('dl') ?? 15; ulMbps = p.getInt('ul') ?? 8;
      wanMode = p.getString('wan') ?? 'failover';
      wifiSsid = p.getString('ssid') ?? 'MikroTik-Home';
      openWifi = p.getBool('open') ?? false;
      wifiPass = p.getString('wpass') ?? '';
      final a = p.getString('apps');
      if (a != null) Map<String, dynamic>.from(jsonDecode(a)).forEach((k, v) => apps[k] = v == true);
    });
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('ip', routerIp); await p.setString('user', routerUser); await p.setString('pass', routerPass);
    await p.setBool('demo', isDemoMode); await p.setInt('dl', dlMbps); await p.setInt('ul', ulMbps);
    await p.setString('wan', wanMode); await p.setString('ssid', wifiSsid);
    await p.setBool('open', openWifi); await p.setString('wpass', wifiPass);
    await p.setString('apps', jsonEncode(apps));
  }

  @override
  Widget build(BuildContext context) {
    final linked = isDemoMode || status.isConnected;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF090E1A),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('MikroControl Pro', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          Text(linked ? status.statusMessage : (status.statusMessage.isEmpty ? 'غير متصل' : status.statusMessage),
              style: TextStyle(fontSize: 12, color: linked ? Colors.greenAccent : Colors.redAccent)),
        ]),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
          IconButton(icon: const Icon(Icons.compare_arrows, color: Color(0xFF38BDF8)), onPressed: _connDialog),
        ],
      ),
      body: isLoading ? const Center(child: CircularProgressIndicator()) : [_home(linked), _devices(), _apps(), _gamingWan(), _wifi()][_idx],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _idx, onTap: (i) => setState(() => _idx = i), type: BottomNavigationBarType.fixed,
        backgroundColor: const Color(0xFF0D1424), selectedItemColor: const Color(0xFF38BDF8),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.dashboard), label: 'الرئيسية'),
          BottomNavigationBarItem(icon: Icon(Icons.devices), label: 'الأجهزة'),
          BottomNavigationBarItem(icon: Icon(Icons.apps), label: 'التطبيقات'),
          BottomNavigationBarItem(icon: Icon(Icons.sports_esports), label: 'الألعاب/WAN'),
          BottomNavigationBarItem(icon: Icon(Icons.wifi), label: 'الواي فاي'),
        ],
      ),
    );
  }

  Widget _card(Widget c) => Container(padding: const EdgeInsets.all(14), margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: const Color(0xFF11192C), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)), child: c);

  Widget _home(bool linked) => ListView(padding: const EdgeInsets.all(16), children: [
    _card(Row(children: [
      Expanded(child: Column(children: [Icon(linked && status.wan1Up ? Icons.check_circle : Icons.cancel, color: linked && status.wan1Up ? Colors.greenAccent : Colors.redAccent), const Text('الرئيسي WAN1')])),
      Expanded(child: Column(children: [Icon(linked && status.wan2Up ? Icons.check_circle : Icons.cancel, color: linked && status.wan2Up ? Colors.greenAccent : Colors.redAccent), const Text('الاحتياطي WAN2')])),
    ])),
    _card(Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
      Column(children: [Text(linked ? '${status.pingMs} ms' : '--', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.greenAccent)), const Text('البنج')]),
      Column(children: [Text(linked ? '${status.jitterMs} ms' : '--', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.amberAccent)), const Text('التذبذب')]),
      Column(children: [Text(linked ? '${status.rxMbps} Mbps' : '--', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))), const Text('السحب')]),
    ])),
    _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('سجل التنبيهات المباشر:', style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      if (logs.isEmpty) const Text('لا توجد انقطاعات حالياً', style: TextStyle(color: Colors.grey)) else ...logs.map((e) => Text(e, style: const TextStyle(color: Colors.amberAccent))),
    ])),
  ]);

  Widget _devices() {
    final list = devs.where((d) => d.name.toLowerCase().contains(search.toLowerCase()) || d.ip.contains(search)).toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      TextField(onChanged: (v) => setState(() => search = v), decoration: const InputDecoration(hintText: 'بحث عن جهاز...', prefixIcon: Icon(Icons.search))),
      const SizedBox(height: 12),
      if (list.isEmpty) _card(const Text('لا توجد أجهزة متصلة حالياً')) else ...list.map((d) => _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${d.name} (${d.ip})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        Text('النشاط: ${d.activeApp}', style: const TextStyle(color: Colors.tealAccent)),
        const SizedBox(height: 8),
        Row(children: [
          ElevatedButton(onPressed: () => _quotaDlg(d), child: const Text('حصة جيجات')),
          const SizedBox(width: 8),
          ElevatedButton(onPressed: () => _devAppDlg(d), child: const Text('حظر تطبيقات')),
        ]),
      ]))),
    ]);
  }

  void _quotaDlg(ConnectedDevice d) {
    int gb = 2;
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
      title: Text('حصة ${d.name}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('$gb GB يومياً'),
        Slider(value: gb.toDouble(), min: 1, max: 50, onChanged: (v) => setD(() => gb = v.round())),
      ]),
      actions: [ElevatedButton(onPressed: () async { Navigator.pop(ctx); final ok = await _svc.applyDeviceDailyQuota(targetIp: d.ip, deviceName: d.name, quotaGb: gb); _snack(ok ? 'تم تفعيل $gb GB' : 'فشل التطبيق', err: !ok); }, child: const Text('حفظ'))],
    )));
  }

  void _devAppDlg(ConnectedDevice d) {
    Map<String, bool> b = {'TikTok': false, 'YouTube': false, 'Facebook': false, 'Instagram': false, 'PUBG': false, 'Telegram': false};
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
      title: Text('حظر على ${d.name}'),
      content: SingleChildScrollView(child: Column(children: b.keys.map((k) => CheckboxListTile(title: Text(k), value: b[k], onChanged: (v) => setD(() => b[k] = v ?? false))).toList())),
      actions: [ElevatedButton(onPressed: () async { Navigator.pop(ctx); final ok = await _svc.applyAppBlocking(b, targetIp: d.ip); _snack(ok ? 'تم الحظر' : 'فشل', err: !ok); }, child: const Text('تطبيق'))],
    )));
  }

  Widget _apps() => ListView(padding: const EdgeInsets.all(16), children: [
    _card(Row(children: [
      Expanded(child: TextField(controller: domainCtrl, decoration: const InputDecoration(hintText: 'حظر موقع مثل example.com'))),
      ElevatedButton(onPressed: () async { final dom = domainCtrl.text.trim(); if (dom.isEmpty) return; final ok = await _svc.runRouterScript('/ip firewall filter add chain=forward protocol=tcp dst-port=443 tls-host="*$dom*" action=drop comment="MC-Dom"'); domainCtrl.clear(); _snack(ok ? 'تم حجب $dom' : 'فشل', err: !ok); }, child: const Text('حجب')),
    ])),
    ...apps.keys.map((k) => _card(SwitchListTile(title: Text('حظر $k'), value: apps[k]!, onChanged: (v) async { setState(() => apps[k] = v); await _save(); }))),
    ElevatedButton(onPressed: () async { final ok = await _svc.applyAppBlocking(apps); _snack(ok ? 'تم حفظ الحظر' : 'فشل', err: !ok); }, child: const Text('تطبيق على الراوتر')),
  ]);

  Widget _gamingWan() => ListView(padding: const EdgeInsets.all(16), children: [
    _card(Column(children: [
      Text('تثبيت البنج 20ms | التحميل: $dlMbps Mbps'),
      Slider(value: dlMbps.toDouble(), min: 1, max: 100, onChanged: (v) async { setState(() => dlMbps = v.round()); await _save(); }),
      Text('الرفع: $ulMbps Mbps'),
      Slider(value: ulMbps.toDouble(), min: 1, max: 50, onChanged: (v) async { setState(() => ulMbps = v.round()); await _save(); }),
      ElevatedButton(onPressed: () async { final ok = await _svc.applyGamingPingOptimization(downloadMbps: dlMbps, uploadMbps: ulMbps, prioritizeSmallPackets: smallPkt, useCake: useCake); _snack(ok ? 'تم تثبيت البنج' : 'فشل', err: !ok); }, child: const Text('تثبيت البنج في الراوتر')),
    ])),
    _card(Column(children: [
      RadioListTile<String>(title: const Text('احتياطي تلقائي WAN1/WAN2'), value: 'failover', groupValue: wanMode, onChanged: (v) async { setState(() => wanMode = v!); await _save(); }),
      RadioListTile<String>(title: const Text('دمج الخطين PCC'), value: 'merge', groupValue: wanMode, onChanged: (v) async { setState(() => wanMode = v!); await _save(); }),
      ElevatedButton(onPressed: () async { final ok = await _svc.applyWanMode(mode: wanMode); _snack(ok ? 'تم تفعيل الخطوط و LAN 3,4,5' : 'فشل', err: !ok); }, child: const Text('تطبيق الخطوط و LAN')),
    ])),
  ]);

  Widget _wifi() {
    final sC = TextEditingController(text: wifiSsid), pC = TextEditingController(text: wifiPass);
    return ListView(padding: const EdgeInsets.all(16), children: [
      _card(Column(children: [
        TextField(controller: sC, decoration: const InputDecoration(labelText: 'اسم الشبكة'), onChanged: (v) => wifiSsid = v),
        SwitchListTile(title: const Text('بدون كلمة سر'), value: openWifi, onChanged: (v) async { setState(() => openWifi = v); await _save(); }),
        if (!openWifi) TextField(controller: pC, decoration: const InputDecoration(labelText: 'كلمة المرور'), onChanged: (v) => wifiPass = v),
        ElevatedButton(onPressed: () async { await _save(); final ok = await _svc.applyWifiSettings(ssid: wifiSsid, isOpenNetwork: openWifi, password: wifiPass); _snack(ok ? 'تم تحديث الواي فاي' : 'فشل', err: !ok); }, child: const Text('حفظ الواي فاي')),
      ])),
    ]);
  }

  void _connDialog() {
    final ipC = TextEditingController(text: routerIp), uC = TextEditingController(text: routerUser), pC = TextEditingController(text: routerPass);
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
      title: const Text('الاتصال التلقائي بالراوتر'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        SwitchListTile(title: const Text('الوضع التجريبي'), value: isDemoMode, onChanged: (v) => setD(() => isDemoMode = v)),
        TextField(controller: ipC, decoration: const InputDecoration(labelText: 'IP الراوتر')),
        TextField(controller: uC, decoration: const InputDecoration(labelText: 'المستخدم')),
        TextField(controller: pC, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور')),
      ]),
      actions: [ElevatedButton(onPressed: () async { setState(() { routerIp = ipC.text.trim(); routerUser = uC.text.trim(); routerPass = pC.text; }); await _save(); if (mounted) Navigator.pop(ctx); _refresh(); }, child: const Text('اتصال تلقائي'))],
    )));
  }
}
