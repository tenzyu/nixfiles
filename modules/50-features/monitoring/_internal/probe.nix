exporter: name: module: target: {
  job_name = name;
  metrics_path = "/probe";
  params.module = [module];
  static_configs = [{targets = [target];}];
  relabel_configs = [
    {
      source_labels = ["__address__"];
      target_label = "__param_target";
    }
    {
      source_labels = ["__param_target"];
      target_label = "instance";
    }
    {
      target_label = "__address__";
      replacement = "${exporter.listenAddress}:${toString exporter.port}";
    }
  ];
}
