import Domain
import Foundation
import SwiftData

public final class ImpBudgetConfigurationRepository: BudgetConfigurationRepository {
    private let modelContext: ModelContext

    public init(modelContext: ModelContext) { self.modelContext = modelContext }

    public func load() throws -> BudgetConfiguration {
        let plans = try modelContext.fetch(FetchDescriptor<BudgetFixedPlanRecord>(sortBy: [SortDescriptor(\.planDescription)]))
            .map { $0.toDomain() }
        return BudgetConfiguration(transactionTemplates: plans)
    }

    public func saveTransactionTemplate(_ plan: BudgetTransactionTemplate) throws {
        let planID = plan.id
        let record: BudgetFixedPlanRecord
        if let existing = try modelContext.fetch(FetchDescriptor<BudgetFixedPlanRecord>(predicate: #Predicate { $0.id == planID })).first {
            record = existing
            record.planDescription = plan.description
            record.amount = plan.amount
            record.categoryRawValue = plan.category.rawValue
        } else {
            record = BudgetFixedPlanRecord(id: plan.id, description: plan.description, amount: plan.amount,
                                           categoryRawValue: plan.category.rawValue)
            modelContext.insert(record)
        }
        try modelContext.save()
    }

    public func deleteTransactionTemplate(_ planID: UUID) throws {
        if let record = try findPlan(planID) { modelContext.delete(record) }
        try modelContext.save()
    }

    private func findPlan(_ id: UUID) throws -> BudgetFixedPlanRecord? {
        try modelContext.fetch(FetchDescriptor<BudgetFixedPlanRecord>(predicate: #Predicate { $0.id == id })).first
    }
}
