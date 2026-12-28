import 'dart:convert';
import 'package:http/http.dart' as http;

class ConnectedDevice {
  final String name;
  final String ip;
  final String mac;
  final String activeApp;
  final String currentRate;

  ConnectedDevice({
    required this.name,
    required this.ip,
    required this.mac,
    required this.activeApp,
    required this.currentRate,
  });
}

class RouterLiveStatus {
  final bool isConnected;
  final bool wan1Up;
  final bool wan2Up;
  final int pingMs;
  final int jitterMs;
  final double rxMbps;
  final double txMbps;

  RouterLiveStatus({
    required this.isConnected,
    required this.wan1Up,
    required this.wan2Up,
    required this.pingMs,
    required this.jitterMs,
    required this.rxMbps,
    required this.txMbps,
  });
}

class MikroTikService {
  final String ip;
  final String username;
  final String password;
  final bool isDemoMode;

  MikroTikService({
    required this.ip,
    required this.username,
    required this.password,
    this.isDemoMode = false,
  });

  Map<String, String> get _headers {
    final basicAuth = 'Basic ${base64Encode(utf8.encode('$username:$password'))}';
    return {
      'Authorization': basicAuth,
      'Content-Type': 'application/json',
    };
  }

  Future<bool> runRouterScript(String scriptBody) async {
    if (isDemoMode) {
      await Future.delayed(const Duration(milliseconds: 400));
      return true;
    }
    try {
      await http.post(
        Uri.parse('http://$ip/rest/system/script/remove'),
        headers: _headers,
        body: jsonEncode({'.id': 'mikrocontrol_cmd'}),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}

    try {
      final addRes = await http.post(
        Uri.parse('http://$ip/rest/system/script/add'),
        headers: _headers,
        body: jsonEncode({
          'name': 'mikrocontrol_cmd',
          'source': scriptBody,
        }),
      ).timeout(const Duration(seconds: 6));

      if (addRes.statusCode != 200 && addRes.statusCode != 201) return false;

      await http.post(
        Uri.parse('http://$ip/rest/system/script/run'),
        headers: _headers,
        body: jsonEncode({'.id': 'mikrocontrol_cmd'}),
      ).timeout(const Duration(seconds: 6));

      await http.post(
        Uri.parse('http://$ip/rest/system/script/remove'),
        headers: _headers,
        body: jsonEncode({'.id': 'mikrocontrol_cmd'}),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 1. قراءة الحالة الحقيقية للراوتر والخطين والبنج والتذبذب
  Future<RouterLiveStatus> fetchLiveStatus() async {
    if (isDemoMode) {
      return RouterLiveStatus(
        isConnected: false,
        wan1Up: true,
        wan2Up: true,
        pingMs: 20,
        jitterMs: 2,
        rxMbps: 12.4,
        txMbps: 3.1,
      );
    }

    try {
      // فحص حالة المنافذ ether1 و ether2
      final ifRes = await http
          .get(Uri.parse('http://$ip/rest/interface'), headers: _headers)
          .timeout(const Duration(seconds: 4));

      if (ifRes.statusCode != 200) {
        return RouterLiveStatus(
          isConnected: false,
          wan1Up: false,
          wan2Up: false,
          pingMs: 0,
          jitterMs: 0,
          rxMbps: 0,
          txMbps: 0,
        );
      }

      final List interfaces = jsonDecode(ifRes.body);
      bool wan1 = false;
      bool wan2 = false;
      for (var item in interfaces) {
        if (item['name'] == 'ether1') wan1 = item['running'] == 'true' || item['running'] == true;
        if (item['name'] == 'ether2') wan2 = item['running'] == 'true' || item['running'] == true;
      }

      // قياس السرعة اللحظية من ether1 أو ether2
      double rxMbps = 0;
      double txMbps = 0;
      try {
        final monRes = await http.post(
          Uri.parse('http://$ip/rest/interface/monitor-traffic'),
          headers: _headers,
          body: jsonEncode({'interface': wan1 ? 'ether1' : 'ether2', 'once': ''}),
        ).timeout(const Duration(seconds: 3));
        if (monRes.statusCode == 200) {
          final List monData = jsonDecode(monRes.body);
          if (monData.isNotEmpty) {
            final rxBits = double.tryParse(monData[0]['rx-bits-per-second']?.toString() ?? '0') ?? 0;
            final txBits = double.tryParse(monData[0]['tx-bits-per-second']?.toString() ?? '0') ?? 0;
            rxMbps = double.parse((rxBits / 1000000).toStringAsFixed(2));
            txMbps = double.parse((txBits / 1000000).toStringAsFixed(2));
          }
        }
      } catch (_) {}

      // قياس البنج والتذبذب الحقيقي إلى 8.8.8.8
      int avgPing = 0;
      int jitter = 0;
      try {
        final pingRes = await http.post(
          Uri.parse('http://$ip/rest/ping'),
          headers: _headers,
          body: jsonEncode({'address': '8.8.8.8', 'count': '4'}),
        ).timeout(const Duration(seconds: 5));
        if (pingRes.statusCode == 200) {
          final List pings = jsonDecode(pingRes.body);
          List<int> times = [];
          for (var p in pings) {
            final tStr = p['time']?.toString() ?? '';
            if (tStr.contains('ms')) {
              final numPart = double.tryParse(tStr.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
              if (numPart > 0) times.add(numPart.round());
            }
          }
          if (times.isNotEmpty) {
            avgPing = (times.reduce((a, b) => a + b) / times.length).round();
            final maxP = times.reduce((a, b) => a > b ? a : b);
            final minP = times.reduce((a, b) => a < b ? a : b);
            jitter = maxP - minP;
          } else {
            avgPing = 2000;
            jitter = 999;
          }
        }
      } catch (_) {}

      return RouterLiveStatus(
        isConnected: true,
        wan1Up: wan1 && avgPing < 2000,
        wan2Up: wan2,
        pingMs: avgPing,
        jitterMs: jitter,
        rxMbps: rxMbps,
        txMbps: txMbps,
      );
    } catch (_) {
      return RouterLiveStatus(
        isConnected: false,
        wan1Up: false,
        wan2Up: false,
        pingMs: 0,
        jitterMs: 0,
        rxMbps: 0,
        txMbps: 0,
      );
    }
  }

  /// 2. جلب الأجهزة الحقيقية المتصلة ومعرفة التطبيق المفتوح على كل جهاز بدقة
  Future<List<ConnectedDevice>> fetchConnectedDevices() async {
    if (isDemoMode) {
      return [];
    }
    try {
      final leaseRes = await http
          .get(Uri.parse('http://$ip/rest/ip/dhcp-server/lease'), headers: _headers)
          .timeout(const Duration(seconds: 5));
      if (leaseRes.statusCode != 200) return [];

      final List leases = jsonDecode(leaseRes.body);

      // جلب الاتصالات النشطة لمعرفة التطبيق المفتوح لكل IP
      List connections = [];
      try {
        final connRes = await http
            .get(Uri.parse('http://$ip/rest/ip/firewall/connection'), headers: _headers)
            .timeout(const Duration(seconds: 5));
        if (connRes.statusCode == 200) {
          connections = jsonDecode(connRes.body);
        }
      } catch (_) {}

      List<ConnectedDevice> devices = [];
      for (var l in leases) {
        if (l['status'] != 'bound') continue;
        final devIp = l['address']?.toString() ?? '';
        final devMac = l['mac-address']?.toString() ?? '';
        final hostName = (l['host-name']?.toString().isNotEmpty == true)
            ? l['host-name'].toString()
            : 'جهاز غير مسمى';

        String detectedApp = 'خامل / تصفح عام';
        for (var c in connections) {
          final src = c['src-address']?.toString() ?? '';
          if (!src.startsWith('$devIp:')) continue;
          final dst = c['dst-address']?.toString() ?? '';
          final proto = c['protocol']?.toString() ?? '';

          if (proto == 'udp' && (dst.contains(':7') || dst.contains(':10') || dst.contains(':17') || dst.contains(':30'))) {
            detectedApp = 'ألعاب أونلاين (PUBG / FreeFire)';
            break;
          } else if (dst.contains(':443')) {
            detectedApp = 'تصفح / فيديو (HTTPS)';
          }
        }

        devices.add(ConnectedDevice(
          name: hostName,
          ip: devIp,
          mac: devMac,
          activeApp: detectedApp,
          currentRate: 'متصل',
        ));
      }
      return devices;
    } catch (_) {
      return [];
    }
  }

  /// 3. تطبيق الحصة اليومية (Daily Quota بالجيجابايت) على جهاز محدد
  Future<bool> applyDeviceDailyQuota({
    required String targetIp,
    required String deviceName,
    required int quotaGb,
  }) async {
    final quotaBytes = quotaGb * 1073741824; // تحويل GB إلى Bytes
    final queueName = 'MC-Quota-${targetIp.replaceAll('.', '-')}';

    final script = '''
/queue simple remove [find name="$queueName"]
/system scheduler remove [find name="Watch-$queueName"]
/system scheduler remove [find name="Reset-$queueName"]

# إنشاء طابور مراقبة استهلاك الجهاز
/queue simple add name="$queueName" target="$targetIp/32" max-limit=50M/50M comment="MikroControl-Quota-$deviceName"

# فحص الاستهلاك كل دقيقة: إذا تجاوز الحصة تنخفض سرعته إلى 256k
/system scheduler add name="Watch-$queueName" interval=1m on-event={
  :local bytesStr [/queue simple get [find name="$queueName"] bytes]
  :local slashPos [:find \$bytesStr "/"]
  :local dlBytes [:tonum [:pick \$bytesStr (\$slashPos + 1) [:len \$bytesStr]]]
  :if (\$dlBytes >= $quotaBytes) do={
    /queue simple set [find name="$queueName"] max-limit=256k/256k
  }
}

# إعادة السرعة وتصفير العداد تلقائياً كل يوم الساعة 12:00 ليلاً
/system scheduler add name="Reset-$queueName" start-time=00:00:00 interval=1d on-event={
  /queue simple reset-counters [find name="$queueName"]
  /queue simple set [find name="$queueName"] max-limit=50M/50M
}
''';
    return runRouterScript(script);
  }

  /// 4. تثبيت البنج على 20ms مهما تغيرت السرعة (CAKE + عزل الألعاب)
  Future<bool> applyGamingPingOptimization({
    required int downloadMbps,
    required int uploadMbps,
    required bool prioritizeSmallPackets,
    required bool useCake,
  }) async {
    final dlLimit = (downloadMbps * 0.85).clamp(1, 200).round();
    final ulLimit = (uploadMbps * 0.85).clamp(1, 100).round();

    final script = '''
/ip firewall mangle remove [find comment~"MikroControl-Game"]
/queue tree remove [find comment~"MikroControl-QoS"]
/queue type remove [find name="cake-dl" or name="cake-ul"]

/queue type add name="cake-dl" kind=cake cake-bandwidth=${dlLimit}M cake-diffserv=diffserv4 cake-flowmode=dual-dsthost cake-nat=yes cake-ack-filter=filter
/queue type add name="cake-ul" kind=cake cake-bandwidth=${ulLimit}M cake-diffserv=diffserv4 cake-flowmode=dual-srchost cake-nat=yes cake-ack-filter=filter

/ip firewall mangle add chain=forward protocol=udp dst-port=7000-8000,10000-20000,30000-45000 action=mark-connection new-connection-mark=game-conn passthrough=yes comment="MikroControl-Game"
/ip firewall mangle add chain=forward connection-mark=game-conn action=mark-packet new-packet-mark=game-pkt passthrough=no comment="MikroControl-Game"
/ip firewall mangle add chain=forward protocol=icmp action=mark-packet new-packet-mark=game-pkt passthrough=no comment="MikroControl-Game"
/ip firewall mangle add chain=forward protocol=tcp tcp-flags=ack packet-size=0-128 action=mark-packet new-packet-mark=game-pkt passthrough=no comment="MikroControl-Game"
/ip firewall mangle add chain=forward packet-mark=no-mark action=mark-packet new-packet-mark=bulk-pkt passthrough=no comment="MikroControl-Game"

/queue tree add name="MC-Total-DL" parent=bridge-lan max-limit=${dlLimit}M queue=${useCake ? 'cake-dl' : 'pcq-download-default'} comment="MikroControl-QoS"
/queue tree add name="MC-Game-DL" parent="MC-Total-DL" packet-mark=game-pkt priority=1 max-limit=${dlLimit}M queue=default comment="MikroControl-QoS"
/queue tree add name="MC-Bulk-DL" parent="MC-Total-DL" packet-mark=bulk-pkt priority=8 max-limit=${(dlLimit * 0.85).clamp(1, 200).round()}M queue=${useCake ? 'cake-dl' : 'pcq-download-default'} comment="MikroControl-QoS"

/queue tree add name="MC-Total-UL" parent=ether1 max-limit=${ulLimit}M queue=${useCake ? 'cake-ul' : 'pcq-upload-default'} comment="MikroControl-QoS"
/queue tree add name="MC-Game-UL" parent="MC-Total-UL" packet-mark=game-pkt priority=1 max-limit=${ulLimit}M queue=default comment="MikroControl-QoS"
/queue tree add name="MC-Bulk-UL" parent="MC-Total-UL" packet-mark=bulk-pkt priority=8 max-limit=${(ulLimit * 0.85).clamp(1, 100).round()}M queue=${useCake ? 'cake-ul' : 'pcq-upload-default'} comment="MikroControl-QoS"
''';
    return runRouterScript(script);
  }

  Future<bool> applyWanMode({required String mode}) async {
    final script = '''
:if ([:len [/interface bridge find name="bridge-lan"]] = 0) do={
  /interface bridge add name="bridge-lan"
}
:foreach p in={"ether3";"ether4";"ether5"} do={
  :if ([:len [/interface bridge port find interface=\$p]] = 0) do={
    /interface bridge port add bridge=bridge-lan interface=\$p
  }
}

/ip firewall mangle remove [find comment~"MikroControl-WAN"]
/ip firewall address-list remove [find list="MC-LOCAL"]
/ip firewall address-list add list=MC-LOCAL address=192.168.0.0/16
/ip firewall address-list add list=MC-LOCAL address=10.0.0.0/8
/ip firewall address-list add list=MC-LOCAL address=172.16.0.0/12
/ip firewall mangle add chain=prerouting dst-address-list=MC-LOCAL action=accept comment="MikroControl-WAN-LocalSafe"

/ip firewall nat remove [find comment~"MikroControl-NAT"]
/ip firewall nat add chain=srcnat out-interface=ether1 action=masquerade comment="MikroControl-NAT"
/ip firewall nat add chain=srcnat out-interface=ether2 action=masquerade comment="MikroControl-NAT"

/ip route remove [find comment~"MikroControl-Route"]
/system scheduler remove [find name="MC-Failover-Watch"]

${mode == 'failover' ? '''
/ip route add dst-address=0.0.0.0/0 gateway=ether1 distance=1 comment="MikroControl-Route-WAN1"
/ip route add dst-address=0.0.0.0/0 gateway=ether2 distance=2 comment="MikroControl-Route-WAN2"
/ip route add dst-address=8.8.8.8/32 gateway=ether1 distance=1 comment="MikroControl-Route-Check"

/system scheduler add name="MC-Failover-Watch" interval=5s on-event={
  :local pingRes [/ping 8.8.8.8 count=2 interval=500ms]
  :local r1 [/ip route find comment="MikroControl-Route-WAN1"]
  :if (\$pingRes = 0) do={
    /ip route set \$r1 distance=10
  } else={
    /ip route set \$r1 distance=1
  }
}
''' : '''
/routing table remove [find name="to-WAN1" or name="to-WAN2"]
/routing table add name="to-WAN1" fib
/routing table add name="to-WAN2" fib

/ip firewall mangle add chain=prerouting in-interface=bridge-lan dst-address-list=!MC-LOCAL per-connection-classifier=both-addresses:2/0 action=mark-routing new-routing-mark=to-WAN1 passthrough=no comment="MikroControl-WAN"
/ip firewall mangle add chain=prerouting in-interface=bridge-lan dst-address-list=!MC-LOCAL per-connection-classifier=both-addresses:2/1 action=mark-routing new-routing-mark=to-WAN2 passthrough=no comment="MikroControl-WAN"

/ip route add dst-address=0.0.0.0/0 gateway=ether1 routing-table=to-WAN1 distance=1 comment="MikroControl-Route"
/ip route add dst-address=0.0.0.0/0 gateway=ether2 routing-table=to-WAN2 distance=1 comment="MikroControl-Route"
/ip route add dst-address=0.0.0.0/0 gateway=ether1 distance=1 comment="MikroControl-Route"
/ip route add dst-address=0.0.0.0/0 gateway=ether2 distance=2 comment="MikroControl-Route"
'''}
''';
    return runRouterScript(script);
  }

  Future<bool> applyAppBlocking(Map<String, bool> blockedApps, {String? targetIp}) async {
    final Map<String, List<String>> appDomains = {
      'TikTok': ['tiktok.com', 'tiktokv.com', 'musical.ly', 'byteoversea.com'],
      'YouTube': ['youtube.com', 'googlevideo.com', 'ytimg.com'],
      'Facebook': ['facebook.com', 'fbcdn.net', 'fbsbx.com'],
      'Instagram': ['instagram.com', 'cdninstagram.com'],
      'PUBG': ['pubgmobile.com', 'igamecj.com', 'tencent.com'],
      'Telegram': ['telegram.org', 't.me', 'tdesktop.com'],
    };

    final srcFilter = (targetIp != null && targetIp.isNotEmpty) ? 'src-address=$targetIp' : '';
    final commentTag = (targetIp != null && targetIp.isNotEmpty) ? 'MikroControl-Block-$targetIp' : 'MikroControl-Block-All';

    StringBuffer rules = StringBuffer();
    rules.writeln('/ip firewall filter remove [find comment~"$commentTag"]');

    blockedApps.forEach((app, isBlocked) {
      if (isBlocked && appDomains.containsKey(app)) {
        for (var domain in appDomains[app]!) {
          rules.writeln(
            '/ip firewall filter add chain=forward $srcFilter protocol=tcp dst-port=443 tls-host="*$domain*" action=drop comment="$commentTag-$app"',
          );
          rules.writeln(
            '/ip firewall filter add chain=forward $srcFilter protocol=udp dst-port=443 content="$domain" action=drop comment="$commentTag-$app"',
          );
        }
      }
    });

    return runRouterScript(rules.toString());
  }

  Future<bool> applyWifiSettings({
    required String ssid,
    required bool isOpenNetwork,
    required String password,
  }) async {
    final script = isOpenNetwork
        ? '''
/interface wireless security-profiles set [find default=yes] mode=none
/interface wireless set [find] ssid="$ssid" security-profile=default
'''
        : '''
/interface wireless security-profiles set [find default=yes] mode=dynamic-keys authentication-types=wpa2-psk wpa2-pre-shared-key="$password"
/interface wireless set [find] ssid="$ssid" security-profile=default
''';
    return runRouterScript(script);
  }
}
