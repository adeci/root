{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  # V100s only (sm_70); CUDA 13 dropped Volta.
  cuda = pkgs.pkgsForCudaArch.sm_70.cudaPackages_12;

  llamaCpp =
    (pkgs.callPackage "${inputs.llama-cpp}/.devops/nix/package.nix" {
      llamaVersion = inputs.llama-cpp.shortRev;
      useCuda = true;
      cudaPackages = cuda;
      useWebUi = false;
    }).overrideAttrs
      (old: {
        # The CUDA backend includes nvml.h, which upstream's package does not provide.
        buildInputs = old.buildInputs ++ [ cuda.cuda_nvml_dev ];
        # Upstream builds the web UI even when unused, and that build fails in the sandbox.
        webui = null;
        # As nixpkgs builds it: under Nix the build's own defaults leave the CPU backend without AVX2.
        cmakeFlags = old.cmakeFlags ++ [
          (lib.cmakeBool "GGML_BACKEND_DL" true)
          (lib.cmakeBool "GGML_CPU_ALL_VARIANTS" true)
        ];
      });

  # Each is fetched from Hugging Face at its first load, with the projector its repository holds.
  models = {
    "qwen3.8-27b" = {
      hf-repo = "0bserverx/Qwen3.8-27B-Heretic-Abliterated-Uncensored-GGUF";
      hf-file = "RVN-Q8_0-multilingual.gguf";
      # The draft head is the repository's mtp-RVN.gguf, fetched with it.
      spec-type = "draft-mtp";
      spec-draft-n-max = 2;
    };
    "sage-a1.5" = {
      hf-repo = "SC117/Sage-A1.5-abliterated-MTP-FIT-GGUF";
      hf-file = "Sage-A1.5-abliterated-MTP-FIT-reference-23.61GiB-Q5_K_M.gguf";
      spec-type = "draft-mtp";
      # Its card's sampling: this file carries none, unlike the other two.
      temp = 1.0;
      top-k = 20;
      min-p = 0;
      presence-penalty = 1.5;
    };
    "inkling-2-mini" = {
      hf-repo = "yanauto/Inkling-2-Mini-heretic-full-GGUF";
      hf-file = "Inkling-2-Mini-heretic-full-Q8_0.gguf";
    };
  };

  presets = pkgs.writeText "llama-cpp-models.ini" (
    lib.generators.toINI { } (
      models
      // {
        # Otherwise each downloaded file is listed a second time, under its repository's name.
        "*".dedup-cache-models = true;
      }
    )
  );

  apiKey = config.clan.core.vars.generators.llama-cpp.files.api-key;
in
{
  clan.core.vars.generators.llama-cpp = {
    files.api-key = { };
    runtimeInputs = [ pkgs.openssl ];
    script = ''
      openssl rand -hex 32 > "$out/api-key"
    '';
  };

  services.llama-cpp = {
    enable = true;
    package = llamaCpp;
    settings = {
      # IPv4 as well: the tailnet name resolves to both.
      host = "::";
      port = 9931;
      api-key-file = "%d/api-key";
      models-preset = presets;
      # Each model wants most of both cards.
      models-max = 1;
    };
  };

  systemd.services.llama-cpp = {
    # With both cards at the seats it would serve from the CPU.
    unitConfig.ConditionPathExistsGlob = "/proc/driver/nvidia/gpus/*";
    serviceConfig.LoadCredential = [ "api-key:${apiKey.path}" ];
  };
}
