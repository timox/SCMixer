"""Use FaustCollision with scsynth's control ramps on audio-rate MulAdd."""
import sys
from pathlib import Path


def portable_table():
    from translator.codegen import load_table

    # Scope the override to this translation process. Never modify the checkout.
    table = load_table()
    table["MulAdd"]["kr_interpolate"] = ["mul", "add"]
    return table


def main():
    sys.path.insert(0, str(Path.cwd()))
    from translator import build

    table = portable_table()
    build.load_table = lambda: table
    build.main()


if __name__ == "__main__":
    main()
