class AddAuxiliaryToStatementSections < ActiveRecord::Migration[8.1]
  def up
    add_column :statement_sections, :auxiliary, :boolean, null: false, default: false

    # Files nobody has loaded yet are read again, so that they get accounts
    # suggested by the current rules.
    execute <<~SQL.squish
      UPDATE account_statements SET reading_status = NULL
      WHERE reading_status IS NOT NULL
        AND NOT EXISTS (
          SELECT 1 FROM imports
          WHERE imports.account_statement_id = account_statements.id
            AND imports.type = 'StatementImport'
            AND imports.status NOT IN ('pending', 'failed')
        )
        AND EXISTS (SELECT 1 FROM statement_sections WHERE statement_sections.account_statement_id = account_statements.id)
    SQL
  end

  def down
    remove_column :statement_sections, :auxiliary
  end
end
