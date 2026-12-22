# Series values are a minute apart, promtool's default.
let
  noAlert = alertname: time: {
    inherit alertname;
    eval_time = time;
    exp_alerts = [ ];
  };

  firing = alertname: time: alerts: {
    inherit alertname;
    eval_time = time;
    exp_alerts = alerts;
  };

  authError = {
    exp_labels = {
      instance = "sequoia";
      job = "raidho";
      upstream = "claude";
      state = "auth_error";
      severity = "warning";
    };
    exp_annotations = {
      summary = "raidho claude needs re-login";
      description = "1 claude account(s) on sequoia are in auth_error; re-authenticate in the raidho admin page.";
    };
  };

  protocolDrift = signal: {
    exp_labels = {
      instance = "sequoia";
      job = "raidho";
      inherit signal;
      severity = "warning";
      send_resolved = "false";
    };
    exp_annotations = {
      summary = "raidho saw upstream drift (${signal})";
      description = "Upstream protocol or refresh drift (${signal}) occurred on sequoia; check `journalctl -u raidho` there.";
    };
  };

  captureDropped = {
    exp_labels = {
      instance = "sequoia";
      job = "raidho";
      severity = "warning";
      send_resolved = "false";
    };
    exp_annotations = {
      summary = "raidho dropped captured requests";
      description = "The capture queue on sequoia dropped attempts; check disk I/O and `journalctl -u raidho` there.";
    };
  };
in
{
  inherit (import ./monitoring.nix) rules;

  tests = [
    {
      name = "an account stuck in auth_error for 5 minutes alerts and clears on re-login";
      input_series = [
        {
          series = ''raidho_accounts{instance="sequoia", job="raidho", upstream="claude", state="auth_error"}'';
          values = "0x2 1x10 0x5";
        }
        {
          series = ''raidho_accounts{instance="sequoia", job="raidho", upstream="codex", state="auth_error"}'';
          values = "0x17";
        }
      ];
      alert_rule_test = [
        (noAlert "RaidhoAccountAuthError" "6m")
        (firing "RaidhoAccountAuthError" "8m" [ authError ])
        (noAlert "RaidhoAccountAuthError" "14m")
      ];
    }

    {
      name = "a brief auth_error resolved within 5 minutes does not alert";
      input_series = [
        {
          series = ''raidho_accounts{instance="sequoia", job="raidho", upstream="codex", state="auth_error"}'';
          values = "0x2 1x3 0x10";
        }
      ];
      alert_rule_test = [
        (noAlert "RaidhoAccountAuthError" "5m")
        (noAlert "RaidhoAccountAuthError" "8m")
      ];
    }

    {
      name = "a protocol drift signal alerts immediately and survives quiet hours";
      input_series = [
        {
          series = ''raidho_drift_total{instance="sequoia", job="raidho", signal="claude_gate_rejected_cli"}'';
          values = "0x5 1x750";
        }
      ];
      alert_rule_test = [
        (noAlert "RaidhoProtocolDrift" "4m")
        (firing "RaidhoProtocolDrift" "6m" [ (protocolDrift "claude_gate_rejected_cli") ])
        (firing "RaidhoProtocolDrift" "10h" [ (protocolDrift "claude_gate_rejected_cli") ])
        (noAlert "RaidhoProtocolDrift" "12h15m")
      ];
    }

    {
      name = "transient catalog or price fetch failures are ignored until 3 happen within 12 hours";
      input_series = [
        {
          series = ''raidho_drift_total{instance="sequoia", job="raidho", signal="catalog_fetch_failed"}'';
          values = "0x60 1x60 2x60 3x60";
        }
        {
          series = ''raidho_drift_total{instance="sequoia", job="raidho", signal="price_fetch_failed"}'';
          values = "0x60 1x60 2x120";
        }
      ];
      alert_rule_test = [
        (noAlert "RaidhoProtocolDrift" "2h30m")
        (firing "RaidhoProtocolDrift" "3h15m" [ (protocolDrift "catalog_fetch_failed") ])
      ];
    }

    {
      name = "a dropped capture alerts immediately and clears after 12 hours";
      input_series = [
        {
          series = ''raidho_capture_dropped_total{instance="sequoia", job="raidho"}'';
          values = "0x5 1x750";
        }
      ];
      alert_rule_test = [
        (noAlert "RaidhoCaptureDropped" "4m")
        (firing "RaidhoCaptureDropped" "6m" [ captureDropped ])
        (noAlert "RaidhoCaptureDropped" "12h15m")
      ];
    }
  ];
}
