//// The Swift Programming Language
//// https://docs.swift.org/swift-book
//
//import SwiftData
//import Foundation
//import Combine
//import CoreData
//import CanSubscribe  // 가정: 커스텀 구독 라이브러리
//
//@ModelActor
//public actor ModelProcess {
//    public var cancellables: Set<AnyCancellable> = []
//    var lastHistoryToken: DefaultHistoryToken?
//    @CanSubscribe var contextUpdated: DataChangedEvent? = nil
//    
//    public struct DataChangedEvent {
//        enum EventType: String { case insert, update, delete }
//        let entity: String
//        let type: EventType
//        let timestamp: Date
//        let changedID: PersistentIdentifier?  // 추가: 변경된 객체 ID (더 세밀한 이벤트)
//    }
//    
//    public func execute<RES>(_ fnc: @escaping (ModelContext) throws -> RES) rethrows -> RES {
//        return try fnc(self.modelContext)
//    }
//    
//    public func save() throws {
//        return try self.modelContext.save()
//    }
//    
//    public func update() {
//        guard $contextUpdated.subscriberCount != 0 else {
//            return  // 불필요한 업데이트 방지
//        }
//        
//        var descriptor = HistoryDescriptor<DefaultHistoryTransaction>()
//        guard let lastToken = lastHistoryToken else {
//            configure()  // 초기 토큰 없으면 configure 호출
//            return
//        }
//        descriptor.predicate = #Predicate<DefaultHistoryTransaction> {
//            $0.token > lastToken
//        }
//        
//        do {
//            let transactions = try modelContext.fetchHistory(descriptor)
//            if transactions.isEmpty { return }  // 추가: 빈 트랜잭션 시 early return (성능 최적화)
//            
//            if let last = transactions.last {
//                lastHistoryToken = last.token
//            }
//            
//            for transaction in transactions {
//                let ts = transaction.timestamp
//                
//                for change in transaction.changes {
//                    let changeTypeName = String(describing: type(of: change))
//                    let eventType: DataChangedEvent.EventType
//                    if changeTypeName.contains("HistoryInsert") {
//                        eventType = .insert
//                    } else if changeTypeName.contains("HistoryUpdate") {
//                        eventType = .update
//                    } else if changeTypeName.contains("HistoryDelete") {
//                        eventType = .delete
//                    } else {
//                        eventType = .update
//                    }
//                    
//                    let entityName = change.changedPersistentIdentifier.entityName
//                    
//                    // 추가: 변경된 ID 포함
//                    contextUpdated = DataChangedEvent(
//                        entity: entityName,
//                        type: eventType,
//                        timestamp: ts,
//                        changedID: change.changedPersistentIdentifier
//                    )
//                }
//            }
//        } catch {
//            print("⚠️ History fetch failed: \(error)")  // 개선: 로그 + 재시도 로직 추가
//            // 추가: 에러 핸들링 - 1초 후 재시도
//            Task { @MainActor in
//                try? await Task.sleep(for: .seconds(1))
//                await self.update()
//            }
//        }
//    }
//    
//    public func configure() {
//        let allTxs = try? modelContext.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>())
//        if let latest = allTxs?.last {
//            lastHistoryToken = latest.token
//        }
//    }
//}
//
//public class SDReactive: @unchecked Sendable {  // 기존: 워닝 해결 유지
//    var desc: HistoryDescriptor<DefaultHistoryTransaction> {
//        return .init()
//    }
//    weak var container: ModelContainer?
//    var processList: [String: ModelProcess] = .init()
//    
//    init(modelContainer: ModelContainer) {
//        self.container = modelContainer
//    }
//    
//    public func process(processName: String) -> ModelProcess? {
//        guard let container else {
//            return nil
//        }
//        if let process = self.processList[processName] {
//            return process
//        } else {
//            let process = ModelProcess(modelContainer: container)  // 수정: 올바른 초기화
//            self.processList[processName] = process
//            return process
//        }
//    }
//    
//    public func reset(name processName: String) {
//        processList.removeValue(forKey: processName)
//    }
//    
//    func fetchAndNotify() async {
//        let list = processList.map { $0.value }
//        for process in list {
//            await process.update()
//        }
//    }
//    
//    // 추가: 폴링 메커니즘 (알림 실패 시 백업) - 필요 없으면 제거하세요
//    private var pollingTimer: Timer?
//    public func startPolling(interval: TimeInterval = 5.0) {
//        pollingTimer?.invalidate()
//        pollingTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
//            Task {
//                await self?.fetchAndNotify()
//            }
//        }
//    }
//    
//    public func stopPolling() {
//        pollingTimer?.invalidate()
//    }
//}
//
//public class SDReactiveContainer: @unchecked Sendable {  // 수정: @unchecked Sendable 추가로 데이터 레이스 에러 해결
//    public static let shared = SDReactiveContainer()
//    var container: [ModelContainer: SDReactive] = .init()
//    var url_container: [URL: ModelContainer] = .init()
//    let eventChecker: SDReactiveEventChecker = .init()
//    
//    public func sdReactive(_ modelContainer: ModelContainer) -> SDReactive {
//        if let reactive = self.container[modelContainer] {
//            return reactive
//        } else {
//            let reactive = SDReactive(modelContainer: modelContainer)
//            self.container[modelContainer] = reactive
//            return reactive
//        }
//    }
//    
//    public func register(_ modelContainer: ModelContainer, storeURL: URL) {
//        url_container[storeURL] = modelContainer
//    }
//    
//    public func sdReactive(storeURL: URL) -> SDReactive? {
//        guard let modelContainer = self.url_container[storeURL] else {
//            return nil
//        }
//        return self.sdReactive(modelContainer)
//    }
//    
//    init() {
//        self.eventChecker.configure(container: self)
//    }
//}
//
//class SDReactiveEventChecker {
//    weak var container: SDReactiveContainer?
//    
//    func configure(container: SDReactiveContainer) {
//        self.container = container
//        NotificationCenter.default.addObserver(
//            self,
//            selector: #selector(storeDidChange),
//            name: .NSPersistentStoreRemoteChange,
//            object: nil
//        )
//    }
//    
//    @objc private func storeDidChange(notification: Notification) async {
//        guard let storeURL = notification.userInfo?["storeURL"] as? URL,
//              let modelContainer = container?.url_container[storeURL],
//              let sdReactive = container?.container[modelContainer]
//        else { return }
//        await sdReactive.fetchAndNotify()
//    }
//}
//
//extension ModelContainer: @retroactive Hashable {
//    public static func ==(a: ModelContainer, b: ModelContainer) -> Bool {
//        return ObjectIdentifier(a) == ObjectIdentifier(b)
//    }
//    
//    public func hash(into hasher: inout Hasher) {
//        hasher.combine(ObjectIdentifier(self))
//    }
//}




import SwiftData
import Foundation
import Combine
import CoreData
import CanSubscribe

@ModelActor
public actor ModelProcess {
    public var cancellables: Set<AnyCancellable> = []
    var lastHistoryToken : DefaultHistoryToken?
    @CanSubscribe var contextUpdated: DataChangedEvent? = nil
    public struct DataChangedEvent {
        enum EventType: String { case insert, update, delete }
        let entity: String
        let type: EventType
        let timestamp: Date
    }
    public func execute<RES>(_ fnc: @escaping (ModelContext) throws -> RES) rethrows -> RES {
        return try fnc(self.modelContext)
    }
    public func save() throws {
        return try self.modelContext.save()
    }
    public func update() {
        guard $contextUpdated.subscriberCount != 0 else {
            return
        }
        var descriptor = HistoryDescriptor<DefaultHistoryTransaction>()
        guard let lastToken = lastHistoryToken
        else {
            let transactions = try? modelContext.fetchHistory(descriptor)
            if let last = transactions?.last {
                lastHistoryToken = last.token
            }
            return
        }
        descriptor.predicate = #Predicate<DefaultHistoryTransaction> {
            $0.token > lastToken
        }
        do {
            let transactions = try modelContext.fetchHistory(descriptor)
            if let last = transactions.last {
                lastHistoryToken = last.token
            }

            // 4️⃣ 각 트랜잭션 → 변경(Change) 순회
            for transaction in transactions {
                let ts = transaction.timestamp

                for change in transaction.changes {
                    // 5️⃣ 문자열 기반으로 Insert/Update/Delete 판별
                    let changeTypeName = String(describing: type(of: change))
                    let eventType: DataChangedEvent.EventType
                    if changeTypeName.contains("HistoryInsert") {
                        eventType = .insert
                    } else if changeTypeName.contains("HistoryUpdate") {
                        eventType = .update
                    } else if changeTypeName.contains("HistoryDelete") {
                        eventType = .delete
                    } else {
                        eventType = .update
                    }

                    // 6️⃣ entity 이름 추출
                    let entityName = change.changedPersistentIdentifier.entityName

                    // 7️⃣ 이벤트 발행
                    contextUpdated = DataChangedEvent(
                        entity: entityName,
                        type: eventType,
                        timestamp: ts
                    )
                }
            }
        } catch {
            print("⚠️ History fetch failed : \(error)")
        }
    }
    public func configure() {
        let allTxs = try? modelContext.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>())
        if let latest = allTxs?.last {
            lastHistoryToken = latest.token
        }
    }
}

public class SDReactive {
    var desc: HistoryDescriptor<DefaultHistoryTransaction> {
        return .init()
    }
    weak var container:ModelContainer?
    var processList:[String:ModelProcess] = .init()
    
    init(modelContainer:ModelContainer) {
        self.container = modelContainer
    }
    public func process(processName:String) -> ModelProcess? {
        guard let container else {
            return nil
        }
        if let process = self.processList[processName] {
            return process
        }else{
            let process = ModelProcess(modelContainer: container)
            //            ModelProcess(modelContainer: .init(container))
            self.processList[processName] = process
            return process
        }
    }
    public func reset(name processName:String) {
        processList.removeValue(forKey: processName)
    }
    func fetchAndNotify() async {
        let list = processList.map {
            $0.value
        }
        for process in list {
            await process.update()
        }
    }
    
    
}
public class SDReactiveContainer {
    nonisolated(unsafe) public static let shared = SDReactiveContainer()
    var container:[ModelContainer:SDReactive] = .init()
    var url_container:[URL:ModelContainer] = .init()
    let eventChecker:SDReactiveEventChecker = .init()
    public func sdReactive(_ modelContainer:ModelContainer) -> SDReactive {
        
        if let reactive = self.container[modelContainer] {
            return reactive
        }else{
            let reactive = SDReactive(modelContainer: modelContainer)
            self.container[modelContainer] = reactive
            return reactive
        }
    }
    public func register(_ modelContainer:ModelContainer, storeURL:URL) {
        url_container[storeURL] = modelContainer
    }
    public func sdReactive(storeURL:URL) -> SDReactive? {
        guard let modelContainer = self.url_container[storeURL] else {
            return nil
        }
        return self.sdReactive(modelContainer)
    }
    init() {
        self.eventChecker.configure(container: self)
    }
}
class SDReactiveEventChecker {
    var container:SDReactiveContainer?
    func configure(container:SDReactiveContainer) {
//        self.container = container
//        NotificationCenter.default.addObserver(
//            self,
//            selector: #selector(storeDidChange),
//            name: .NSPersistentStoreRemoteChange,
//            object: nil
//        )
    }

    @objc private func storeDidChange(notification: Notification) async {
        guard let storeURL = notification.userInfo?["storeURL"] as? URL,
              let modelContainer = container?.url_container[storeURL],
              let sdReactive = container?.container[modelContainer]
        else { return }
        await sdReactive.fetchAndNotify()
    }
}

extension ModelContainer: @retroactive Hashable {
    public static func ==(a: ModelContainer, b: ModelContainer) -> Bool {
      return ObjectIdentifier(a) == ObjectIdentifier(b)
    }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}
