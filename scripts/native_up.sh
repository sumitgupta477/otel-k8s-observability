#!/usr/bin/env bash
# Runs the whole stack as ordinary Linux processes: no Docker, no Kubernetes,
# no root and no internet. Needs vendor/ from scripts/native_fetch.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

export RUN_DIR="$PWD/run"
PYTHON="${PYTHON:-python3}"
[[ -x vendor/bin/otelcol-contrib || -f vendor/bin/otelcol-contrib ]] || {
  echo "vendor/ is missing: run scripts/native_fetch.sh on a connected machine first" >&2; exit 1; }
chmod +x vendor/bin/*
scripts/native_down.sh >/dev/null
mkdir -p run/logs run/pids run/data
rm -f run/logs/*.log

start() {  # name command...
  local name=$1; shift
  # setsid gives each program its own process group, so native_down.sh can
  # stop it together with any children.
  setsid "$@" >"run/logs/$name.log" 2>&1 </dev/null &
  echo $! >"run/pids/$name"
}
wait_for() {  # name url
  for _ in $(seq 1 90); do
    if "$PYTHON" -c 'import sys,urllib.request as u; u.build_opener(u.ProxyHandler({})).open(sys.argv[1],timeout=2)' "$2" 2>/dev/null; then
      echo "    $1 is ready"; return; fi
    if ! kill -0 "$(cat "run/pids/$1")" 2>/dev/null; then break; fi
    sleep 1
  done
  echo "$1 did not start; last log lines:" >&2; tail -20 "run/logs/$1.log" >&2; exit 1
}

if [[ ! -x run/venv/bin/opentelemetry-instrument ]]; then
  echo "==> Installing the demo app from vendor/wheels"
  rm -rf run/venv
  "$PYTHON" -m venv run/venv
  run/venv/bin/pip install -q --no-index --find-links vendor/wheels -r app/requirements.txt
fi

echo "==> Backends"
# always_off: Jaeger would otherwise trace itself into the demo's data.
start jaeger env OTEL_TRACES_SAMPLER=always_off vendor/bin/jaeger --config native/jaeger.yaml
start prometheus vendor/bin/prometheus --config.file=native/prometheus.yml \
  --storage.tsdb.path=run/data/prometheus --storage.tsdb.retention.time=2d \
  --web.enable-otlp-receiver --web.listen-address=127.0.0.1:9090
start loki vendor/bin/loki -config.file=native/loki.yaml -config.expand-env=true
wait_for jaeger http://127.0.0.1:16686/
wait_for prometheus http://127.0.0.1:9090/-/ready
wait_for loki http://127.0.0.1:3100/ready

echo "==> Collectors: gateway, then agent"
start gateway vendor/bin/otelcol-contrib --config native/gateway.yaml
wait_for gateway http://127.0.0.1:13134/
start agent vendor/bin/otelcol-contrib --config native/agent.yaml
wait_for agent http://127.0.0.1:13133/

echo "==> Demo shop"
# The same settings as the otel-env ConfigMap in k8s/demo/shop.yaml.
service() {  # name port
  start "$1" env SERVICE_ROLE="$1" OTEL_SERVICE_NAME="$1" PORT="$2" \
    ORDERS_URL=http://127.0.0.1:8081 NO_PROXY=127.0.0.1 no_proxy=127.0.0.1 PYTHONUNBUFFERED=1 \
    OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:4317 OTEL_EXPORTER_OTLP_PROTOCOL=grpc \
    OTEL_TRACES_EXPORTER=otlp OTEL_METRICS_EXPORTER=otlp OTEL_LOGS_EXPORTER=none \
    OTEL_METRIC_EXPORT_INTERVAL=10000 OTEL_TRACES_SAMPLER=parentbased_always_on \
    OTEL_PROPAGATORS=tracecontext,baggage OTEL_SEMCONV_STABILITY_OPT_IN=http \
    OTEL_PYTHON_LOG_CORRELATION=true OTEL_PYTHON_LOG_LEVEL=info \
    OTEL_PYTHON_LOG_FORMAT='%(asctime)s %(levelname)s %(name)s trace_id=%(otelTraceID)s span_id=%(otelSpanID)s %(message)s' \
    run/venv/bin/opentelemetry-instrument run/venv/bin/python app/app.py
}
service orders 8081
wait_for orders http://127.0.0.1:8081/healthz
service frontend 8080
wait_for frontend http://127.0.0.1:8080/healthz
start loadgen env no_proxy=127.0.0.1 NO_PROXY=127.0.0.1 "$PYTHON" native/loadgen.py

if [[ -f vendor/grafana/bin/grafana ]]; then
  echo "==> Grafana"
  chmod +x vendor/grafana/bin/*
  "$PYTHON" native/render_grafana.py run
  start grafana env GF_AUTH_ANONYMOUS_ENABLED=true GF_AUTH_ANONYMOUS_ORG_ROLE=Admin \
    GF_AUTH_DISABLE_LOGIN_FORM=true GF_ANALYTICS_REPORTING_ENABLED=false \
    GF_ANALYTICS_CHECK_FOR_UPDATES=false GF_ANALYTICS_CHECK_FOR_PLUGIN_UPDATES=false \
    GF_PLUGINS_PREINSTALL_DISABLED=true GF_SERVER_HTTP_ADDR=127.0.0.1 \
    GF_PATHS_DATA="$RUN_DIR/data/grafana" GF_PATHS_LOGS="$RUN_DIR/data/grafana/log" \
    GF_PATHS_PROVISIONING="$RUN_DIR/grafana/provisioning" \
    vendor/grafana/bin/grafana server --homepath vendor/grafana
  wait_for grafana http://127.0.0.1:3000/api/health
  echo "Grafana:    http://localhost:3000"
fi
cat <<'MSG'
Jaeger:     http://localhost:16686
Prometheus: http://localhost:9090
Verify with: python3 scripts/smoke_test.py --native
Stop with:   scripts/native_down.sh      Logs: run/logs/
MSG
