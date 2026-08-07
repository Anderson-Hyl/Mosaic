import Dependencies
import SQLiteData
import StructuredQueries

public extension DependencyValues {
  mutating func bootstrapDatabase() throws {
    let database = try SQLiteData.defaultDatabase()
    var migrator = DatabaseMigrator()

    #if DEBUG
      migrator.eraseDatabaseOnSchemaChange = true
    #endif

    try migrator.migrate(database)
    defaultDatabase = database
  }
}
