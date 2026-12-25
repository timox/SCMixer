"""Resolve a manual selection against the JSON files in the checked-out commit."""
import json
import os
import re
from pathlib import Path

MODELS = Path(__file__).resolve().parents[3] / "models"


def catalog():
    return {p.stem: p for p in MODELS.glob("*.json")
            if p.is_file() and not p.is_symlink() and p.stem != "all" and len(p.stem) <= 60
            and re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", p.stem)}


def selection(value):
    files = catalog()
    if not files and not list(MODELS.glob("*.json")):
        raise ValueError("Bibliothèque vide. Ajoutez un export JSON dans models/ avant de compiler.")
    if value.strip() == "all":
        names = sorted(files)
        if len(files) != len(list(MODELS.glob("*.json"))):
            raise ValueError("Nom JSON invalide dans models/ (voir models/README.md)")
    else:
        names = [name.strip().removesuffix(".json") for name in value.split(",")]
    if not names or len(names) > 256 or any(n not in files for n in names):
        raise ValueError("Sélection invalide ou modèle absent de models/ (1 à 256 fichiers)")
    if len(set(names)) != len(names):
        raise ValueError("Un modèle apparaît plusieurs fois")
    return names


if __name__ == "__main__":
    try:
        names = selection(os.environ["SELECTION"])
    except ValueError as error:
        raise SystemExit(f"::error::{error}") from None
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        print("models=" + json.dumps(names), file=output)
