class CreateWatchedSecurities < ActiveRecord::Migration[8.1]
  def change
    create_table :watched_securities, id: :uuid do |t|
      t.references :family, null: false, foreign_key: { on_delete: :cascade }, type: :uuid, index: false
      t.references :security, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.timestamps
    end

    add_index :watched_securities, [ :family_id, :security_id ], unique: true
  end
end
