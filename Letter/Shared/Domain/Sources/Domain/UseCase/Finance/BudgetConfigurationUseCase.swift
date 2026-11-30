import Foundation

public protocol BudgetConfigurationUseCase {
    func load() throws -> BudgetConfiguration
    func save(_ plan: BudgetTransactionTemplate) throws
    func delete(_ planID: UUID) throws
}

public final class ImpBudgetConfigurationUseCase: BudgetConfigurationUseCase {
    private let repository: any BudgetConfigurationRepository

    public init(repository: any BudgetConfigurationRepository) {
        self.repository = repository
    }

    public func load() throws -> BudgetConfiguration {
        try repository.load()
    }
    public func save(_ plan: BudgetTransactionTemplate) throws {
        try repository.saveTransactionTemplate(plan)
    }
    public func delete(_ planID: UUID) throws { try repository.deleteTransactionTemplate(planID) }
}
