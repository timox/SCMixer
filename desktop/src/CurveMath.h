#pragma once

#include <QJSEngine>
#include <QVariantList>

class CurveMath : public QObject {
    Q_OBJECT
public:
    explicit CurveMath(QObject *parent = nullptr);
    Q_INVOKABLE QVariant evaluate(const QString &kind, const QVariantList &args);

private:
    QJSEngine m_engine;
    QJSValue m_evaluate;
};
