{
  writeShellApplication,
  _1password-cli,
  hostname,
  jq,
}:
writeShellApplication {
  name = "onepassword-provision";
  runtimeInputs = [
    _1password-cli
    hostname
    jq
  ];
  text = builtins.readFile ./provision.sh;
}
