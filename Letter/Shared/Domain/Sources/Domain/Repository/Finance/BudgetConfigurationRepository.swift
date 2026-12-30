import Foundation

public protocol BudgetConfigurationRepository {
    func load() throws -> BudgetConfiguration
    func saveTransactionTemplate(_ plan: BudgetTransactionTemplate) throws
    func deleteTransactionTemplate(_ planID: UUID) throws
}
