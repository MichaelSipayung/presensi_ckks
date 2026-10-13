class CreatePerformanceLogs < ActiveRecord::Migration[8.1]
  def change
    create_table :performance_logs do |t|
      t.string :event_type
      t.integer :gallery_size
      t.float :best_similarity
      t.integer :matched_user_id
      t.float :latency_ms

      t.timestamps
    end
  end
end
