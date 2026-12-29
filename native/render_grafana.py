#!/usr/bin/env python3
"""Reuse the Kubernetes Grafana files for the native stack.

Only the backend addresses, the log selector and the one Kubernetes-only
panel (pod CPU) change, so the two modes can't drift apart.
Usage: render_grafana.py RUN_DIR
"""
import json
import pathlib
import sys

run = pathlib.Path(sys.argv[1]).resolve()
src = pathlib.Path(__file__).resolve().parent.parent / "k8s/backends/grafana"
prov = run / "grafana/provisioning"
dash = run / "grafana/dashboards"
for d in (prov / "datasources", prov / "dashboards", dash):
    d.mkdir(parents=True, exist_ok=True)

text = (src / "datasources.yaml").read_text()
text = text.replace(".observability.svc.cluster.local", "")
for name in ("prometheus", "loki", "jaeger"):
    text = text.replace(f"http://{name}:", "http://127.0.0.1:")
text = text.replace('k8s_namespace_name="demo"', 'deployment_environment_name="native"')
(prov / "datasources/datasources.yaml").write_text(text)

text = (src / "dashboards.yaml").read_text()
(prov / "dashboards/dashboards.yaml").write_text(
    text.replace("/var/lib/grafana/dashboards", str(dash)))

board = json.loads((src / "otel-demo-dashboard.json").read_text())
for panel in board["panels"]:
    for target in panel.get("targets", []):
        if "k8s_pod_cpu_usage" in target.get("expr", ""):
            panel["title"] = "Process CPU (from the agent)"
            target["expr"] = ("sum by (process_executable_name, process_pid) "
                              "(rate(process_cpu_time_seconds_total[1m]))")
            target["legendFormat"] = "{{process_executable_name}} ({{process_pid}})"
(dash / "otel-demo-dashboard.json").write_text(json.dumps(board, indent=2))
