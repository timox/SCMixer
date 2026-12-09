import re
from pathlib import Path
qml=Path("desktop/qml")
items={p:p.read_text(encoding="utf-8-sig") for p in sorted(qml.rglob("*")) if p.suffix in (".qml",".js")}
checks={
 "Imports Theme.js":r"^import .*Theme\.js",
 "Couleurs hexadécimales entre guillemets, hors Theme.js":r"""["']#[0-9a-fA-F]{3}(?:[0-9a-fA-F]{3})?(?:[0-9a-fA-F]{2})?["']""",
 "Tailles de police littérales":r"\bpixelSize:\s*\d+(?:\.\d+)?",
 "Polices Canvas littérales":r"""\.font\s*=\s*["'][^"'\n]*\d+px[^"'\n]*["']""",
 "Rayons littéraux":r"\bradius:\s*\d+(?:\.\d+)?\b",
 "Appels HTTP QML/JS (client, Api, api)":r"\b(?:client|Api|api)\s*\??\.\s*(?:getLatest|get|put|patchStage|patch|post|del)\s*\(",
 "Occurrences de /api/":r"/api/",
 "Gestionnaires onResponseReceived":r"\bonResponseReceived\b",
}
for label,pat in checks.items():
    matches=[len(re.findall(pat,txt,re.M)) for p,txt in items.items() if p.name!='Theme.js']
    print(label,sum(matches),sum(i>0 for i in matches),sep=" | ")
ws=items[qml/"panels/ProcessingWorkspace.qml"]
print("Clés du switch",re.findall(r'case "([^"]+)"',ws))
cpp=Path("desktop/src/CurveMath.cpp").read_text(encoding="utf8")
print("CurveMath (lignes / méthodes)",len(cpp.splitlines()),re.findall(r'\bCurveMath::(\w+)\(',cpp))
spec=Path("engine/openapi.yaml").read_text(encoding="utf8")
print("OpenAPI (chemins / opérations)",len(re.findall(r"^  /.*?:\s*$",spec,re.M)),len(re.findall(r"^    (?:get|put|delete|patch|post):",spec,re.M)))
