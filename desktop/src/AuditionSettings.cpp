#include "Presets.h"
#include <algorithm>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QSettings>
#include <QStandardPaths>

namespace {
constexpr auto settingsKey = "VstAudition/paths";
constexpr auto overrideKey = "SCMIXER_VST_AUDITION";
} // namespace

QVariantMap Presets::auditionSettings() const
{
    const bool locked = qEnvironmentVariableIsSet(overrideKey);
    const auto path
        = locked ? qEnvironmentVariable(overrideKey) : QCoreApplication::applicationDirPath() + "/vst-audition.json";
    QVariantMap result{{"locked", locked}, {"path", path}};
    if (locked && !QDir::isAbsolutePath(path)) {
        result["error"] = tr("SCMIXER_VST_AUDITION doit indiquer un chemin absolu · %1").arg(path);
        return result;
    }
    QFile file(path);
    QJsonObject tools;
    if (file.open(QIODevice::ReadOnly)) {
        QJsonParseError error;
        const auto doc = QJsonDocument::fromJson(file.readAll(), &error);
        if (!doc.isObject()) {
            result["error"] = tr("Configuration invalide · %1 · %2")
                                  .arg(path, doc.isNull() ? error.errorString() : tr("Objet attendu"));
            return result;
        }
        tools = doc.object();
    } else if (locked || file.exists()) {
        result["error"] = tr("Configuration inaccessible · %1 · %2").arg(path, file.errorString());
        return result;
    }

    const auto edits = locked ? QVariantMap{} : QSettings().value(settingsKey).toMap();
    QVariantList fields;
    QStringList missing;
    auto field = [&](QString key, QString label, QString value, QString marker, bool optional = false) {
        const auto detected = value;
        value = edits.value(key, value).toString();
        const bool folder = !marker.isEmpty() && marker != "library";
        bool valid = QDir::isAbsolutePath(value);
        if (folder)
            valid = valid && QFileInfo(QDir(value).filePath(marker)).isFile();
        else if (marker == "library")
            valid = valid && QFileInfo(value).isFile();
        else
            valid = (valid || key != "python") && !QStandardPaths::findExecutable(value).isEmpty();
        if (!valid && !optional)
            missing << label;
        fields << QVariantMap{{"key", key},     {"label", label},       {"value", value},  {"detected", detected},
                              {"valid", valid}, {"optional", optional}, {"folder", folder}};
        return value;
    };
    tools["python"] = field("python", tr("Python"), tools["python"].toString(), {});
    tools["scmixer"] = field("scmixer", tr("Dépôt SCMixer"), tools["scmixer"].toString(),
                             "experiments/qt-faust/portable/audition.py");
    tools["faust"] = field("faust", tr("Faust"), tools["faust"].toString(), {});
    tools["include"] = field("include", tr("En-têtes Faust"), tools["include"].toString(), "faust/dsp/dsp.h");
    tools["lib"] = field("lib", tr("Bibliothèques Faust"), tools["lib"].toString(), "stdfaust.lib");
    tools["cxx"] = field("cxx", tr("Compilateur C++"), tools["cxx"].toString(), {});
    if (locked) {
        for (auto key : {"includes", "libraries"}) {
            const auto paths = tools[key].toArray();
            const bool valid = tools[key].isArray()
                && std::all_of(paths.begin(), paths.end(), [](const QJsonValue &v) { return !v.toString().isEmpty(); });
            if (!valid)
                missing << key;
            fields << QVariantMap{{"key", key},
                                  {"label", key},
                                  {"value", QVariant(paths.toVariantList()).toStringList().join(" · ")},
                                  {"valid", valid}};
        }
    } else {
        const auto headers = tools["includes"].toArray(), libs = tools["libraries"].toArray();
        const auto pa = field("pa", tr("En-têtes PortAudio"), headers.at(0).toString(), "portaudio.h");
        const auto sf = field("sf", tr("En-têtes libsndfile"), headers.at(1).toString(), "sndfile.h");
        tools["includes"] = pa == sf ? QJsonArray{pa} : QJsonArray{pa, sf};
        tools["libraries"] = QJsonArray{field("portaudio", tr("PortAudio"), libs.at(0).toString(), "library"),
                                        field("sndfile", tr("libsndfile"), libs.at(1).toString(), "library")};
    }
    tools["sclang"] = field("sclang", tr("SuperCollider"), tools["sclang"].toString(), {}, true);
    tools["fc"] = field("fc", tr("FaustCollision"), tools["fc"].toString(), "translator/faust/sc.lib", true);
    if (QStandardPaths::findExecutable("node").isEmpty())
        missing << tr("Node.js dans le PATH");
    result["fields"] = fields;
    result["tools"] = tools.toVariantMap();
    if (!missing.isEmpty())
        result["error"] = tr("À configurer · %1").arg(missing.join(", "));
    return result;
}

QString Presets::saveAuditionSettings(const QVariantMap &paths)
{
    if (qEnvironmentVariableIsSet(overrideKey))
        return tr("SCMIXER_VST_AUDITION impose la configuration.");
    QSettings settings;
    if (paths.isEmpty())
        settings.remove(settingsKey);
    else
        settings.setValue(settingsKey, paths);
    settings.sync();
    if (settings.status() != QSettings::NoError)
        return tr("Impossible d’enregistrer les chemins de préécoute.");
    emit auditionSettingsChanged();
    return {};
}
