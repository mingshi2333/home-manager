# Official application and matching Gecko runtime; refreshed automatically by `hmu` / `nix run .#update`.
{ fetchurl }:
let
  meta = builtins.fromJSON (builtins.readFile ./zotero.json);
in
{
  inherit (meta) version;
  src = fetchurl {
    inherit (meta) url hash;
  };
}
