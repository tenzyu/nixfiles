{
  mcp = {
    interface = "mcp0";
    address = "10.254.0.1";
    prefixLength = 32;
    hostname = "mcp.neko7.internal";
  };

  incus = {
    production = {
      interface = "incusbr0";
      gateway = "10.77.40.1/24";
      cidr = "10.77.40.0/24";
    };
    lab = {
      interface = "incuslab0";
      gateway = "10.77.41.1/24";
      cidr = "10.77.41.0/24";
    };
  };

  games = {
    ark = {
      hostAddress = "10.77.10.1";
      localAddress = "10.77.10.2";
    };
    rust = {
      hostAddress = "10.77.20.1";
      localAddress = "10.77.20.2";
    };
    minecraft = {
      hostAddress = "10.77.30.1";
      localAddress = "10.77.30.2";
    };
  };
}
