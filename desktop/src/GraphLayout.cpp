#include "GraphLayout.h"

#include <QHash>
#include <QJSEngine>
#include <QSet>
#include <QtQml/qqml.h>
#include <algorithm>
#include <cmath>
#include <vector>

namespace {

constexpr double kNaN = std::numeric_limits<double>::quiet_NaN();
constexpr double kInf = std::numeric_limits<double>::infinity();

// Math.max / Math.min de JavaScript : NaN dès qu'un argument l'est.
double jsMax(std::initializer_list<double> values, const std::vector<double> &more = {})
{
    double result = -kInf;
    for (double v : values) {
        if (std::isnan(v))
            return kNaN;
        result = std::max(result, v);
    }
    for (double v : more) {
        if (std::isnan(v))
            return kNaN;
        result = std::max(result, v);
    }
    return result;
}
double jsMin(const std::vector<double> &values)
{
    double result = kInf;
    for (double v : values) {
        if (std::isnan(v))
            return kNaN;
        result = std::min(result, v);
    }
    return result;
}
// Math.round de JavaScript : les moitiés vont vers +∞.
double jsRound(double v)
{
    return std::floor(v + 0.5);
}
// Valeur numérique d'une mesure (une valeur indéfinie, NaN ou nulle compte pour 0, comme `measured || 0`).
double orZero(double v)
{
    return std::isnan(v) ? 0 : v;
}
// Clé de Map JavaScript pour un parent : undefined et null sont deux clés distinctes.
QString parentKey(const QVariantMap &object)
{
    const auto it = object.constFind(QStringLiteral("parent"));
    if (it == object.constEnd())
        return QStringLiteral("\x01undefined");
    if (it->isNull())
        return QStringLiteral("\x01null");
    return it->toString();
}
QString str(const QVariantMap &m, const char *key)
{
    return m.value(QLatin1String(key)).toString();
}
QStringList list(const QVariantMap &m, const char *key)
{
    return m.value(QLatin1String(key)).toStringList();
}
QVariantMap hints(const QVariantMap &node)
{
    return node.value(QStringLiteral("hints")).toMap();
}

struct Bus
{
    QVariantMap raw;
    QString id;
    QStringList writers, readers;
    double first = 0;
    bool hardwareOutput = false;
};
struct Tile
{
    QString id, parent, columnLabel;
    int node = -1;
    bool compact = false, readerCard = false, open = false;
    double x = 0, y = 0, w = 0, h = 0, columnLabelY = 0;
};
struct Frame
{
    QString id;
    int group = -1;
    double x = 0, y = 0, w = 0, h = 0, titleWidth = 0;
    double countX = kNaN, countY = kNaN;
    int depth = 0, count = 0;
    bool root = false, folded = false, summaryCard = false, organization = false;
    QString role;
};
struct Label
{
    int bus = -1;
    QString owner;
    bool hasOwner = false, branch = false, vertical = false;
    double x = 0, y = 0, width = 0;
};
struct Point
{
    double x, y;
};
struct Stroke
{
    QString bus, writer, role;
    bool branch = false;
    std::vector<Point> points;
    QString path;
};
struct Pin
{
    QString bus;
    double x, y;
};

class Projection
{
public:
    Projection(const QVariantMap &snapshot, int level, const QVariantMap &folded, const GraphLayoutMetrics &m,
               double cardGap)
        : m_folded(folded)
        , m(m)
        , m_cardGap(cardGap)
    {
        for (const QVariant &g : snapshot.value(QStringLiteral("groups")).toList()) {
            groups.push_back(g.toMap());
            groupIndex.insert(str(groups.back(), "id"), int(groups.size()) - 1);
        }
        for (const QVariant &n : snapshot.value(QStringLiteral("nodes")).toList()) {
            nodes.push_back(n.toMap());
            nodeIndex.insert(str(nodes.back(), "id"), int(nodes.size()) - 1);
        }
        for (const QVariant &b : snapshot.value(QStringLiteral("buses")).toList()) {
            Bus bus;
            bus.raw = b.toMap();
            bus.id = str(bus.raw, "id");
            bus.writers = list(bus.raw, "writers");
            bus.readers = list(bus.raw, "readers");
            bus.first = bus.raw.value(QStringLiteral("first")).toDouble();
            bus.hardwareOutput = bus.raw.value(QStringLiteral("hardwareOutput")).toBool();
            buses.push_back(bus);
        }
        for (const QVariant &e : snapshot.value(QStringLiteral("edges")).toList())
            edges.push_back(e.toMap());
        header = m.badge + m.padding;
        compact = level == 0;
        detailed = level == 2;
        w = detailed ? m.detailWidth : m.nodeWidth;
        h = detailed ? m.nodeHeight * 2 : m.nodeHeight;
    }

    QVariantMap run();
    int cardGaps = 0;
    double height = 0;

private:
    bool hasNode(const QString &id) const { return nodeIndex.contains(id); }
    bool hasGroup(const QString &id) const { return groupIndex.contains(id); }
    const QVariantMap &node(const QString &id) const { return nodes[nodeIndex.value(id)]; }
    const QVariantMap &group(const QString &id) const { return groups[groupIndex.value(id)]; }
    double measure(const GraphLayoutMetrics::Measure &f, const QVariantMap &v) const { return f ? f(v) : kNaN; }
    const std::vector<int> &members(int g);
    double nodeWidthFor(const QVariantMap &n) const;
    int layoutGroup(int g, double x, double y, int depth, bool isRoot);
    int frameOf(const QString &id) const { return frameById.value(id, -1); }
    int tileOf(const QString &id) const { return positions.value(id, -1); }
    bool leafGroup(const QVariantMap &g) const;
    void segment(int bus, std::vector<Point> points, const QString &writer, const QString &role, bool branch);
    void pin(int bus, double x, double y);
    double center(const Tile &t) const { return t.y + t.h / 2; }

    const QVariantMap &m_folded;
    const GraphLayoutMetrics &m;
    double m_cardGap;
    std::vector<QVariantMap> groups, nodes, edges;
    QHash<QString, int> groupIndex, nodeIndex;
    std::vector<Bus> buses;
    std::vector<Frame> frames;
    std::vector<Tile> tiles;
    std::vector<Label> labels;
    std::vector<Stroke> strokes;
    std::vector<Pin> pins;
    QHash<QString, int> positions, frameById;
    QHash<int, std::vector<int>> descendants;
    QHash<QString, std::vector<int>> locals; // groupe parent → bus locaux, dans l'ordre des bus
    QStringList localOrder; // ordre d'insertion des groupes de `locals`
    std::vector<int> shared;
    QSet<QString> terminal;
    // Colonnes partagées entre frères : clé d'alignement → décalage minimal (une table par fratrie).
    std::vector<QHash<QString, double>> offsetTables;
    QHash<QString, int> columns;
    double header = 0, w = 0, h = 0;
    bool compact = false, detailed = false;
};

const std::vector<int> &Projection::members(int g)
{
    if (descendants.contains(g))
        return descendants[g];
    descendants.insert(g, {});
    std::vector<int> result;
    for (const QString &id : list(groups[g], "children")) {
        if (hasNode(id))
            result.push_back(nodeIndex.value(id));
        if (hasGroup(id)) {
            const std::vector<int> &inner = members(groupIndex.value(id));
            result.insert(result.end(), inner.begin(), inner.end());
        }
    }
    descendants[g] = result;
    return descendants[g];
}

double Projection::nodeWidthFor(const QVariantMap &n) const
{
    const double measured = detailed ? measure(m.nodeDetailWidth, n) : measure(m.nodeTitleWidth, n);
    return jsMax({w, orZero(measured) + m.badge + m.padding * 3});
}

bool Projection::leafGroup(const QVariantMap &g) const
{
    const QStringList children = list(g, "children");
    return std::all_of(children.begin(), children.end(), [this](const QString &id) { return hasNode(id); });
}

void Projection::segment(int bus, std::vector<Point> points, const QString &writer, const QString &role, bool branch)
{
    std::vector<Point> distinct;
    for (Point p : points) {
        p = {jsRound(p.x), jsRound(p.y)};
        if (distinct.empty() || p.x != distinct.back().x || p.y != distinct.back().y)
            distinct.push_back(p);
    }
    if (distinct.size() < 2)
        return;
    QString path;
    for (size_t i = 0; i < distinct.size(); ++i) {
        if (i)
            path += QLatin1Char(' ');
        path += QLatin1Char(i ? 'L' : 'M') + QString::number(qint64(distinct[i].x)) + QLatin1Char(' ')
            + QString::number(qint64(distinct[i].y));
    }
    strokes.push_back({buses[bus].id, writer, role, branch, distinct, path});
}

void Projection::pin(int bus, double x, double y)
{
    x = jsRound(x);
    y = jsRound(y);
    for (const Pin &p : pins)
        if (p.bus == buses[bus].id && p.x == x && p.y == y)
            return;
    pins.push_back({buses[bus].id, x, y});
}

int Projection::layoutGroup(int g, double x, double y, int depth, bool isRoot)
{
    const QVariantMap &grp = groups[g];
    const QString gid = str(grp, "id");
    const QStringList children = list(grp, "children");
    const std::vector<int> all = members(g);
    const bool leaf = !children.isEmpty() && leafGroup(grp);
    const bool receiver = terminal.contains(gid);
    const auto foldedIt = m_folded.constFind(gid);
    const bool isFolded = foldedIt != m_folded.constEnd() && foldedIt->isValid() && !foldedIt->isNull()
        ? foldedIt->toBool()
        : (compact && leaf && !receiver);
    const bool summaryCard = compact && isFolded;
    const bool organization = compact && !isFolded && !children.isEmpty()
        && std::all_of(children.begin(), children.end(), [this](const QString &id) { return hasGroup(id); });
    std::vector<int> local = locals.value(gid);
    std::stable_sort(local.begin(), local.end(), [this](int a, int b) {
        return buses[b].readers.size() + buses[b].writers.size() < buses[a].readers.size() + buses[a].writers.size();
    });
    const double title = measure(m.groupTextWidth, grp) + m.badge * 2 + m.padding * 3;
    Frame frame;
    frame.id = gid;
    frame.group = g;
    frame.x = x;
    frame.y = y;
    frame.depth = depth;
    frame.root = isRoot;
    frame.folded = isFolded;
    frame.count = int(all.size());
    frame.titleWidth = title;
    frame.summaryCard = summaryCard;
    frame.organization = organization;
    const QString kind = all.empty() ? QString() : hints(nodes[all.front()]).value(QStringLiteral("kind")).toString();
    frame.role = kind.isEmpty() ? QStringLiteral("group") : kind;
    const int fi = int(frames.size());
    frameById.insert(gid, fi);
    frames.push_back(frame);

    double right = x + (isRoot ? m.padding : title) + m.padding;
    double cursor = y + (isRoot ? m.padding : header);
    const double start = x + m.padding;
    // Un ancêtre replié porte les étiquettes visibles de tous ses enfants masqués.
    std::vector<int> visibleLocal;
    if (isFolded) {
        QSet<QString> hidden;
        for (int n : all)
            hidden.insert(str(nodes[n], "id"));
        for (int b = 0; b < int(buses.size()); ++b) {
            if (std::find(shared.begin(), shared.end(), b) != shared.end())
                continue;
            const Bus &bus = buses[b];
            const bool touches = std::any_of(bus.writers.begin(), bus.writers.end(),
                                             [&](const QString &id) { return hidden.contains(id); })
                || std::any_of(bus.readers.begin(), bus.readers.end(),
                               [&](const QString &id) { return hidden.contains(id); });
            if (touches)
                visibleLocal.push_back(b);
        }
    } else {
        visibleLocal = local;
    }
    double labelX = start + (summaryCard ? measure(m.groupIdWidth, grp) + m.padding : 0);
    for (int b : visibleLocal) {
        const double width = measure(m.busTextWidth, buses[b].raw) + m.badge + m.padding;
        Label label;
        label.bus = b;
        label.owner = gid;
        label.hasOwner = true;
        label.x = labelX;
        label.y = cursor;
        label.width = width;
        labels.push_back(label);
        labelX += width;
    }
    if (!visibleLocal.empty() || summaryCard) {
        right = jsMax({right, labelX + m.padding});
        cursor += header;
    }
    if (isFolded) {
        const double firstBadge = start;
        for (size_t i = 0; i < all.size(); ++i) {
            Tile tile;
            tile.id = str(nodes[all[i]], "id");
            tile.node = all[i];
            tile.compact = true;
            tile.parent = gid;
            tile.x = firstBadge + double(i) * (m.badge + m.padding / 2);
            tile.y = cursor + (header - m.badge) / 2;
            tile.w = m.badge;
            tile.h = m.badge;
            positions.insert(tile.id, int(tiles.size()));
            tiles.push_back(tile);
        }
        frames[fi].countX = firstBadge + double(all.size()) * (m.badge + m.padding / 2) + m.padding / 2;
        frames[fi].countY = cursor;
        right = jsMax(
            {right, frames[fi].countX + (m.countTextWidth ? m.countTextWidth(int(all.size())) : kNaN) + m.padding});
        cursor += header;
    } else {
        std::vector<int> run;
        const auto placeRow = [&]() {
            if (run.empty())
                return;
            QSet<QString> row;
            for (int n : run)
                row.insert(str(nodes[n], "id"));
            const auto inRow = [&](const QStringList &ids) {
                return std::any_of(ids.begin(), ids.end(), [&](const QString &id) { return row.contains(id); });
            };
            std::vector<int> secondary;
            if (!receiver)
                for (int b : local)
                    if (b != local.front() && inRow(buses[b].writers) && inRow(buses[b].readers))
                        secondary.push_back(b);
            int column = 0;
            double nextX = start;
            const QHash<QString, double> *offsets = columns.contains(gid) ? &offsetTables[columns.value(gid)] : nullptr;
            const bool hasLabels = std::any_of(run.begin(), run.end(), [&](int n) {
                const QVariantMap hint = hints(nodes[n]);
                return offsets && offsets->contains(hint.value(QStringLiteral("alignKey")).toString())
                    && !hint.value(QStringLiteral("alignLabel")).toString().isEmpty();
            });
            if (hasLabels)
                cursor += header;
            for (int n : run) {
                const QVariantMap &nd = nodes[n];
                const QString id = str(nd, "id");
                const QVariantMap hint = hints(nd);
                int index = -1;
                for (size_t i = 0; i < secondary.size(); ++i) {
                    const bool writes = buses[secondary[i]].writers.contains(id);
                    const bool mainWriter = !local.empty() && buses[local.front()].writers.contains(id);
                    if (writes && !mainWriter) {
                        index = int(i);
                        break;
                    }
                }
                const int lane = index + 1;
                const bool vertical = receiver;
                const QString alignKey = hint.value(QStringLiteral("alignKey")).toString();
                const bool isAligned = offsets && !alignKey.isEmpty() && offsets->contains(alignKey);
                const double aligned = isAligned ? offsets->value(alignKey) : 0;
                if (isAligned)
                    nextX = jsMax({nextX, start + aligned});
                const double tileWidth
                    = jsMax({nodeWidthFor(nd),
                             compact && vertical
                                 ? jsMax({m.detailWidth, measure(m.nodePortsWidth, nd) + m.badge + m.padding * 2})
                                 : 0});
                Tile tile;
                tile.id = id;
                tile.node = n;
                tile.open = true;
                tile.parent = gid;
                tile.readerCard = compact && vertical;
                tile.columnLabel = isAligned ? hint.value(QStringLiteral("alignLabel")).toString() : QString();
                tile.columnLabelY = cursor - header;
                tile.x = vertical ? start : nextX;
                tile.y = cursor + lane * (h + m.rowGap + header) - (lane ? header : 0)
                    + (vertical ? column * (h + m.rowGap + header) : 0);
                tile.w = tileWidth;
                tile.h = compact && vertical ? h + m.padding : h;
                positions.insert(id, int(tiles.size()));
                tiles.push_back(tile);
                right = jsMax({right, tile.x + tile.w + m.padding});
                nextX += tile.w + m.padding;
                column++;
            }
            for (size_t index = 0; index < secondary.size(); ++index) {
                const int b = secondary[index];
                int first = -1;
                for (const QString &id : buses[b].writers) {
                    const int t = tileOf(id);
                    if (t >= 0 && row.contains(tiles[t].id)) {
                        first = t;
                        break;
                    }
                }
                for (Label &label : labels) {
                    if (!label.hasOwner || label.owner != gid || label.bus != b)
                        continue;
                    label.x = tiles[first].x;
                    label.y = cursor + double(index + 1) * (h + m.rowGap + header) + h - header;
                    label.branch = true;
                    right = jsMax({right, tiles[first].x + label.width + m.padding});
                    break;
                }
            }
            cursor += h + double(secondary.size()) * (h + m.rowGap + header) + m.rowGap;
            if (receiver)
                cursor += double(run.size() - 1) * (h + m.rowGap + header) + header;
            run.clear();
        };
        for (const QString &id : children) {
            if (hasNode(id)) {
                run.push_back(nodeIndex.value(id));
                continue;
            }
            if (!hasGroup(id))
                continue;
            placeRow();
            const int child = layoutGroup(groupIndex.value(id), start, cursor, depth + 1, false);
            right = jsMax({right, frames[child].x + frames[child].w + m.padding});
            cursor = frames[child].y + frames[child].h + (compact ? m.rowGap + m.padding : m.rowGap);
            if (frames[child].summaryCard && id != children.last()) {
                ++cardGaps;
                cursor += m_cardGap;
            }
        }
        placeRow();
        if (children.isEmpty())
            cursor += header;
    }
    frames[fi].w = right - x;
    frames[fi].h = cursor - y + (isFolded ? 0 : m.padding - (children.isEmpty() ? 0 : m.rowGap));
    return fi;
}

QVariantMap Projection::run()
{
    for (int b = 0; b < int(buses.size()); ++b) {
        const Bus &bus = buses[b];
        QStringList parents;
        for (const QString &id : bus.writers + bus.readers) {
            if (!hasNode(id))
                continue;
            const QString parent = str(node(id), "parent");
            if (!parent.isEmpty() && !parents.contains(parent))
                parents << parent;
        }
        // Plusieurs traitements en place qui réécrivent l'un après l'autre forment un seul rail horizontal.
        const auto additive = std::count_if(bus.writers.begin(), bus.writers.end(),
                                            [&](const QString &id) { return !bus.readers.contains(id); });
        if (parents.size() != 1 || additive > 1) {
            shared.push_back(b);
            continue;
        }
        if (!locals.contains(parents.front()))
            localOrder << parents.front();
        locals[parents.front()].push_back(b);
    }
    for (const QVariantMap &grp : groups) {
        const QStringList children = list(grp, "children");
        const QSet<QString> ids(children.begin(), children.end());
        const auto touches = [&](const QStringList &list) {
            return std::any_of(list.begin(), list.end(), [&](const QString &id) { return ids.contains(id); });
        };
        bool incoming = false, outgoing = false;
        for (int b : shared) {
            incoming = incoming || touches(buses[b].readers);
            outgoing = outgoing || touches(buses[b].writers);
        }
        if (incoming && !outgoing && leafGroup(grp))
            terminal.insert(str(grp, "id"));
    }
    // Les chaînes sœurs peuvent omettre des étages. Les clés de colonne partagées imposent des décalages
    // minimaux ; l'ordre d'exécution l'emporte quand les clés se répètent ou se contredisent.
    if (!compact) {
        QStringList peerOrder;
        QHash<QString, std::vector<int>> peers;
        for (int g = 0; g < int(groups.size()); ++g) {
            if (terminal.contains(str(groups[g], "id")) || !leafGroup(groups[g]))
                continue;
            const QString key = parentKey(groups[g]);
            if (!peers.contains(key))
                peerOrder << key;
            peers[key].push_back(g);
        }
        for (const QString &key : peerOrder) {
            const std::vector<int> &siblings = peers[key];
            QHash<QString, double> offsets;
            struct Constraint
            {
                QString from, to;
                double distance;
            };
            std::vector<Constraint> constraints;
            for (int g : siblings) {
                QString previous;
                double distance = 0;
                for (const QString &id : list(groups[g], "children")) {
                    const QVariantMap &nd = node(id);
                    const QString alignKey = hints(nd).value(QStringLiteral("alignKey")).toString();
                    if (!alignKey.isEmpty()) {
                        offsets.insert(alignKey,
                                       jsMax({orZero(offsets.value(alignKey, 0)), previous.isEmpty() ? distance : 0}));
                        if (!previous.isEmpty())
                            constraints.push_back({previous, alignKey, distance});
                        previous = alignKey;
                        distance = 0;
                    }
                    distance += nodeWidthFor(nd) + m.padding;
                }
            }
            bool changed = false;
            for (int pass = 0; pass < offsets.size(); pass++) {
                changed = false;
                for (const Constraint &edge : constraints) {
                    const double min = offsets.value(edge.from) + edge.distance;
                    if (min <= offsets.value(edge.to))
                        continue;
                    offsets.insert(edge.to, min);
                    changed = true;
                }
                if (!changed)
                    break;
            }
            if (!changed) {
                offsetTables.push_back(offsets);
                for (int g : siblings)
                    columns.insert(str(groups[g], "id"), int(offsetTables.size()) - 1);
            }
        }
    }
    double bottom = 0;
    for (int g = 0; g < int(groups.size()); ++g) {
        const auto parentIt = groups[g].constFind(QStringLiteral("parent"));
        if (parentIt != groups[g].constEnd() && !parentIt->isNull() && hasGroup(parentIt->toString()))
            continue;
        const int root = layoutGroup(g, m.padding, bottom + m.padding, 0, true);
        bottom = frames[root].y + frames[root].h;
    }
    const auto parentFrame = [this](const Frame &f) {
        return frameOf(str(groups[f.group], "parent"));
    };
    std::vector<int> cards;
    std::vector<double> cardWidths;
    for (int f = 0; f < int(frames.size()); ++f)
        if (frames[f].summaryCard && !terminal.contains(frames[f].id)) {
            cards.push_back(f);
            cardWidths.push_back(frames[f].w);
        }
    const double cardWidth = jsMax({0}, cardWidths);
    for (int f : cards) {
        frames[f].w = cardWidth;
        int child = f;
        for (int ancestor = parentFrame(frames[f]); ancestor >= 0; ancestor = parentFrame(frames[ancestor])) {
            frames[ancestor].w
                = jsMax({frames[ancestor].w, frames[child].x + frames[child].w + m.padding - frames[ancestor].x});
            child = ancestor;
        }
    }
    std::vector<double> producers;
    for (const Frame &f : frames)
        if (!f.root && !terminal.contains(f.id))
            producers.push_back(f.x + f.w);
    for (const Tile &t : tiles)
        if (!terminal.contains(t.parent))
            producers.push_back(t.x + t.w);
    const double producersRight = jsMax({m.padding}, producers);
    const double overviewGap = jsMax({m.railGap, (m.viewportWidth - producersRight - m.detailWidth) / 4});
    const double sharedStart = producersRight + (compact ? overviewGap : m.railGap / 2);
    std::vector<double> rangeWidths;
    for (int b : shared)
        rangeWidths.push_back(measure(m.rangeTextWidth, buses[b].raw) + m.badge + m.padding);
    const double labelSpacing = jsMax({m.railGap}, rangeWidths);
    const double readerStart
        = sharedStart + jsMax({0, double(shared.size()) - 1}) * labelSpacing + (compact ? overviewGap : m.railGap / 2);
    if (!shared.empty()) {
        double terminalBottom = 0;
        QSet<int> relocatedAncestors;
        for (int f = 0; f < int(frames.size()); ++f) {
            if (!terminal.contains(frames[f].id))
                continue;
            const double delta = readerStart - frames[f].x;
            std::vector<double> sendCenters;
            for (int b : shared) {
                const bool input
                    = std::any_of(buses[b].readers.begin(), buses[b].readers.end(), [&](const QString &id) {
                          const int t = tileOf(id);
                          return t >= 0 && tiles[t].parent == frames[f].id;
                      });
                if (!input)
                    continue;
                for (const QString &id : buses[b].writers) {
                    const int t = tileOf(id);
                    if (t >= 0)
                        sendCenters.push_back(tiles[t].y + tiles[t].h / 2);
                }
            }
            const double sendY = jsMax({0}, sendCenters);
            const int frameParent = parentFrame(frames[f]);
            const double parentY = frameParent >= 0 ? orZero(frames[frameParent].y) : 0;
            const double newY = jsMax({terminalBottom + m.rowGap, parentY + header, sendY - header - h / 2});
            const double dy = newY - frames[f].y;
            frames[f].y = newY;
            frames[f].x = readerStart;
            if (!std::isnan(frames[f].countX))
                frames[f].countX += delta;
            if (!std::isnan(frames[f].countY))
                frames[f].countY += dy;
            for (Tile &t : tiles)
                if (t.parent == frames[f].id) {
                    t.x += delta;
                    t.y += dy;
                }
            for (Label &l : labels)
                if (l.hasOwner && l.owner == frames[f].id) {
                    l.x += delta;
                    l.y += dy;
                }
            terminalBottom = frames[f].y + frames[f].h;
            int child = f;
            for (int ancestor = frameParent; ancestor >= 0; ancestor = parentFrame(frames[ancestor])) {
                relocatedAncestors.insert(ancestor);
                frames[ancestor].w
                    = jsMax({frames[ancestor].w, frames[child].x + frames[child].w + m.padding - frames[ancestor].x});
                child = ancestor;
            }
        }
        for (int f = int(frames.size()) - 1; f >= 0; --f) {
            if (!relocatedAncestors.contains(f))
                continue;
            std::vector<double> childBottom;
            for (const QString &id : list(groups[frames[f].group], "children")) {
                const int cf = frameOf(id), ct = tileOf(id);
                childBottom.push_back(cf >= 0       ? frames[cf].y + frames[cf].h
                                          : ct >= 0 ? tiles[ct].y + tiles[ct].h
                                                    : frames[f].y + header);
            }
            frames[f].h = jsMax({frames[f].y + header}, childBottom) + m.padding - frames[f].y;
        }
        std::vector<double> bottoms;
        for (const Frame &f : frames)
            bottoms.push_back(f.y + f.h);
        bottom = jsMax({0}, bottoms);
    }
    // Seules les paires producteur/consommateur de l'instantané sont tracées : deux nœuds voisins peuvent
    // ne pas communiquer.
    for (const QString &owner : localOrder) {
        for (int b : locals.value(owner)) {
            const bool branch
                = std::any_of(labels.begin(), labels.end(), [&](const Label &l) { return l.bus == b && l.branch; });
            bool hasEdge = false;
            for (const QVariantMap &e : edges) {
                if (str(e, "bus") != buses[b].id)
                    continue;
                hasEdge = true;
                const int ai = tileOf(str(e, "from")), ci = tileOf(str(e, "to"));
                if (ai < 0 || ci < 0)
                    continue;
                const Tile &a = tiles[ai], &c = tiles[ci];
                if (a.parent == c.parent && a.compact && c.compact)
                    continue;
                const bool feedback = e.value(QStringLiteral("feedback")).toBool();
                const double x1 = a.x + a.w, x2 = c.x, y1 = center(a), y2 = center(c);
                const QString role = feedback ? QStringLiteral("feedback") : QStringLiteral("local");
                if (terminal.contains(a.parent) && a.parent == c.parent && !a.compact) {
                    // Les sorties s'exécutent verticalement : contourner par l'extérieur de la carte la plus large.
                    const Frame &frame = frames[frameOf(a.parent)];
                    const double outerX = frame.x + frame.w - m.padding / 2;
                    segment(b, {{x1, y1}, {outerX, y1}, {outerX, y2}, {c.x + c.w, y2}}, a.id, role, branch);
                } else if (feedback || x2 < x1
                           || (y1 == y2 && std::any_of(tiles.begin(), tiles.end(), [&](const Tile &t) {
                                   return t.x >= x1 && t.x < x2 && t.y < y1 && t.y + t.h > y1;
                               }))) {
                    const double below = jsMax({a.y + a.h, c.y + c.h}) + m.rowGap / 2;
                    segment(b,
                            {{x1, y1},
                             {x1 + m.padding / 2, y1},
                             {x1 + m.padding / 2, below},
                             {x2 - m.padding / 2, below},
                             {x2 - m.padding / 2, y2},
                             {x2, y2}},
                            a.id, role, branch);
                } else {
                    const double bend = y2 < y1 ? x2 - m.padding / 2 : x1 + m.padding / 2;
                    segment(b, {{x1, y1}, {bend, y1}, {bend, y2}, {x2, y2}}, a.id,
                            branch && y2 < y1 ? QStringLiteral("return") : QStringLiteral("local"), branch);
                }
            }
            if (hasEdge)
                continue;
            QStringList ids;
            for (const QString &id : buses[b].readers + buses[b].writers)
                if (!ids.contains(id))
                    ids << id;
            for (const QString &id : ids) {
                const int ti = tileOf(id);
                if (ti < 0 || tiles[ti].compact)
                    continue;
                const Tile &t = tiles[ti];
                const bool writer = buses[b].writers.contains(id);
                const double px = writer ? t.x + t.w : t.x;
                const double length = t.readerCard && buses[b].hardwareOutput ? m.padding : m.padding / 2;
                segment(b, {{px, center(t)}, {px + (writer ? length : -length), center(t)}}, writer ? id : QString(),
                        QStringLiteral("port"), false);
            }
        }
    }
    // Un tronc plus à droite s'arrête plus haut que son voisin de gauche : son retour ne coupe aucun tronc.
    const auto readerY = [&](int b) {
        std::vector<double> centers;
        for (const QString &id : buses[b].readers) {
            const int t = tileOf(id);
            if (t >= 0)
                centers.push_back(center(tiles[t]));
        }
        centers.push_back(kInf);
        return jsMin(centers);
    };
    std::vector<int> ordered = shared;
    std::stable_sort(ordered.begin(), ordered.end(), [&](int a, int b) {
        double d = readerY(b) - readerY(a);
        if (std::isnan(d) || d == 0)
            d = buses[a].first - buses[b].first;
        return d < 0;
    });
    double previousEnd = 0;
    const double detourBase = bottom + double(ordered.size()) * labelSpacing + m.rowGap;
    for (int index = int(ordered.size()) - 1; index >= 0; index--) {
        const int b = ordered[index];
        const double railX = sharedStart + index * labelSpacing;
        const double top = m.padding + header;
        std::vector<double> sends;
        for (const QString &id : buses[b].writers) {
            const int ti = tileOf(id);
            if (ti < 0)
                continue;
            const Tile &t = tiles[ti];
            const Frame &frame = frames[frameOf(t.parent)];
            const double x = t.compact ? frame.x + frame.w : t.x + t.w;
            const double y = frame.summaryCard ? frame.y + frame.h / 2 : center(t);
            const bool blocked = std::any_of(tiles.begin(), tiles.end(), [&](const Tile &other) {
                return other.id != t.id && other.x > x && other.x < railX && other.y <= y && other.y + other.h >= y;
            });
            const double sendY = blocked ? t.y + t.h + m.rowGap / 2 : y;
            segment(b, {{x, y}, {x + m.padding / 2, y}, {x + m.padding / 2, sendY}, {railX, sendY}}, t.id,
                    QStringLiteral("send"), false);
            pin(b, railX, sendY);
            sends.push_back(sendY);
        }
        const double firstReader = readerY(b);
        sends.push_back(previousEnd + m.rowGap);
        sends.push_back(std::isfinite(firstReader) ? firstReader : 0);
        const double shelf = jsMax({top + m.rowGap}, sends);
        segment(b, {{railX, top}, {railX, shelf}}, QString(), QStringLiteral("trunk"), false);
        Label label;
        label.bus = b;
        label.x = railX - labelSpacing / 2;
        label.y = m.padding;
        label.width = labelSpacing;
        label.vertical = true;
        labels.push_back(label);
        const double gate = readerStart - m.padding + (index + 1) * m.padding / (double(ordered.size()) + 1);
        for (const QString &id : buses[b].readers) {
            const int ti = tileOf(id);
            if (ti < 0)
                continue;
            const Tile &t = tiles[ti];
            const double y = center(t);
            const double x = t.compact ? frames[frameOf(t.parent)].x : t.x;
            if (x > railX) {
                segment(b, {{railX, shelf}, {gate, shelf}, {gate, y}, {x, y}}, QString(), QStringLiteral("reader"),
                        false);
            } else {
                const double detour = jsMax({detourBase, shelf}) + labelSpacing * (index + 1);
                segment(b,
                        {{railX, shelf},
                         {gate, shelf},
                         {gate, detour},
                         {x - m.padding / 2, detour},
                         {x - m.padding / 2, y},
                         {x, y}},
                        QString(), QStringLiteral("reader"), false);
                bottom = jsMax({bottom, detour + m.padding});
            }
            pin(b, railX, shelf);
        }
        previousEnd = shelf;
    }
    std::vector<double> rights, lows;
    for (const Frame &f : frames)
        rights.push_back(f.x + f.w);
    for (const Label &l : labels) {
        rights.push_back(l.x + l.width);
        lows.push_back(l.y + header);
    }
    const double width = jsMax({m.padding}, rights) + m.padding;
    height = jsMax({bottom, previousEnd}, lows) + m.padding;

    QVariantList frameList, tileList, strokeList, labelList, pinList;
    for (const Frame &f : frames) {
        QVariantMap v{{QStringLiteral("id"), f.id},
                      {QStringLiteral("group"), groups[f.group]},
                      {QStringLiteral("x"), f.x},
                      {QStringLiteral("y"), f.y},
                      {QStringLiteral("w"), f.w},
                      {QStringLiteral("h"), f.h},
                      {QStringLiteral("depth"), f.depth},
                      {QStringLiteral("root"), f.root},
                      {QStringLiteral("folded"), f.folded},
                      {QStringLiteral("count"), f.count},
                      {QStringLiteral("titleWidth"), f.titleWidth},
                      {QStringLiteral("summaryCard"), f.summaryCard},
                      {QStringLiteral("organization"), f.organization},
                      {QStringLiteral("role"), f.role}};
        if (!std::isnan(f.countX))
            v.insert(QStringLiteral("countX"), f.countX);
        if (!std::isnan(f.countY))
            v.insert(QStringLiteral("countY"), f.countY);
        frameList << v;
    }
    for (const Tile &t : tiles) {
        QVariantMap v{{QStringLiteral("id"), t.id},
                      {QStringLiteral("node"), nodes[t.node]},
                      {QStringLiteral("compact"), t.compact},
                      {QStringLiteral("parent"), t.parent},
                      {QStringLiteral("x"), t.x},
                      {QStringLiteral("y"), t.y},
                      {QStringLiteral("w"), t.w},
                      {QStringLiteral("h"), t.h}};
        if (t.open) {
            v.insert(QStringLiteral("readerCard"), t.readerCard);
            v.insert(QStringLiteral("columnLabel"), t.columnLabel);
            v.insert(QStringLiteral("columnLabelY"), t.columnLabelY);
        }
        tileList << v;
    }
    for (const Stroke &s : strokes) {
        QVariantList points;
        for (const Point &p : s.points)
            points << QVariant(QVariantList{p.x, p.y});
        strokeList << QVariantMap{{QStringLiteral("bus"), s.bus},     {QStringLiteral("writer"), s.writer},
                                  {QStringLiteral("role"), s.role},   {QStringLiteral("branch"), s.branch},
                                  {QStringLiteral("points"), points}, {QStringLiteral("path"), s.path}};
    }
    for (const Label &l : labels) {
        QVariantMap v{{QStringLiteral("bus"), buses[l.bus].raw},
                      {QStringLiteral("x"), l.x},
                      {QStringLiteral("y"), l.y},
                      {QStringLiteral("width"), l.width}};
        if (l.hasOwner)
            v.insert(QStringLiteral("owner"), l.owner);
        if (l.branch)
            v.insert(QStringLiteral("branch"), true);
        if (l.vertical)
            v.insert(QStringLiteral("vertical"), true);
        labelList << v;
    }
    for (const Pin &p : pins)
        pinList << QVariantMap{{QStringLiteral("bus"), p.bus}, {QStringLiteral("x"), p.x}, {QStringLiteral("y"), p.y}};
    return {{QStringLiteral("frames"), frameList},   {QStringLiteral("tiles"), tileList},
            {QStringLiteral("strokes"), strokeList}, {QStringLiteral("labels"), labelList},
            {QStringLiteral("pins"), pinList},       {QStringLiteral("width"), width},
            {QStringLiteral("height"), height}};
}

} // namespace

QStringList GraphLayout::contractIssues(const QVariantMap &snapshot)
{
    enum Kind { Text, Number, Boolean, List, TextOrNull };
    const auto accepts = [](const QVariant &v, Kind kind) {
        switch (kind) {
        case Text:
            return v.typeId() == QMetaType::QString;
        case TextOrNull:
            return v.typeId() == QMetaType::QString || v.isNull();
        case Number:
            return v.typeId() == QMetaType::Double || v.typeId() == QMetaType::Int || v.typeId() == QMetaType::LongLong;
        case Boolean:
            return v.typeId() == QMetaType::Bool;
        case List:
            return v.typeId() == QMetaType::QVariantList || v.typeId() == QMetaType::QStringList;
        }
        return false;
    };
    // Champs requis par le contrat et lus par la disposition ou par la carte (SignalRoutingMap.qml).
    const QList<QPair<const char *, QList<QPair<const char *, Kind>>>> required{
        {"groups", {{"id", Text}, {"parent", TextOrNull}, {"children", List}, {"nodeId", Number}}},
        {"nodes",
         {{"id", Text}, {"parent", Text}, {"nodeId", Number}, {"synthDef", Text}, {"reads", List}, {"writes", List}}},
        {"buses",
         {{"id", Text},
          {"first", Number},
          {"width", Number},
          {"hardwareOutput", Boolean},
          {"writers", List},
          {"readers", List}}},
        {"edges", {{"from", Text}, {"to", Text}, {"bus", Text}, {"feedback", Boolean}}},
    };
    QStringList issues;
    for (const auto &[collection, fields] : required) {
        const QVariant items = snapshot.value(QLatin1String(collection));
        if (!accepts(items, List)) {
            issues << QLatin1String(collection);
            continue;
        }
        const QVariantList list = items.toList();
        for (int i = 0; i < list.size(); ++i) {
            const QVariantMap item = list[i].toMap();
            for (const auto &[field, kind] : fields)
                if (!item.contains(QLatin1String(field)) || !accepts(item.value(QLatin1String(field)), kind))
                    issues
                        << QStringLiteral("%1[%2].%3").arg(QLatin1String(collection)).arg(i).arg(QLatin1String(field));
        }
    }
    return issues;
}

QVariantMap GraphLayout::project(const QVariantMap &snapshot, int level, const QVariantMap &folded,
                                 const GraphLayoutMetrics &metrics)
{
    Projection first(snapshot, level, folded, metrics, 0);
    QVariantMap scene = first.run();
    // Surplus de hauteur réparti entre les cartes de source de la vue d'ensemble.
    if (first.cardGaps && metrics.viewportHeight > first.height) {
        const double extra = std::floor((metrics.viewportHeight - first.height) / first.cardGaps);
        if (extra > 0)
            return Projection(snapshot, level, folded, metrics, extra).run();
    }
    return scene;
}

SignalGraphLayout::SignalGraphLayout(QJSEngine *engine, QObject *parent)
    : QObject(parent)
    , m_engine(engine)
{ }

void registerGraphLayoutType()
{
    qmlRegisterSingletonType<SignalGraphLayout>(
        "SCMixer.Graph", 1, 0, "GraphLayout",
        [](QQmlEngine *, QJSEngine *engine) -> QObject * { return new SignalGraphLayout(engine); });
}

QVariantMap SignalGraphLayout::project(const QVariant &snapshot, int level, const QVariant &folded,
                                       const QJSValue &metrics) const
{
    QJSEngine *engine = m_engine;
    const auto number = [&](const char *name) {
        const QJSValue v = metrics.property(QLatin1String(name));
        return v.isUndefined() || v.isNull() ? kNaN : v.toNumber();
    };
    const auto callback = [&](const char *name) -> GraphLayoutMetrics::Measure {
        const QJSValue f = metrics.property(QLatin1String(name));
        if (!f.isCallable() || !engine)
            return {};
        return [f, engine](const QVariantMap &arg) {
            return QJSValue(f).call({engine->toScriptValue(arg)}).toNumber();
        };
    };
    GraphLayoutMetrics m;
    m.padding = number("padding");
    m.rowGap = number("rowGap");
    m.railGap = number("railGap");
    m.badge = number("badge");
    m.nodeWidth = number("nodeWidth");
    m.nodeHeight = number("nodeHeight");
    m.detailWidth = number("detailWidth");
    m.viewportWidth = number("viewportWidth");
    m.viewportHeight = number("viewportHeight");
    m.groupIdWidth = callback("groupIdWidth");
    m.nodePortsWidth = callback("nodePortsWidth");
    m.nodeTitleWidth = callback("nodeTitleWidth");
    m.nodeDetailWidth = callback("nodeDetailWidth");
    m.groupTextWidth = callback("groupTextWidth");
    m.busTextWidth = callback("busTextWidth");
    m.rangeTextWidth = callback("rangeTextWidth");
    const QJSValue count = metrics.property(QStringLiteral("countTextWidth"));
    if (count.isCallable())
        m.countTextWidth = [count](int n) {
            return QJSValue(count).call({n}).toNumber();
        };
    const QVariantMap data = snapshot.toMap();
    // Un champ renommé dans l'API se signale au journal au lieu de vider la carte sans bruit.
    if (data.value(QStringLiteral("status")).toString() == QLatin1String("running")) {
        const QStringList issues = GraphLayout::contractIssues(data);
        if (!issues.isEmpty())
            qWarning("Topologie du signal non conforme au contrat : %s",
                     qPrintable(issues.mid(0, 5).join(QStringLiteral(", "))));
    }
    return GraphLayout::project(data, level, folded.toMap(), m);
}
