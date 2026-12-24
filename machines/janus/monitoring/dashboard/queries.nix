network:
let
  inherit (network) vlans reservedAddresses;

  router = ''instance="${network.instance}"'';
  named = name: expr: ''label_replace(${expr}, "network", "${name}", "", "")'';
  vlansBy =
    property:
    builtins.listToAttrs (
      map (vlan: {
        name = vlan.${property};
        value = vlan.name;
      }) vlans
    );
  showAs = names: [
    {
      type = "value";
      options = builtins.mapAttrs (_: text: { inherit text; }) names;
    }
  ];

  leases = ''{${router}, service_name="kea-dhcp4-server.service"} |~ "DHCP4_LEASE_(ALLOC|REUSE)" | regexp `hwtype=1 (?P<mac>[0-9a-f:]+)\].* lease (?P<address>(?P<network>[0-9]+[.][0-9]+[.][0-9]+)[.][0-9]+) has been`'';
in
{
  inherit
    router
    named
    showAs
    leases
    reservedAddresses
    ;
  mikrotik = ''${router}, job="mikrotik"'';

  perVlan = query: builtins.concatStringsSep " or " (map (vlan: named vlan.name (query vlan)) vlans);

  networkNames = showAs (
    vlansBy "interface" // vlansBy "prefix" // { ${network.interfaces.wan} = "internet"; }
  );
  hostNames = showAs (
    network.hostsByAddress // builtins.mapAttrs (_: _: network.instance) (vlansBy "gateway")
  );

  leaseTimes = "${leases} | label_format seen=`{{ __timestamp__ | unixEpoch }}` | unwrap seen";
  reservedLeases = ''${leases} | address =~ "${reservedAddresses}" | label_format name="{{.address}}"'';
  leaseName =
    expr:
    ''label_replace(label_replace(${expr}, "name", "($1)", "maker", "(.+)"), "name", "$1", "hostname", "(.+)")'';
}
