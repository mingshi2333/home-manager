# Official application and matching Gecko runtime; do not substitute nixpkgs Firefox.
{ fetchurl }:
{
  version = "10.0.2";
  src = fetchurl {
    url = "https://download.zotero.org/client/release/10.0.2/Zotero-10.0.2_linux-x86_64.tar.xz";
    hash = "sha256-X37Uhr8tqscDuQVQDdgja1tpgvd1nwaZYQrJJnZLKpA=";
  };
}
