class AddMetadataToRecordings < ActiveRecord::Migration[6.0]
  def change
    add_column :recordings, :metadata, :json
    add_column :recordings, :name, :string
  end
end
