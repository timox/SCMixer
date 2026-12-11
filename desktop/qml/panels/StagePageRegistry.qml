import QtQml

QtObject {
    required property var pages

    function resolve(type) {
        return Object.prototype.hasOwnProperty.call(pages, type) ? pages[type] : pages.compact
    }
}
