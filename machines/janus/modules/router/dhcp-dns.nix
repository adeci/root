{
  config,
  lib,
  pkgs,
  self,
  ...
}:
let
  inherit (self.inventory) lan machines;
  inherit (lan) vlans hosts;
  # lan.dns names resolve to a LAN host's address or a machine's tailnet address.
  dnsAddresses = lib.mapAttrs' (
    _: record:
    lib.nameValuePair record.host (
      if record.lan != null then hosts.${record.lan}.ip else machines.${record.tailnet}.tailnet
    )
  ) lan.dns;
  # A name with both answers gives queries from the tailnet (split DNS) its tailnet address.
  tailnetAddresses = lib.mapAttrs' (
    _: record: lib.nameValuePair record.host machines.${record.tailnet}.tailnet
  ) (lib.filterAttrs (_: record: record.lan != null && record.tailnet != null) lan.dns);
  publishedHosts = lib.filterAttrs (_: host: host.publishDns) hosts;
  gatewayInterfaces = lib.mapAttrsToList (_: vlan: vlan.interface) vlans;
  waitArguments = map (interface: "--interface=${interface}:routable") gatewayInterfaces ++ [
    "--timeout=30"
  ];
  controlSocket = "/run/kea/kea-dhcp4.sock";
  # Off own networks, export only reservation names, never the name a client asks with.
  leaseNames = pkgs.writeText "janus-dhcp-lease-names.json" (
    builtins.toJSON {
      privateSubnets = map (vlan: vlan.id) (lib.filter (vlan: !vlan.ownDevices) (lib.attrValues vlans));
      reservedAddresses = map (host: host.ip) (lib.attrValues hosts);
    }
  );
in
{
  services.resolved.enable = false;
  networking.nameservers = [ "127.0.0.1" ];

  services.kea.dhcp4 = {
    enable = true;
    settings = {
      interfaces-config.interfaces = gatewayInterfaces;

      lease-database = {
        type = "memfile";
        persist = true;
        name = "/var/lib/kea/kea-leases4.csv";
      };

      hooks-libraries = [
        {
          library = "${pkgs.kea}/lib/kea/hooks/libdhcp_lease_cmds.so";
          parameters = { };
        }
        {
          library = "${pkgs.kea}/lib/kea/hooks/libdhcp_stat_cmds.so";
          parameters = { };
        }
      ];

      control-socket = {
        socket-type = "unix";
        socket-name = controlSocket;
      };

      subnet4 = lib.mapAttrsToList (
        name: vlan:
        let
          hostsOnVlan = lib.filterAttrs (_: host: host.vlan == name) hosts;
        in
        {
          inherit (vlan) id interface;
          subnet = vlan.cidr;
          pools = [ { pool = "${vlan.dhcpPool.start} - ${vlan.dhcpPool.end}"; } ];
          option-data = [
            {
              name = "routers";
              data = vlan.gateway;
            }
            {
              name = "domain-name-servers";
              data = vlan.gateway;
            }
            {
              name = "domain-name";
              data = lan.domain;
            }
          ];
          reservations = lib.mapAttrsToList (
            hostname: host:
            {
              ip-address = host.ip;
              inherit hostname;
            }
            // (if host.clientId != null then { client-id = host.clientId; } else { hw-address = host.mac; })
          ) hostsOnVlan;
        }
      ) vlans;
    };
  };

  services.unbound = {
    enable = true;
    localControlSocketPath = "/run/unbound/unbound.ctl";
    settings = {
      server = {
        interface = [ "127.0.0.1" ] ++ map (vlan: vlan.gateway) (lib.attrValues vlans);
        access-control = [
          "127.0.0.0/8 allow"
          # Tailscale split DNS sends the private names here
          "${self.inventory.tailnet.cidr} allow"
        ]
        ++ map (vlan: "${vlan.cidr} allow") (lib.attrValues vlans);
        access-control-view = [ "${self.inventory.tailnet.cidr} tailnet" ];

        local-zone = [
          ''"${lan.domain}." static''
        ]
        ++ lib.mapAttrsToList (name: _: ''"${name}." transparent'') dnsAddresses;
        local-data =
          lib.mapAttrsToList (name: host: ''"${name}.${lan.domain}. A ${host.ip}"'') publishedHosts
          ++ lib.mapAttrsToList (name: ip: ''"${name}. A ${ip}"'') dnsAddresses;
        local-data-ptr = lib.mapAttrsToList (
          name: host: ''"${host.ip} ${name}.${lan.domain}"''
        ) publishedHosts;
        domain-insecure = [ lan.domain ] ++ lib.attrNames dnsAddresses;

        extended-statistics = true;
        do-ip6 = false;
        prefer-ip6 = false;
        num-threads = 2;
        msg-cache-size = "16m";
        rrset-cache-size = "32m";
      };

      view = [
        {
          name = "tailnet";
          # Everything the view does not name falls through to the global answers.
          view-first = true;
          local-zone = lib.mapAttrsToList (name: _: ''"${name}." transparent'') tailnetAddresses;
          local-data = lib.mapAttrsToList (name: ip: ''"${name}. A ${ip}"'') tailnetAddresses;
        }
      ];

      # resolved is off, so forward tailnet names to MagicDNS.
      forward-zone = [
        {
          name = "ts.net.";
          forward-addr = [ "100.100.100.100" ];
        }
      ];
    };
  };

  systemd.services.router-lan-online = {
    description = "Wait for Janus LAN interfaces";
    after = [ "systemd-networkd.service" ];
    requires = [ "systemd-networkd.service" ];
    before = [ "kea-dhcp4-server.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${config.systemd.package}/lib/systemd/systemd-networkd-wait-online ${toString waitArguments}";
    };
  };

  systemd.services.kea-dhcp4-server = {
    after = [
      "router-lan-online.service"
      "unbound.service"
    ];
    wants = [
      "router-lan-online.service"
      "unbound.service"
    ];
    serviceConfig.RestartSec = "5s";
  };

  systemd.services.prometheus-kea-exporter = {
    after = [ "kea-dhcp4-server.service" ];
    requires = [ "kea-dhcp4-server.service" ];
    serviceConfig = {
      RestartSec = "5s";
      RuntimeDirectoryMode = "0750";
    };
  };

  systemd.services.janus-dhcp-leases = {
    description = "Export the names on Janus's DHCP leases for node_exporter";
    after = [ "kea-dhcp4-server.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${lib.getExe pkgs.python3} ${./dhcp-leases.py} ${controlSocket} ${leaseNames} ${pkgs.hwdata}/share/hwdata/oui.txt ${config.monitoring.textfileDirectory}/janus-dhcp-leases.prom";
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ReadWritePaths = [ config.monitoring.textfileDirectory ];
    };
  };

  systemd.timers.janus-dhcp-leases = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "1m";
      OnUnitActiveSec = "1m";
      AccuracySec = "10s";
    };
  };

  services.prometheus.exporters.kea = {
    enable = true;
    port = config.monitoring.exporters.kea-dhcp4;
    targets = [ controlSocket ];
  };

  services.prometheus.exporters.unbound = {
    enable = true;
    port = config.monitoring.exporters.unbound;
    user = "unbound";
    group = "unbound";
    unbound = {
      host = "unix://${config.services.unbound.localControlSocketPath}";
      ca = null;
      certificate = null;
      key = null;
    };
  };

  clan.core.state.kea-dhcp = {
    # Kea runs under a dynamic user, so /var/lib/kea is only a link to this folder.
    folders = [ "/var/lib/private/kea" ];
    preRestoreScript = ''
      ${lib.getExe' config.systemd.package "systemctl"} stop kea-dhcp4-server.service || true
    '';
    postRestoreScript = ''
      ${lib.getExe' config.systemd.package "systemctl"} start kea-dhcp4-server.service
    '';
  };
}
