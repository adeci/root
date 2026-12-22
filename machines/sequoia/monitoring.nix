# Monitoring agent settings: raidho metrics and alerts.
let
  raidho = ''instance="sequoia", job="raidho"'';
in
{
  exporters = {
    # cloudflared's own default port, here open to the tailnet.
    cloudflared = 20241;
    raidho = 9484;
  };

  rules = [
    {
      alert = "RaidhoAccountAuthError";
      expr = ''raidho_accounts{${raidho}, state="auth_error"} > 0'';
      for = "5m";
      labels.severity = "warning";
      annotations = {
        summary = "raidho {{ $labels.upstream }} needs re-login";
        description = "{{ $value }} {{ $labels.upstream }} account(s) on {{ $labels.instance }} are in auth_error; re-authenticate in the raidho admin page.";
      };
    }
    {
      alert = "RaidhoProtocolDrift";
      # 12h so an overnight signal still notifies when quiet hours end; fetch failures need 3+ hits to skip transient blips.
      expr = ''
        increase(raidho_drift_total{${raidho}, signal!~"catalog_fetch_failed|price_fetch_failed"}[12h]) > 0
        or increase(raidho_drift_total{${raidho}, signal=~"catalog_fetch_failed|price_fetch_failed"}[12h]) >= 3
      '';
      labels = {
        severity = "warning";
        send_resolved = "false";
      };
      annotations = {
        summary = "raidho saw upstream drift ({{ $labels.signal }})";
        description = "Upstream protocol or refresh drift ({{ $labels.signal }}) occurred on {{ $labels.instance }}; check `journalctl -u raidho` there.";
      };
    }
    {
      alert = "RaidhoCaptureDropped";
      # 12h so an overnight drop still notifies when quiet hours end.
      expr = "increase(raidho_capture_dropped_total{${raidho}}[12h]) > 0";
      labels = {
        severity = "warning";
        send_resolved = "false";
      };
      annotations = {
        summary = "raidho dropped captured requests";
        description = "The capture queue on {{ $labels.instance }} dropped attempts; check disk I/O and `journalctl -u raidho` there.";
      };
    }
  ];
}
