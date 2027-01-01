#pragma once

#include <QAbstractItemModel>
#include <QVariantMap>
#include <memory>
#include <vector>

// UI adapter only: parent/child indexes for a projection of the API document.
// No business objects, routing, storage or mutations originate here.
class ObjectTreeModel : public QAbstractItemModel
{
    Q_OBJECT
    Q_PROPERTY(QVariantList nodes READ nodes WRITE setNodes NOTIFY nodesChanged)
public:
    using QAbstractItemModel::QAbstractItemModel;
    QVariantList nodes() const { return m_nodes; }
    void setNodes(const QVariantList &nodes);
    QModelIndex index(int row, int column, const QModelIndex &parent = {}) const override;
    QModelIndex parent(const QModelIndex &child) const override;
    int rowCount(const QModelIndex &parent = {}) const override;
    int columnCount(const QModelIndex & = {}) const override { return 1; }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

signals:
    void nodesChanged();

private:
    struct Node
    {
        Node *parent = nullptr;
        int row = 0;
        QVariantMap data;
        std::vector<std::unique_ptr<Node>> children;
    };
    static void append(Node &parent, const QVariantList &nodes);
    static bool sameShape(const Node &parent, const QVariantList &nodes);
    void update(Node &parent, const QVariantList &nodes);
    Node *node(const QModelIndex &index) const;
    Node m_root;
    QVariantList m_nodes;
};
