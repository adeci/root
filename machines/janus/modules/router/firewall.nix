{
  config,
  lib,
  pkgs,
  self,
  ...
}:
let
  inherit (self.inventory.lan) vlans hosts;
  inherit (self.inventory.router.interfaces) wan;

  interfaceSet = names: "{ ${lib.concatMapStringsSep ", " (name: ''"${name}"'') names} }";
  interfacesOf =
    picked: interfaceSet (map (vlan: vlan.interface) (lib.filter picked (lib.attrValues vlans)));
  gatewayInterfaces = interfacesOf (_: true);
  tailnetInterfaces = interfacesOf (vlan: vlan.tailnet);
  adminInterfaces = interfacesOf (vlan: vlan.admin);

  # Unlogged chatter: SSDP, NAT-PMP/PCP, MikroTik MNDP and IP Cloud, Syncthing, Steam.
  chatterPorts = "{ 1900, 5351, 5678, 15252, 21027, 27036 }";

  rule = chain: verdict: what: match: {
    inherit chain verdict match;
    counter = "${chain}_${verdict}_${lib.replaceStrings [ "-" ] [ "_" ] what}";
  };
  input = rule "input";
  forward = rule "forward";

  dropRest = chain: [
    (rule chain "drop" "default" "fib daddr type { broadcast, multicast }")
    (rule chain "drop" "default" "udp dport ${chatterPorts}")
    ''limit rate 6/minute burst 12 packets log prefix "janus-fw ${chain}-drop " level info''
    (rule chain "drop" "default" "")
  ];

  zoneRules =
    name: vlan:
    let
      inherit (vlan.reaches) everythingBut;
    in
    lib.optional (everythingBut != null) (
      forward "accept" name (
        lib.optionalString (everythingBut != [ ])
          "oifname != ${interfaceSet (map (other: vlans.${other}.interface) everythingBut)}"
      )
    )
    ++ lib.optional vlan.reaches.wan (forward "accept" "${name}_to_wan" ''oifname "${wan}"'')
    ++ lib.mapAttrsToList (
      hostName: allowed:
      let
        host = hosts.${hostName};
        ports = lib.concatMapStringsSep ", " toString allowed.tcp;
      in
      forward "accept" "${name}_to_${hostName}"
        ''oifname "${vlans.${host.vlan}.interface}" ip daddr ${host.ip} tcp dport { ${ports} }''
    ) vlan.reaches.hosts;

  chain = name: entries: { inherit name entries; };
  chains = [
    (chain "input" (
      [
        "type filter hook input priority 0; policy drop;"
        ""
        (input "accept" "established_related" "ct state established,related")
        (input "drop" "invalid" "ct state invalid")
        (input "accept" "loopback" "iif lo")
        (input "accept" "icmp" "ip protocol icmp")
        ""
        (input "accept" "dhcp_dns" "iifname ${gatewayInterfaces} udp dport { 53, 67 }")
        (input "accept" "dhcp_dns" "iifname ${gatewayInterfaces} tcp dport 53")
        (input "accept" "ntp" ''iifname "${vlans.mgmt.interface}" udp dport 123'')
        ""
        "# WireGuard authenticates the tunnel; Tailscale ACLs decide who gets in."
        (input "accept" "tailscale_direct_udp" ''iifname "${wan}" udp dport 41641'')
        ""
        "# Tailnet is the admin plane for Janus itself."
        (input "accept" "tailnet_admin" ''iifname "tailscale0"'')
        ""
        (input "accept" "ssh_admin" "iifname ${adminInterfaces} tcp dport 22")
        ""
      ]
      ++ dropRest "input"
    ))
    (chain "forward" (
      [
        "type filter hook forward priority 0; policy drop;"
        ""
        (forward "accept" "established_related" "ct state established,related")
        (forward "drop" "invalid" "ct state invalid")
        ""
        "# Tailscale subnet routes; the tailnet policy decides who may use them."
        (forward "accept" "tailscale_to_local" ''iifname "tailscale0" oifname ${tailnetInterfaces}'')
        ""
      ]
      ++ lib.mapAttrsToList (name: vlan: ''iifname "${vlan.interface}" jump from-${name}'') vlans
      ++ [ "" ]
      ++ dropRest "forward"
    ))
  ]
  ++ lib.mapAttrsToList (name: vlan: chain "from-${name}" (zoneRules name vlan)) vlans
  ++ [ (chain "output" [ "type filter hook output priority 0; policy accept;" ]) ];

  entryText =
    entry:
    if lib.isString entry then
      entry
    else
      lib.concatStringsSep " " (
        lib.optional (entry.match != "") entry.match ++ [ "counter name ${entry.counter} ${entry.verdict}" ]
      );
  chainText =
    { name, entries }:
    "chain ${name} {\n${
      lib.concatMapStrings (
        entry:
        let
          text = entryText entry;
        in
        lib.optionalString (text != "") "  ${text}" + "\n"
      ) entries
    }}\n";

  counters = lib.unique (
    map (entry: {
      family = "inet";
      table = "filter";
      name = entry.counter;
      inherit (entry) chain;
      action = entry.verdict;
    }) (lib.filter lib.isAttrs (lib.concatMap (chain: chain.entries) chains))
  );
  counterDeclarations = lib.concatMapStrings (counter: ''
    counter ${counter.name} {
      packets 0 bytes 0
    }
  '') counters;
  counterLabels = pkgs.writeText "janus-firewall-counters.json" (builtins.toJSON counters);
in
{
  networking.firewall.enable = false;
  networking.nftables.enable = true;
  networking.nftables.ruleset = ''
    table inet filter {
    ${counterDeclarations}
    ${lib.concatMapStringsSep "\n" chainText chains}
    }

    table ip nat {
      chain postrouting {
        type nat hook postrouting priority 100;
        oifname "${wan}" masquerade
      }
    }
  '';

  systemd.services.janus-firewall-counters = {
    description = "Export Janus nftables named counters for node_exporter";
    after = [ "nftables.service" ];
    wants = [ "nftables.service" ];
    path = [ pkgs.nftables ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${lib.getExe pkgs.python3} ${./firewall-counters.py} ${counterLabels} ${config.monitoring.textfileDirectory}/janus-firewall-counters.prom";
    };
  };

  systemd.timers.janus-firewall-counters = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "30s";
      OnUnitActiveSec = "15s";
      AccuracySec = "5s";
      Persistent = true;
    };
  };
}
