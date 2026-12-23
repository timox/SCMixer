#include <QApplication>
#include <QDial>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLabel>
#include <QMessageBox>
#include <QPushButton>
#include <QSlider>
#include <QtTest/QTest>

static QColor color(const QJsonValue &value)
{
    const auto rgba = value.toArray();
    return QColor::fromRgbF(rgba[0].toDouble(), rgba[1].toDouble(), rgba[2].toDouble(), rgba[3].toDouble());
}

static QWidget *render(const QJsonObject &node, QWidget *parent = nullptr)
{
    const QString kind = node["type"].toString();
    const QString tint = color(node["color"]).name(QColor::HexArgb);
    const auto frame = node["frame"].toArray();
    const int value = qRound(node["value"].toDouble() * 1000);
    QWidget *widget;
    if (kind == "LABEL" || kind == "TEXT") {
        auto *label = new QLabel(node["text"].toString(), parent);
        label->setAlignment(Qt::AlignCenter);
        label->setWordWrap(kind == "TEXT");
        label->setStyleSheet(QString("color: %1; font-size: %2px; background: %3;")
                                 .arg(color(node["foreground"]).name(QColor::HexArgb))
                                 .arg(node["fontSize"].toInt())
                                 .arg(node["background"].toBool() ? tint : "transparent"));
        widget = label;
    } else if (kind == "FADER") {
        auto *slider = new QSlider(node["horizontal"].toBool() ? Qt::Horizontal : Qt::Vertical, parent);
        slider->setRange(0, 1000);
        slider->setValue(value);
        slider->setStyleSheet(QString(
            "QSlider { background:#151c24; border:1px solid #3b4654; border-radius:4px; }"
            "QSlider::groove:vertical { width:4px; background:#344454; margin:9px 0; }"
            "QSlider::groove:horizontal { height:4px; background:#344454; margin:0 9px; }"
            "QSlider::handle:vertical { height:14px; margin:0 -8px; background:%1; border-radius:3px; }"
            "QSlider::handle:horizontal { width:14px; margin:-8px 0; background:%1; border-radius:3px; }").arg(tint));
        widget = slider;
    } else if (kind == "RADIAL") {
        auto *dial = new QDial(parent);
        dial->setRange(0, 1000);
        dial->setValue(value);
        auto palette = dial->palette();
        palette.setColor(QPalette::Button, color(node["color"]));
        dial->setPalette(palette);
        widget = dial;
    } else if (kind == "BUTTON") {
        auto *button = new QPushButton(node["text"].toString(), parent);
        button->setCheckable(node["toggle"].toBool());
        button->setChecked(value != 0);
        button->setStyleSheet(QString(
            "QPushButton { color:#eff6fc; background:#202a35; border:1px solid %1; border-radius:4px; }"
            "QPushButton:pressed, QPushButton:checked { background:%1; color:#091218; }").arg(tint));
        widget = button;
    } else {
        widget = new QWidget(parent);
        widget->setAttribute(Qt::WA_StyledBackground);
        widget->setStyleSheet(QString("QWidget { background:%1; border:%2; }")
                                  .arg(node["background"].toBool() ? tint : "transparent",
                                       node["outline"].toBool() ? "1px solid #566575" : "none"));
    }
    const auto name = node["name"].toString();
    widget->setObjectName(name);
    widget->setAccessibleName(name);
    widget->setGeometry(frame[0].toInt(), frame[1].toInt(), frame[2].toInt(), frame[3].toInt());
    for (const auto &child : node["children"].toArray())
        render(child.toObject(), widget);
    if (!node["visible"].toBool())
        widget->hide();
    return widget;
}

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    app.setStyle("Fusion");
    const auto args = app.arguments();
    const bool sample = args.contains("--sample");
    const bool verify = args.contains("--verify");
    QFile file(sample ? ":/sample.json" : ":/mixxx.json");
    if (!file.open(QIODevice::ReadOnly)) {
        QMessageBox::critical(nullptr, "TouchOSC", "Maquette embarquée introuvable.");
        return 2;
    }
    const auto layout = QJsonDocument::fromJson(file.readAll()).object();
    const auto root = layout.value("root").toObject();
    if (root.isEmpty())
        return 3;
    auto *window = render(root);
    window->setWindowTitle(sample ? "TouchOSC — maquette source" : "TouchOSC — Mixxx 4x2 · essai de rendu");
    window->setFixedSize(window->size());
    window->show();
    if (!verify)
        return app.exec();

    app.processEvents();
    if (!window->isVisible() || (sample && layout["warnings"].toArray().isEmpty()))
        return 4;
    auto *slider = window->findChild<QSlider *>(sample ? "fader1" : "deck1-fader");
    auto *dial = window->findChild<QDial *>(sample ? "radial1" : "deck1-eq");
    auto *button = window->findChild<QPushButton *>(sample ? "button2" : "deck1-cue");
    if (!slider || !dial || !button || !slider->isVisible() || !dial->isVisible() || !button->isVisible())
        return 5;
    const QRect expected = sample ? QRect(70, 105, 50, 200) : QRect(24, 186, 36, 124);
    if (slider->geometry() != expected)
        return 6;
    if (!sample && (window->findChildren<QSlider *>().size() != 6 ||
                    window->findChildren<QDial *>().size() != 4 ||
                    window->findChildren<QPushButton *>().size() != 4))
        return 7;
    const int initialLevel = slider->value();
    QTest::keyClick(slider, Qt::Key_Up);
    const int initialEq = dial->value();
    QTest::keyClick(dial, Qt::Key_Right);
    bool clicked = false;
    QObject::connect(button, &QPushButton::clicked, window, [&] { clicked = true; });
    QTest::mouseClick(button, Qt::LeftButton);
    if (slider->value() == initialLevel || dial->value() == initialEq || !clicked)
        return 8;
    const auto path = sample ? "TouchOSC-source.png" : "TouchOSC-Mixxx.png";
    return window->grab().save(path) ? 0 : 9;
}
