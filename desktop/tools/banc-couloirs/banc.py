# Banc de la vue Couloirs : la vraie LaneView, hors écran, contre le moteur de démonstration.
# Exécute des étapes (JS, clics, glisser) et enregistre des captures. Voir LISEZMOI.md.
import json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
DESKTOP = os.path.dirname(os.path.dirname(HERE))
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
os.environ["QT_QUICK_CONTROLS_STYLE"] = "Basic"
from PySide6.QtCore import QUrl, QTimer, QCoreApplication, QSettings
from PySide6.QtGui import QGuiApplication, QFontDatabase
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuick import QQuickWindow
from PySide6.QtTest import QTest
from PySide6.QtCore import Qt, QPoint
def main():
    steps = json.load(open(sys.argv[1]))  # [{"js": "...", "wait": ms, "shot": "name"}]
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, ".banc", "captures")
    os.makedirs(out, exist_ok=True)
    QCoreApplication.setOrganizationName("SCMixerHarness"); QCoreApplication.setApplicationName("lanes")
    app = QGuiApplication(sys.argv[:1])
    if "--keep-settings" not in sys.argv: QSettings().clear()
    for f in os.listdir(os.path.join(DESKTOP, "resources", "fonts")):
        if f.endswith(".ttf"): QFontDatabase.addApplicationFont(os.path.join(DESKTOP, "resources", "fonts", f))
    base = open(os.path.join(HERE, ".banc", "demo-base.txt")).read().strip()
    engine = QQmlApplicationEngine()
    engine.addImportPath(os.path.join(HERE, "imports"))
    msgs = []
    engine.warnings.connect(lambda ws: [msgs.append(w.toString()) for w in ws])
    engine.setInitialProperties({})
    ctx = engine.rootContext()
    ctx.setContextProperty("demoBase", base)
    ctx.setContextProperty("demoParameters", json.load(open(os.path.join(HERE, ".banc", "parameters.json"))))
    engine.load(QUrl.fromLocalFile(os.environ.get("HARNESS_QML", os.path.join(HERE, "banc.qml"))))
    if not engine.rootObjects():
        print("\n".join(msgs)); sys.exit(1)
    win = engine.rootObjects()[0]
    queue = list(steps)
    def next_step():
        if not queue:
            app.quit(); return
        s = queue.pop(0)
        btn = {"left": Qt.LeftButton, "right": Qt.RightButton}
        if s.get("clickjs"):
            v = json.loads(run_js(engine, win, s["clickjs"])); v = json.loads(v) if isinstance(v, str) else v
            print("click", v); s["click"] = v
        if s.get("dclickjs"):
            v = json.loads(run_js(engine, win, s["dclickjs"])); v = json.loads(v) if isinstance(v, str) else v
            print("dclick", v); s["dclick"] = v
        if s.get("click"):
            x, y, *b = s["click"]
            QTest.mouseClick(win, btn[b[0] if b else "left"], Qt.NoModifier, QPoint(x, y))
        if s.get("dclick"):
            x, y = s["dclick"]
            QTest.mouseDClick(win, Qt.LeftButton, Qt.NoModifier, QPoint(x, y))
        if s.get("hover"):
            x, y = s["hover"]
            QTest.mouseMove(win, QPoint(x, y))
        if s.get("dragjs"):
            v = json.loads(run_js(engine, win, s["dragjs"])); s["drag"] = json.loads(v) if isinstance(v, str) else v
            print("drag", s["drag"])
        if s.get("drag"):
            x1, y1, x2, y2 = s["drag"]
            QTest.mouseMove(win, QPoint(x1, y1)); QTest.mousePress(win, Qt.LeftButton, Qt.NoModifier, QPoint(x1, y1))
            for k in range(1, 11):
                QTest.mouseMove(win, QPoint(int(x1 + (x2 - x1) * k / 10), int(y1 + (y2 - y1) * k / 10)), 15)
            QTest.mouseRelease(win, Qt.LeftButton, Qt.NoModifier, QPoint(x2, y2))
        if s.get("js"):
            from PySide6.QtQml import QJSValue
            r = engine.evaluate(s["js"]) if False else None
            win.setProperty("_js", s["js"])
            res = win.metaObject()  # noqa
            # Exécuté dans le contexte de la fenêtre.
            val = engine.rootContext().objectForName if False else None
            ret = run_js(engine, win, s["js"])
            if ret is not None and s.get("print"): print("JS>", ret)
        def after():
            if s.get("shot"):
                img = win.grabWindow() if hasattr(win,'grabWindow') else QQuickWindow.grabWindow(win)
                img.save(os.path.join(out, s["shot"] + ".png"))
                print("shot", s["shot"])
            next_step()
        QTimer.singleShot(s.get("wait", 300), after)
    QTimer.singleShot(1500, next_step)
    QTimer.singleShot(int(os.environ.get("HARNESS_LIMIT","60000")), app.quit)
    app.exec()
    seen = set()
    for m in msgs:
        if m not in seen: print("WARN", m); seen.add(m)
def run_js(engine, win, code):
    from PySide6.QtQml import QQmlExpression
    e = QQmlExpression(engine.rootContext(), win, code)
    v = e.evaluate()
    if e.hasError(): print("JSERR", e.error().toString())
    try: return json.dumps(v[0] if isinstance(v, tuple) else v, default=str)[:2000]
    except Exception: return str(v)[:2000]
main()
