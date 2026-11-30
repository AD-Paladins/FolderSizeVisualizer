#!/usr/bin/env python3
"""audit-ternary: usa `audit` como sub-agente con el modelo Ternary-Bonsai-2.5-27B-Q2_0.

Reutiliza TODO el generador de prompts de `audit` (diff anotado, checklists por dominio,
reglas del proyecto, exclusiones, guardias de tokens). La unica cosa que cambia es la
inferencia: en vez de que el propio script hable con el modelo, orquestador (yo) make el
POST al llama-server local. `audit` sigue siendo el "revisor"; Ternary es el motor.

Uso: identico a `audit`. Ejemplos:
  python3 audit-ternary.py --intent "añade escaneo de dispositivos de simulador"
  python3 audit-ternary.py --staged --intent "..."
  python3 audit-ternary.py --base main --intent "..."
  python3 audit-ternary.py FolderSizeVisualizer/Services --intent "..."

Modelo: Ternary-Bonsai-2.5-27B-Q2_0.gguf  Contexto: ~96K (98304)
"""
import json
import os
import sys
import urllib.error
import urllib.request
from importlib.machinery import SourceFileLoader

URL = "http://192.168.50.122:8081/v1"
MODEL = "Ternary-Bonsai-2.5-27B-Q2_0.gguf"
MAX_INPUT = 96000          # ~96K de contexto
MAX_OUTPUT = 16384         # incluye razonamiento
TEMP = 1.0
TIMEOUT = 3600

top = os.getcwd()
audit = SourceFileLoader("audit", os.path.join(top, "audit")).load_module()


def patched_ask(args, prompt):
    """POST al modelo como lo hace `audit`, pero apuntando a Ternary."""
    body = {
        "model": MODEL,
        "messages": [
            {"role": "system", "content": audit.SYSTEM.replace("{lang}", args.lang)},
            {"role": "user", "content": prompt},
        ],
        "temperature": args.temp,
        "top_p": 0.95,
        "top_k": 20,
        "min_p": 0.0,
        "max_tokens": args.max_tokens,
        "stream": False,
    }
    req = urllib.request.Request(URL.rstrip("/") + "/chat/completions",
                                 data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=TIMEOUT) as r:
        return json.load(r)


audit.ask = patched_ask
# main() arma su propio argparse; le inyecto el tope de entrada a 96K.
sys.argv = ["audit", "--max-input-tokens", str(MAX_INPUT)]
audit.main()
