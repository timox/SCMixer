#include "CurveMath.h"

CurveMath::CurveMath(QObject *parent)
    : QObject(parent)
{
    const auto module = m_engine.importModule(":/scmixer/transfer-response.mjs");
    m_evaluate = module.property("evaluateTransfer");
    if (!m_evaluate.isCallable())
        qWarning() << "Module de courbes indisponible" << module.toString();
}

QVariant CurveMath::evaluate(const QString &kind, const QVariantList &args)
{
    const auto result = m_evaluate.call({kind, m_engine.toScriptValue(args)});
    if (result.isError()) {
        qWarning() << "Courbe indisponible" << kind << result.toString();
        return {};
    }
    return result.toVariant();
}
