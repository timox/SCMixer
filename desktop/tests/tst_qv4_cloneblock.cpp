#include <QCoreApplication>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QUrl>
#include <cstdio>
#include <memory>

// Défaut présumé de Qt 6.12 (docs/defaut-qt-v4-cloneblock.md) : sous GC agressif, le cas minimal
// tests/qt-defaut/clone-block.qml plante dans le ramasse-miettes de QV4. Ce test échoue (plantage)
// tant que le défaut existe ; il ne masque rien et ne change pas le comportement de tst_qml.
int main(int argc, char **argv)
{
    qputenv("QV4_MM_AGGRESSIVE_GC", "1");
    QCoreApplication app(argc, argv);
    QQmlEngine engine;
    QQmlComponent component(&engine,
                            QUrl::fromLocalFile(QStringLiteral(DESKTOP_SOURCES "/tests/qt-defaut/clone-block.qml")));
    std::unique_ptr<QObject> root(component.create());
    if (!root) {
        std::fprintf(stderr, "Cas minimal non chargé : %s\n", qPrintable(component.errorString()));
        return 2;
    }
    const int total = root->property("total").toInt();
    std::printf(
        "Cas minimal terminé sans plantage (total %d) : le défaut QV4 CloneBlockContext ne se reproduit plus.\n",
        total);
    return total == 120 ? 0 : 3;
}
