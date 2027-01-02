{ inputs }:
final: _:
let
  claude-code = inputs.claude-code.packages.${final.stdenv.hostPlatform.system}.default;
in
{
  local = {
    edcb = final.callPackage ./edcb { upstream = inputs.edcb; };
    b25-decoder = final.callPackage ./b25-decoder { upstream = inputs.b25-decoder; };
    tsreplace = final.callPackage ./tsreplace { upstream = inputs.tsreplace; };
    amatsukaze = final.callPackage ./amatsukaze { artifacts = inputs.amatsukaze-artifacts; };
    konomitv = final.callPackage ./konomitv {
      upstream = inputs.konomitv;
      thirdparty = inputs.konomitv-thirdparty;
      inherit inputs;
    };
    torne-receiver = final.callPackage ./torne-receiver { upstream = inputs.torne-driver; };
    mirakc-arib = final.callPackage ./mirakc-arib { upstream = inputs.mirakc-arib; };
    mirakc = final.callPackage ./mirakc {
      upstream = inputs.mirakc;
      swaggerUi = inputs.mirakc-swagger-ui;
    };
    bondriver-linuxmirakurun = final.callPackage ./bondriver-linuxmirakurun {
      upstream = inputs.bondriver-linuxmirakurun;
    };
    browser-control-mcp = final.callPackage ./browser-control-mcp {
      upstream = inputs.browser-control-mcp;
    };
    foxmcp = final.callPackage ./foxmcp {
      upstream = inputs.foxmcp;
      mcpV1 = inputs.mcp-python-sdk-v1;
    };
    onepassword-provision = final.callPackage ./onepassword-provision { };
    t3code = final.callPackage ./t3code {
      upstream = inputs.t3code-nightly;
      inherit claude-code;
    };
  };
}
