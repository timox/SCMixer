#include "ObjectTreeModel.h"

void ObjectTreeModel::append(Node &parent, const QVariantList &nodes)
{
    for (const auto &value : nodes) {
        auto child = std::make_unique<Node>();
        child->parent = &parent;
        child->row = int(parent.children.size());
        child->data = value.toMap();
        const auto children = child->data.take(QStringLiteral("children")).toList();
        append(*child, children);
        parent.children.push_back(std::move(child));
    }
}

bool ObjectTreeModel::sameShape(const Node &parent, const QVariantList &nodes)
{
    if (parent.children.size() != size_t(nodes.size()))
        return false;
    for (qsizetype i = 0; i < nodes.size(); ++i) {
        const auto data = nodes[i].toMap();
        const auto &child = *parent.children[size_t(i)];
        if (child.data.value(QStringLiteral("key")) != data.value(QStringLiteral("key"))
            || !sameShape(child, data.value(QStringLiteral("children")).toList()))
            return false;
    }
    return true;
}

void ObjectTreeModel::update(Node &parent, const QVariantList &nodes)
{
    for (qsizetype i = 0; i < nodes.size(); ++i) {
        auto data = nodes[i].toMap();
        auto &child = *parent.children[size_t(i)];
        const auto children = data.take(QStringLiteral("children")).toList();
        if (child.data != data) {
            child.data = std::move(data);
            const auto idx = createIndex(child.row, 0, &child);
            emit dataChanged(idx, idx);
        }
        update(child, children);
    }
}

void ObjectTreeModel::setNodes(const QVariantList &nodes)
{
    if (m_nodes == nodes)
        return;
    m_nodes = nodes;
    if (sameShape(m_root, nodes)) {
        update(m_root, nodes);
    } else {
        beginResetModel();
        m_root.children.clear();
        append(m_root, nodes);
        endResetModel();
    }
    emit nodesChanged();
}

ObjectTreeModel::Node *ObjectTreeModel::node(const QModelIndex &index) const
{
    return index.isValid() ? static_cast<Node *>(index.internalPointer()) : const_cast<Node *>(&m_root);
}

QModelIndex ObjectTreeModel::index(int row, int column, const QModelIndex &parent) const
{
    if (column != 0 || row < 0 || row >= rowCount(parent))
        return {};
    return createIndex(row, column, node(parent)->children[size_t(row)].get());
}

QModelIndex ObjectTreeModel::parent(const QModelIndex &child) const
{
    if (!child.isValid())
        return {};
    const auto *parent = node(child)->parent;
    if (!parent || parent == &m_root)
        return {};
    return createIndex(parent->row, 0, const_cast<Node *>(parent));
}

int ObjectTreeModel::rowCount(const QModelIndex &parent) const
{
    return parent.column() > 0 ? 0 : int(node(parent)->children.size());
}

QVariant ObjectTreeModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid())
        return {};
    if (role == Qt::DisplayRole)
        return node(index)->data.value(QStringLiteral("label"));
    if (role == Qt::UserRole + 1)
        return node(index)->data;
    return {};
}

QHash<int, QByteArray> ObjectTreeModel::roleNames() const
{
    return {{Qt::DisplayRole, "display"}, {Qt::UserRole + 1, "entry"}};
}
