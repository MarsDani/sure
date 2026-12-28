class CreateStatementSections < ActiveRecord::Migration[8.1]
  def change
    change_table :account_statements, bulk: true do |t|
      t.string :bank_key
      t.string :bank_name
      t.string :reading_status
    end

    create_table :statement_sections, id: :uuid do |t|
      t.references :account_statement, null: false, type: :uuid, index: false, foreign_key: { on_delete: :cascade }
      t.references :account, type: :uuid, foreign_key: { on_delete: :nullify }
      t.integer :position, null: false
      t.string :number, null: false
      t.string :kind, null: false
      t.string :name, null: false
      t.string :currency, null: false
      t.date :opened_on
      t.date :period_start_on
      t.date :period_end_on
      t.decimal :opening_balance, precision: 19, scale: 4
      t.decimal :closing_balance, precision: 19, scale: 4
      t.decimal :stated_balance, precision: 19, scale: 4
      t.boolean :verified, null: false, default: false
      t.integer :skipped_count, null: false, default: 0
      t.string :decision, null: false, default: "new_account"
      t.string :match_reason
      t.integer :match_count, null: false, default: 0
      t.jsonb :rows, null: false, default: []
      t.timestamps
    end
    add_index :statement_sections, [ :account_statement_id, :position ], unique: true, name: "index_statement_sections_on_statement_and_position"

    create_table :bank_account_numbers, id: :uuid do |t|
      t.references :family, null: false, type: :uuid, index: false, foreign_key: { on_delete: :cascade }
      t.references :account, type: :uuid, foreign_key: { on_delete: :cascade }
      t.string :bank_key, null: false
      t.string :number, null: false
      t.string :currency, null: false
      t.timestamps
    end
    add_index :bank_account_numbers, [ :family_id, :bank_key, :number, :currency ], unique: true, name: "index_bank_account_numbers_on_family_and_number"
  end
end
