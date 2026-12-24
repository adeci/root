inventory:
let
  router = ''instance="${inventory.router.machine}"'';

  # Portable machines come and go; their dock ports aren't expected up.
  steadyCables = builtins.filter (
    cable: !(builtins.elem "portable" (inventory.machines.${cable.to}.tags or [ ]))
  ) inventory.lan.cables;

  nearEnds = map (cable: {
    inherit (cable) appliance port;
  }) steadyCables;

  portsByAppliance =
    ends: builtins.mapAttrs (_: map (end: end.port)) (builtins.groupBy (end: end.appliance) ends);

  # By id, so every panel lists them in the same order.
  vlans = builtins.sort (a: b: a.id < b.id) (
    builtins.attrValues (builtins.mapAttrs (name: vlan: vlan // { inherit name; }) inventory.lan.vlans)
  );

  hostsByAddress = builtins.listToAttrs (
    map (host: {
      name = inventory.lan.hosts.${host}.ip;
      value = host;
    }) (builtins.attrNames inventory.lan.hosts)
  );

  dotsOnly = builtins.replaceStrings [ "." ] [ "[.]" ];

  reservedAddresses = builtins.concatStringsSep "|" (
    map dotsOnly (builtins.attrNames hostsByAddress)
  );

  newDeviceDays = 30;

  # The deploy guard's lease check is janus itself, not a device.
  guardCheck = import ../modules/deploy-guard/check-client.nix;
in
{
  instance = inventory.router.machine;
  inherit (inventory.router) interfaces;
  appliances = builtins.attrNames inventory.appliances;
  inherit
    vlans
    hostsByAddress
    reservedAddresses
    newDeviceDays
    ;
  cableNearEnds = portsByAppliance nearEnds;
  cableEnds = builtins.listToAttrs (
    map (cable: {
      name = "${cable.appliance} ${cable.port}";
      value = cable.to;
    }) steadyCables
  );

  onPorts =
    portsOf: query:
    let
      matchers =
        appliance:
        ''name="${appliance}", interface=~"${builtins.concatStringsSep "|" portsOf.${appliance}}"'';
    in
    builtins.concatStringsSep "\n  or " (
      map (appliance: query (matchers appliance)) (builtins.attrNames portsOf)
    );

  newDevices =
    within:
    let
      leases = "janus_dhcp_lease_renewed_timestamp_seconds{${router}}";
      onNetwork =
        vlan:
        ''label_replace(min_over_time(janus_dhcp_lease_renewed_timestamp_seconds{${router}, address=~"${dotsOnly vlan.prefix}[.].+", address!~"${reservedAddresses}", mac!="${guardCheck.mac}"}[${within}]), "network", "${vlan.name}", "", "")'';
      ownVlans = builtins.filter (vlan: vlan.ownDevices) vlans;
      # A server keeping fewer days of records would take a returning device for a new one.
      keepsEnough = "prometheus_tsdb_retention_limit_seconds >= ${toString newDeviceDays} * 86400";
    in
    "bottomk by (mac) (1, (${builtins.concatStringsSep " or " (map onNetwork ownVlans)}) unless on (mac) present_over_time(${leases}[${toString newDeviceDays}d] offset ${within})) and on () ${keepsEnough}";
}
