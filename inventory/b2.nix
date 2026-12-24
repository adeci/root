let
  # One account, so every bucket shares it.
  region = "us-east-005";
in
{
  inherit region;
  s3Endpoint = "s3.${region}.backblazeb2.com";

  # Holds the Terraform state, so made by hand.
  stateBucket = "adeci-terraform-state";

  buckets = {
    resticBackups = {
      name = "adeci-restic-backups";
      credentials = {
        generator = "restic-b2-credentials";
        file = "env";
      };
    };
    ziplineShares = {
      name = "adeci-shares";
      credentials = {
        machine = "conduit";
        generator = "zipline-b2-credentials";
        file = "env";
      };
    };
  };
}
