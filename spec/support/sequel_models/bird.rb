require 'support/sequel_db'

sequel_db.create_table(:sequel_birds) do
  primary_key :id
  String :name
end

class SequelBird < Sequel::Model(sequel_db)
  plugin :active_model

  include Meilisearch::Rails

  meilisearch synchronous: true, index_uid: safe_index_uid('SequelBird'), primary_key: :ms_id do
    attribute :name, :ms_id
  end

  def ms_id
    "bird_#{id}"
  end
end
