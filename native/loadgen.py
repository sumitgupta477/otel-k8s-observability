#!/usr/bin/env python3
"""Send one checkout a second, like the loadgen pod in k8s/demo/shop.yaml."""
import time
import urllib.request

while True:
    try:
        urllib.request.urlopen("http://127.0.0.1:8080/checkout", timeout=5).read()
    except OSError:
        pass  # about 5% of orders fail by design
    time.sleep(1)
