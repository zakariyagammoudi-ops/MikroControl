import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

class _RouterOsV6Client {
  final String host;
  final int port;
  Socket? _socket;
  final List<int> _buffer = [];
  Completer<void>? _dataAvailable;

  _RouterOsV6Client(this.host, {this.port = 8728});

  Future<bool> connectAndLogin(String user, String pass) async {
    try {
      _socket = await Socket.connect(host, port, timeout: const Duration(seconds: 4));
      _socket!.listen(
        (data) {
          _buffer.addAll(data);
          if (_dataAvailable != null && !_dataAvailable!.isCompleted) {
            _dataAvailable!.complete();
          }
        },
        onError: (_) {},
        onDone: () {},
      );

      final res = await sendCommand(['/login', '=name=$user', '=password=$pass']);
      return res.any((s) => s.contains('!done'));
    } catch (_) {
      return false;
    }
  }

  Future<List<List<String>>> sendCommand(List<String> words) async {
    if (_socket == null) return [];
    final bytes = <int>[];
    for (final w in words) {
      final encoded = utf8.encode(w);
      bytes.addAll(_encodeLength(encoded.length));
      bytes.addAll(encoded);
    }
    bytes.add(0);
    _socket!.add(bytes);
    await _socket!.flush();

    final sentences = <List<String>>[];
    while (true) {
      final sentence = await _readSentence();
      if (sentence.isEmpty) break;
      sentences.add(sentence);
      if (sentence.contains('!done') || sentence.contains('!trap') || sentence.contains('!fatal')) {
        break;
      }
    }
    return sentences;
  }

  Future<List<String>> _readSentence() async {
    final words = <String>[];
    while (true) {
      final len = await _readLength();
      if (len == 0) break;
      await _ensureBytes(len);
      final wordBytes = _buffer.sublist(0, len);
      _buffer.removeRange(0, len);
      words.add(utf8.decode(wordBytes, allowMalformed: true));
    }
    return words;
  }

  Future<int> _readLength() async {
    await _ensureBytes(1);
    int b = _buffer.removeAt(0);
    if ((b & 0x80) == 0x00) return b;
    if ((b & 0xC0) == 0x80) {
      await _ensureBytes(1);
      return ((b & 0x3F) << 8) + _buffer.removeAt(0);
    }
    if ((b & 0xE0) == 0xC0) {
      await _ensureBytes(2);
      return ((b & 0x1F) << 16) + (_buffer.removeAt(0) << 8) + _buffer.removeAt(0);
    }
    if ((b & 0xF0) == 0xE0) {
      await _ensureBytes(3);
      return ((b & 0x0F) << 24) + (_buffer.removeAt(0) << 16) + (_buffer.removeAt(0) << 8) + _buffer.removeAt(0);
    }
    await _ensureBytes(4);
    return (_buffer.removeAt(0) << 24) + (_buffer.removeAt(0) << 16) + (_buffer.removeAt(0) << 8) + _buffer.removeAt(0);
  }

  Future<void> _ensureBytes(int count) async {
    while (_buffer.length < count) {
      _dataAvailable = Completer<void>();
      await _dataAvailable!.future.timeout(const Duration(seconds: 5));
    }
  }

  List<int> _encodeLength(int len) {
    if (len < 0x80) return [len];
    if (len < 0x4000) return [(len >> 8) | 0x80, len & 0xFF];
    if (len < 0x200000) return [(len >> 16) | 0xC0, (len >> 8) & 0xFF, len & 0xFF];
    if (len < 0x10000000) return [(len >> 24) | 0xE0, (len >> 16) & 0xFF, (len >> 8) & 0xFF, len & 0xFF];
    return [0xF0, (len >> 24) & 0xFF, (len >> 16) & 0xFF, (len >> 8) & 0xFF, len & 0xFF];
  }

  void close() {
    try {
      _socket?.destroy();
    } catch (_) {}
  }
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

  Future<bool> runRouterScript(String scriptBody) async {
    if (isDemoMode) {
      await Future.delayed(const Duration(milliseconds: 400));
      return true;
    }
    final client = _RouterOsV6Client(ip);
    try {
      if (!await client.connectAndLogin(username, password)) return false;

      final existing = await client.sendCommand(['/system/script/print', '?name=mikrocontrol_cmd']);
      for (final s in existing) {
        final idAttr = s.firstWhere((w) => w.startsWith('=.id='), orElse: () => '');
        if (idAttr.isNotEmpty) {
          await client.sendCommand(['/system/script/remove', idAttr]);
        }
      }

      await client.sendCommand([
        '/system/script/add',
        '=name=mikrocontrol_cmd',
        '=source=$scriptBody',
      ]);

      final added = await client.sendCommand(['/system/script/print', '?name=mikrocontrol_cmd']);
      for (final s in added) {
        final idAttr = s.firstWhere((w) => w.startsWith('=.id='), orElse: () => '');
        if (idAttr.isNotEmpty) {
          await client.sendCommand(['/system/script/run', idAttr]);
          await client.sendCommand(['/system/script/remove', idAttr]);
          break;
        }
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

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

    final client = _RouterOsV6Client(ip);
    try {
      if (!await client.connectAndLogin(username, password)) {
        return RouterLiveStatus(isConnected: false, wan1Up: false, wan2Up: false, pingMs: 0, jitterMs: 0, rxMbps: 0, txMbps: 0);
      }

      bool wan1 = false;
      bool wan2 = false;
      final ifSentences = await client.sendCommand(['/interface/print']);
      for (final s in ifSentences) {
        final name = s.firstWhere((w) => w.startsWith('=name='), orElse: () => '').replaceFirst('=name=', '');
        final running = s.firstWhere((w) => w.startsWith('=running='), orElse: () => '').replaceFirst('=running=', '');
        if (name == 'ether1') wan1 = running == 'true';
        if (name == 'ether2') wan2 = running == 'true';
      }

      double rxMbps = 0;
      double txMbps = 0;
      final monSentences = await client.sendCommand([
        '/interface/monitor-traffic',
        '=interface=${wan1 ? 'ether1' : 'ether2'}',
        '=once=',
      ]);
      for (final s in monSentences) {
        final rxStr = s.firstWhere((w) => w.startsWith('=rx-bits-per-second='), orElse: () => '').replaceFirst('=rx-bits-per-second=', '');
        final txStr = s.firstWhere((w) => w.startsWith('=tx-bits-per-second='), orElse: () => '').replaceFirst('=tx-bits-per-second=', '');
        if (rxStr.isNotEmpty) {
          rxMbps = double.parse(((double.tryParse(rxStr) ?? 0) / 1000000).toStringAsFixed(2));
          txMbps = double.parse(((double.tryParse(txStr) ?? 0) / 1000000).toStringAsFixed(2));
        }
      }

      int avgPing = 0;
      int jitter = 0;
      final pingSentences = await client.sendCommand([
        '/ping',
        '=address=8.8.8.8',
        '=count=3',
      ]);
      List<int> times = [];
      for (final s in pingSentences) {
        final timeStr = s.firstWhere((w) => w.startsWith('=time='), orElse: () => '').replaceFirst('=time=', '');
        if (timeStr.isNotEmpty) {
          final ms = double.tryParse(timeStr.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
          if (ms > 0) times.add(ms.round());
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
      return RouterLiveStatus(isConnected: false, wan1Up: false, wan2Up: false, pingMs: 0, jitterMs: 0, rxMbps: 0, txMbps: 0);
    } finally {
      client.close();
    }
  }

  Future<List<ConnectedDevice>> fetchConnectedDevices() async {
    if (isDemoMode) return [];
    final client = _RouterOsV6Client(ip);
    try {
      if (!await client.connectAndLogin(username, password)) return [];

      final leaseSentences = await client.sendCommand(['/ip/dhcp-server/lease/print']);
      final connSentences = await client.sendCommand(['/ip/firewall/connection/print']);

      List<ConnectedDevice> devices = [];
      for (final s in leaseSentences) {
        final status = s.firstWhere((w) => w.startsWith('=status='), orElse: () => '').replaceFirst('=status=', '');
        if (status != 'bound') continue;

        final devIp = s.firstWhere((w) => w.startsWith('=address='), orElse: () => '').replaceFirst('=address=', '');
        final devMac = s.firstWhere((w) => w.startsWith('=mac-address='), orElse: () => '').replaceFirst('=mac-address=', '');
        var hostName = s.firstWhere((w) => w.startsWith('=host-name='), orElse: () => '').replaceFirst('=host-name=', '');
        if (hostName.isEmpty) hostName = 'جهاز متصل';

        String detectedApp = 'خامل / تصفح عام';
        for (final c in connSentences) {
          final src = c.firstWhere((w) => w.startsWith('=src-address='), orElse: () => '').replaceFirst('=src-address=', '');
          if (!src.startsWith('$devIp:')) continue;
          final dst = c.firstWhere((w) => w.startsWith('=dst-address='), orElse: () => '').replaceFirst('=dst-address=', '');
          final proto = c.firstWhere((w) => w.startsWith('=protocol='), orElse: () => '').replaceFirst('=protocol=', '');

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
    } finally {
      client.close();
    }
  }

  Future<bool> applyDeviceDailyQuota({
    required String targetIp,
    required String deviceName,
    required int quotaGb,
  }) async {
    final quotaBytes = quotaGb * 1073741824;
    final queueName = 'MC-Quota-${targetIp.replaceAll('.', '-')}';

    final script = '''
/queue simple remove [find name="$queueName"]
/system scheduler remove [find name="Watch-$queueName"]
/system scheduler remove [find name="Reset-$queueName"]

/queue simple add name="$queueName" target="$targetIp/32" max-limit=50M/50M comment="MikroControl-Quota-$deviceName"

/system scheduler add name="Watch-$queueName" interval=1m on-event={
  :local bytesStr [/queue simple get [find name="$queueName"] bytes]
  :local slashPos [:find \$bytesStr "/"]
  :local dlBytes [:tonum [:pick \$bytesStr (\$slashPos + 1) [:len \$bytesStr]]]
  :if (\$dlBytes >= $quotaBytes) do={
    /queue simple set [find name="$queueName"] max-limit=256k/256k
  }
}

/system scheduler add name="Reset-$queueName" start-time=00:00:00 interval=1d on-event={
  /queue simple reset-counters [find name="$queueName"]
  /queue simple set [find name="$queueName"] max-limit=50M/50M
}
''';
    return runRouterScript(script);
  }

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
/queue type remove [find name="mc-sfq"]

/queue type add name="mc-sfq" kind=sfq sfq-perturb=5 sfq-allot=1514

/ip firewall mangle add chain=forward protocol=udp dst-port=7000-8000,10000-20000,30000-45000 action=mark-connection new-connection-mark=game-conn passthrough=yes comment="MikroControl-Game"
/ip firewall mangle add chain=forward connection-mark=game-conn action=mark-packet new-packet-mark=game-pkt passthrough=no comment="MikroControl-Game"
/ip firewall mangle add chain=forward protocol=icmp action=mark-packet new-packet-mark=game-pkt passthrough=no comment="MikroControl-Game"
/ip firewall mangle add chain=forward protocol=tcp tcp-flags=ack packet-size=0-128 action=mark-packet new-packet-mark=game-pkt passthrough=no comment="MikroControl-Game"
/ip firewall mangle add chain=forward packet-mark=no-mark action=mark-packet new-packet-mark=bulk-pkt passthrough=no comment="MikroControl-Game"

/queue tree add name="MC-Total-DL" parent=bridge-lan max-limit=${dlLimit}M queue=mc-sfq comment="MikroControl-QoS"
/queue tree add name="MC-Game-DL" parent="MC-Total-DL" packet-mark=game-pkt priority=1 max-limit=${dlLimit}M queue=default comment="MikroControl-QoS"
/queue tree add name="MC-Bulk-DL" parent="MC-Total-DL" packet-mark=bulk-pkt priority=8 max-limit=${(dlLimit * 0.85).clamp(1, 200).round()}M queue=mc-sfq comment="MikroControl-QoS"

/queue tree add name="MC-Total-UL" parent=ether1 max-limit=${ulLimit}M queue=mc-sfq comment="MikroControl-QoS"
/queue tree add name="MC-Game-UL" parent="MC-Total-UL" packet-mark=game-pkt priority=1 max-limit=${ulLimit}M queue=default comment="MikroControl-QoS"
/queue tree add name="MC-Bulk-UL" parent="MC-Total-UL" packet-mark=bulk-pkt priority=8 max-limit=${(ulLimit * 0.85).clamp(1, 100).round()}M queue=mc-sfq comment="MikroControl-QoS"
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
/ip firewall mangle add chain=prerouting in-interface=bridge-lan dst-address-list=!MC-LOCAL per-connection-classifier=both-addresses:2/0 action=mark-routing new-routing-mark=to-WAN1 passthrough=no comment="MikroControl-WAN"
/ip firewall mangle add chain=prerouting in-interface=bridge-lan dst-address-list=!MC-LOCAL per-connection-classifier=both-addresses:2/1 action=mark-routing new-routing-mark=to-WAN2 passthrough=no comment="MikroControl-WAN"

/ip route add dst-address=0.0.0.0/0 gateway=ether1 routing-mark=to-WAN1 distance=1 comment="MikroControl-Route"
/ip route add dst-address=0.0.0.0/0 gateway=ether2 routing-mark=to-WAN2 distance=1 comment="MikroControl-Route"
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
