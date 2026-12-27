import 'dart:convert';
import 'package:http/http.dart' as http;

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
      await Future.delayed(const Duration(milliseconds: 500));
      return true;
    }
    try {
      final addUrl = Uri.parse('http://$ip/rest/system/script/add');
      final addRes = await http.post(
        addUrl,
        headers: _headers,
        body: jsonEncode({
          'name': 'mikrocontrol_cmd',
          'source': scriptBody,
        }),
      ).timeout(const Duration(seconds: 6));

      if (addRes.statusCode != 200 && addRes.statusCode != 201) return false;

      final runUrl = Uri.parse('http://$ip/rest/system/script/run');
      await http.post(
        runUrl,
        headers: _headers,
        body: jsonEncode({'.id': 'mikrocontrol_cmd'}),
      ).timeout(const Duration(seconds: 6));

      final remUrl = Uri.parse('http://$ip/rest/system/script/remove');
      await http.post(
        remUrl,
        headers: _headers,
        body: jsonEncode({'.id': 'mikrocontrol_cmd'}),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> applyGamingPingOptimization({
    required int downloadMbps,
    required int uploadMbps,
    required bool prioritizeSmallPackets,
    required bool useCake,
    required List<String> selectedGames,
  }) async {
    final dlLimit = (downloadMbps * 0.88).round();
    final ulLimit = (uploadMbps * 0.88).round();

    final script = '''
/ip firewall mangle remove [find comment~"MikroControl-Game"]
/queue tree remove [find comment~"MikroControl-QoS"]
/queue simple remove [find comment~"MikroControl-QoS"]
/queue type remove [find name="cake-dl" or name="cake-ul"]

/queue type add name="cake-dl" kind=cake cake-bandwidth=${dlLimit}M cake-diffserv=diffserv4 cake-flowmode=dual-dsthost cake-nat=yes
/queue type add name="cake-ul" kind=cake cake-bandwidth=${ulLimit}M cake-diffserv=diffserv4 cake-flowmode=dual-srchost cake-nat=yes

/ip firewall mangle add chain=forward protocol=udp dst-port=7000-8000,10000-20000,30000-45000 action=mark-connection new-connection-mark=game-conn passthrough=yes comment="MikroControl-Game"
/ip firewall mangle add chain=forward connection-mark=game-conn action=mark-packet new-packet-mark=game-pkt passthrough=no comment="MikroControl-Game"
/ip firewall mangle add chain=forward protocol=icmp action=mark-packet new-packet-mark=game-pkt passthrough=no comment="MikroControl-Game"
/ip firewall mangle add chain=forward protocol=tcp tcp-flags=ack packet-size=0-128 action=mark-packet new-packet-mark=game-pkt passthrough=no comment="MikroControl-Game"
/ip firewall mangle add chain=forward packet-mark=no-mark action=mark-packet new-packet-mark=bulk-pkt passthrough=no comment="MikroControl-Game"

/queue tree add name="MC-Total-DL" parent=bridge-lan max-limit=${dlLimit}M queue=${useCake ? 'cake-dl' : 'pcq-download-default'} comment="MikroControl-QoS"
/queue tree add name="MC-Game-DL" parent="MC-Total-DL" packet-mark=game-pkt priority=1 max-limit=${dlLimit}M queue=default comment="MikroControl-QoS"
/queue tree add name="MC-Bulk-DL" parent="MC-Total-DL" packet-mark=bulk-pkt priority=8 max-limit=${(dlLimit * 0.90).round()}M queue=${useCake ? 'cake-dl' : 'pcq-download-default'} comment="MikroControl-QoS"

/queue tree add name="MC-Total-UL" parent=ether1 max-limit=${ulLimit}M queue=${useCake ? 'cake-ul' : 'pcq-upload-default'} comment="MikroControl-QoS"
/queue tree add name="MC-Game-UL" parent="MC-Total-UL" packet-mark=game-pkt priority=1 max-limit=${ulLimit}M queue=default comment="MikroControl-QoS"
/queue tree add name="MC-Bulk-UL" parent="MC-Total-UL" packet-mark=bulk-pkt priority=8 max-limit=${(ulLimit * 0.90).round()}M queue=${useCake ? 'cake-ul' : 'pcq-upload-default'} comment="MikroControl-QoS"
''';
    return runRouterScript(script);
  }

  Future<bool> applyWanMode({
    required String mode,
    required int wan1Weight,
    required int wan2Weight,
  }) async {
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

  Future<bool> applyAppBlocking(Map<String, bool> blockedApps) async {
    final Map<String, List<String>> appDomains = {
      'TikTok': ['tiktok.com', 'tiktokv.com', 'musical.ly', 'byteoversea.com'],
      'YouTube': ['youtube.com', 'googlevideo.com', 'ytimg.com'],
      'Facebook': ['facebook.com', 'fbcdn.net', 'fbsbx.com'],
      'Instagram': ['instagram.com', 'cdninstagram.com'],
      'PUBG': ['pubgmobile.com', 'igamecj.com', 'tencent.com'],
      'Telegram': ['telegram.org', 't.me', 'tdesktop.com'],
    };

    StringBuffer rules = StringBuffer();
    rules.writeln('/ip firewall filter remove [find comment~"MikroControl-Block"]');

    blockedApps.forEach((app, isBlocked) {
      if (isBlocked && appDomains.containsKey(app)) {
        for (var domain in appDomains[app]!) {
          rules.writeln(
            '/ip firewall filter add chain=forward protocol=tcp dst-port=443 tls-host="*$domain*" action=drop comment="MikroControl-Block-$app"',
          );
          rules.writeln(
            '/ip firewall filter add chain=forward protocol=udp dst-port=443 content="$domain" action=drop comment="MikroControl-Block-$app"',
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
