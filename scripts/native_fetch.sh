#!/usr/bin/env bash
# Downloads everything native mode needs into vendor/. This is the ONLY step
# that uses the internet; run it once on a connected Linux x86-64 machine.
# WITH_GRAFANA=0 skips Grafana (the pipeline and smoke test don't need it).
set -euo pipefail
cd "$(dirname "$0")/.."

PY_VERSION="${PY_VERSION:-3.12}"   # Python version on the machine that will RUN it
OTELCOL=0.167.0 PROM=3.16.0 LOKI=3.7.9 JAEGER=2.23.0 GRAFANA=13.3.0
GH=https://github.com
mkdir -p vendor/bin vendor/wheels vendor/tmp

fetch() {  # url sha256 -> vendor/tmp/<file>
  local f="vendor/tmp/${1##*/}"
  if ! echo "$2  $f" | sha256sum -c --status 2>/dev/null; then
    echo "==> ${1##*/}"
    curl -fsSL --retry 3 -o "$f" "$1"
    echo "$2  $f" | sha256sum -c --quiet
  fi
}

fetch "$GH/open-telemetry/opentelemetry-collector-releases/releases/download/v$OTELCOL/otelcol-contrib_${OTELCOL}_linux_amd64.tar.gz" \
  d18d46290e760f6bdd3bed1a5d867e3431609532f429976d70082f37418872b8
fetch "$GH/prometheus/prometheus/releases/download/v$PROM/prometheus-$PROM.linux-amd64.tar.gz" \
  68727009472a2c02e1ff7f062fd5b3e637285bffc8fc2d340c76fb449d6e0f34
fetch "$GH/grafana/loki/releases/download/v$LOKI/loki-linux-amd64.zip" \
  17a5fae28ce733b3560c27c76620920b169bd2aea9473947b733b511f92e81dd
fetch "$GH/jaegertracing/jaeger/releases/download/v$JAEGER/jaeger-$JAEGER-linux-amd64.tar.gz" \
  4b7bd152ed31d2205e4e73b873d289c61cd3fabaecc86443070143448d40b753

tar -xzf "vendor/tmp/otelcol-contrib_${OTELCOL}_linux_amd64.tar.gz" -C vendor/bin otelcol-contrib
tar -xzf "vendor/tmp/prometheus-$PROM.linux-amd64.tar.gz" -C vendor/bin --strip-components=1 "prometheus-$PROM.linux-amd64/prometheus"
tar -xzf "vendor/tmp/jaeger-$JAEGER-linux-amd64.tar.gz" -C vendor/bin --strip-components=1 "jaeger-$JAEGER-linux-amd64/jaeger"
python3 -m zipfile -e vendor/tmp/loki-linux-amd64.zip vendor/tmp
mv vendor/tmp/loki-linux-amd64 vendor/bin/loki
chmod +x vendor/bin/*

if [[ "${WITH_GRAFANA:-1}" == "1" && ! -x vendor/grafana/bin/grafana ]]; then
  echo "==> grafana-$GRAFANA"
  url="https://dl.grafana.com/oss/release/grafana-$GRAFANA.linux-amd64.tar.gz"
  curl -fsSL --retry 3 -o vendor/tmp/grafana.tar.gz "$url"
  echo "$(curl -fsSL "$url.sha256" | cut -c1-64)  vendor/tmp/grafana.tar.gz" | sha256sum -c --quiet
  mkdir -p vendor/grafana
  tar -xzf vendor/tmp/grafana.tar.gz -C vendor/grafana --strip-components=1
fi

echo "==> Python wheels for Python $PY_VERSION"
python3 -m pip download -q -r app/requirements.txt -d vendor/wheels --only-binary=:all: \
  --python-version "$PY_VERSION" --implementation cp \
  --platform manylinux_2_28_x86_64 --platform manylinux2014_x86_64 --platform any

rm -rf vendor/tmp
du -sh vendor
