require 'support/active_record_schema'

ar_schema.create_table :cats do |t|
  t.string :name
end

ar_schema.create_table :dogs do |t|
  t.string :name
end

class Cat < ActiveRecord::Base
  include Meilisearch::Rails

  meilisearch index_uid: safe_index_uid('animals'), synchronous: true, primary_key: :ms_id

  private

  def ms_id
    "cat_#{id}"
  end
end

class Dog < ActiveRecord::Base
  include Meilisearch::Rails

  meilisearch index_uid: safe_index_uid('animals'), synchronous: true, primary_key: :ms_id

  private

  def ms_id
    "dog_#{id}"
  end
end

ar_schema.create_table :birds do |t|
  t.string :name
  t.string :color
end

class Bird < ActiveRecord::Base
  include Meilisearch::Rails

  meilisearch index_uid: safe_index_uid('birds'), synchronous: true, primary_key: :ms_id do
    attribute :name

    add_index safe_index_uid('birds_with_own_id'), synchronous: true, primary_key: :ms_id do
      attribute(:id) { 'own id' }
    end
  end

  private

  def ms_id
    "bird_#{id}"
  end
end

class BirdByName < ActiveRecord::Base
  include Meilisearch::Rails

  self.table_name = 'birds'

  meilisearch index_uid: safe_index_uid('birds_by_name'), synchronous: true, primary_key: :name do
    attribute :color
  end
end

module TestUtil
  def self.reset_animals!
    Cat.clear_index!
    Cat.delete_all
    Dog.clear_index!
    Dog.delete_all
    Bird.clear_index!
    BirdByName.clear_index!
    Bird.delete_all
  end
end
