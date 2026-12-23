"""Use FaustCollision with scsynth's control ramps on audio-rate MulAdd."""
import sys
from pathlib import Path


def main():
    sys.path.insert(0, str(Path.cwd()))
    from translator import build

    # Scope the override to this translation process. Never modify the checkout.
    table = build.load_table()
    table["MulAdd"]["kr_interpolate"] = ["mul", "add"]
    build.load_table = lambda: table
    build.main()


if __name__ == "__main__":
    main()
