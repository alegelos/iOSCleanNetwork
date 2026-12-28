import iOSCleanNetworkTesting
import Testing

struct ProviderSpyTests {
    @Test("S1: Counters are independent per method and reset together")
    func countsInvocationsPerMethodAndResetsAllCounters() throws {
        let spy = UserProviderSpy()

        try spy.invoke(.getUser)
        try spy.invoke(.getUser)
        try spy.invoke(.updateUser)

        #expect(spy.invocationsCount[.getUser] == 2)
        #expect(spy.invocationsCount[.updateUser] == 1)
        #expect(spy.invocationsCount[.deleteUser, default: 0] == 0)
        spy.assertExpectedInvocations([(.getUser, 2), (.updateUser, 1)])

        spy.resetInvocationsCount()

        #expect(spy.invocationsCount.isEmpty)
        spy.assertExpectedInvocations([])

        try spy.invoke(.deleteUser)
        #expect(spy.invocationsCount[.deleteUser] == 1)
        spy.assertExpectedInvocations([(.deleteUser, 1)])
    }

    @Test("S1: Each call consumes only the first matching queued failure")
    func consumesFailuresInOrderForEachMethod() throws {
        let spy = UserProviderSpy()
        spy.failingMethods([(.updateUser, SpyFailure.first), (.getUser, SpyFailure.second)])
        spy.failingMethods([(.getUser, SpyFailure.third)])

        try spy.invoke(.deleteUser)
        #expect(spy.failingMethos.count == 3)

        #expect(throws: SpyFailure.second) {
            try spy.invoke(.getUser)
        }
        #expect(spy.failingMethos.map(\.method) == [.updateUser, .getUser])
        #expect(spy.failingMethos.map { $0.error as? SpyFailure } == [.first, .third])

        #expect(throws: SpyFailure.third) {
            try spy.invoke(.getUser)
        }
        #expect(spy.failingMethos.map(\.method) == [.updateUser])
        try spy.invoke(.getUser)
        #expect(spy.failingMethos.count == 1)

        #expect(throws: SpyFailure.first) {
            try spy.invoke(.updateUser)
        }
        #expect(spy.failingMethos.isEmpty)
        try spy.invoke(.updateUser)

        #expect(spy.invocationsCount[.getUser] == 3)
        #expect(spy.invocationsCount[.updateUser] == 2)
        #expect(spy.invocationsCount[.deleteUser] == 1)
        spy.assertExpectedInvocations([(.getUser, 3), (.updateUser, 2), (.deleteUser, 1)])
    }

    @Test("S1: Resetting counters preserves planned failures")
    func resettingCountersDoesNotDiscardQueuedFailures() throws {
        let spy = UserProviderSpy()
        try spy.invoke(.getUser)
        spy.failingMethods([(.getUser, SpyFailure.first)])

        spy.resetInvocationsCount()

        #expect(spy.invocationsCount.isEmpty)
        #expect(spy.failingMethos.count == 1)
        #expect(throws: SpyFailure.first) {
            try spy.invoke(.getUser)
        }
        #expect(spy.failingMethos.isEmpty)
        spy.assertExpectedInvocations([(.getUser, 1)])
    }
}

private final class UserProviderSpy: ProviderSpyProtocol {
    enum MethodKey: Hashable, CaseIterable {
        case getUser
        case updateUser
        case deleteUser
    }

    var invocationsCount: [MethodKey: Int] = [:]
    var failingMethos: [(method: MethodKey, error: any Error)] = []

    func invoke(_ method: MethodKey) throws {
        increment(method)
        try validateFailingMethods(method: method)
    }
}

private enum SpyFailure: Error, Equatable {
    case first
    case second
    case third
}
