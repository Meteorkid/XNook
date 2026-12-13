import Foundation

/// 每个列表只在当前进程里保留最近十次移除，不复制整个列表或改动磁盘格式。
struct RemovalHistory<Item: Identifiable> where Item.ID == UUID {
    private struct Entry {
        let item: Item
        let index: Int
        let previous: UUID?
        let next: UUID?
    }
    private var entries: [Entry] = []
    var latest: Item? { entries.last?.item }

    mutating func record(at index: Int, in items: [Item]) {
        let entry = Entry(item: items[index], index: index,
                          previous: index > 0 ? items[index - 1].id : nil,
                          next: index + 1 < items.count ? items[index + 1].id : nil)
        if entries.count == 10 { entries.removeFirst() }
        entries.append(entry)
    }

    /// 期间可能开始了其他任务，优先按相邻项定位。新增项和同名项不受影响。
    func restoringLatest(in items: [Item]) -> [Item]? {
        guard let entry = entries.last, !items.contains(where: { $0.id == entry.item.id }) else { return nil }
        let next = entry.next.flatMap { id in items.firstIndex { $0.id == id } }
        let previous = entry.previous.flatMap { id in items.firstIndex { $0.id == id } }
        var result = items
        result.insert(entry.item, at: next ?? previous.map { $0 + 1 } ?? min(entry.index, items.count))
        return result
    }

    /// 成功落盘、重新导入或重读原件后再消费，避免重试产生重复项。
    mutating func discard(_ ids: Set<UUID>) {
        entries.removeAll { ids.contains($0.item.id) }
    }
}
