#!/usr/bin/env python3
"""Run the workspace VCS bitmap codec with the E603 VDB profile and checkout write guard."""

import sys
from pathlib import Path

DUT = Path(__file__).resolve().parents[2]
_CODEC = DUT.parent / 'dv/vcs/codec'
if str(_CODEC) not in sys.path:
    sys.path.insert(0, str(_CODEC))

from index import main  # noqa: E402


if __name__ == '__main__':
    main(default_profile='e603', default_guard_checkout=DUT)
