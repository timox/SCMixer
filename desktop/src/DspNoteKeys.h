#pragma once

#include <QObject>

// Espaces de noms du fichier dsp-notes.ini, conservés pour relire les notes des versions précédentes.
class DspNoteKeys : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;
    Q_INVOKABLE QString scope(const QString &kind, const QString &stage) const {
        if (kind == "source") return "/api/sources/processing/" + stage;
        if (kind == "output") return "/api/outputs/" + stage;
        if (kind == "insert") return "/api/sources/" + stage;
        if (kind == "synthdef") return "/synthdefs/" + stage;
        return {};
    }
};
