class AddRecordedAtToRecordings < ActiveRecord::Migration[6.0]
  def change
    add_column :recordings, :recorded_at, :datetime
  end
end
