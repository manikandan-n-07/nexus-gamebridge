"""Windowless Python entry point for NEXUS GAMEBRIDGE background PC controller."""

import sys
from pathlib import Path

_DIR = str(Path(__file__).resolve().parent)
if _DIR not in sys.path:
    sys.path.insert(0, _DIR)

from nexus_bg_host import main

if __name__ == "__main__":
    raise SystemExit(main())
